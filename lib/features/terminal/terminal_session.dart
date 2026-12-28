import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_pty/flutter_pty.dart';
import 'package:xterm2/xterm.dart';

import '../../core/app_log.dart';
import '../../core/proxy_transport.dart';

import '../hosts/host.dart';
import '../hosts/host_repository.dart';
import '../keys/ssh_key.dart';
import '../ai/command_safety.dart' show visibleCommand;
import '../files/local_fs.dart';
import '../files/remote_fs.dart';
import 'server_stats.dart' show serverStatsCommand;
import 'command_highlight.dart';
import 'known_hosts.dart';
import '../../l10n/l10n.dart';

part 'local_session.dart';

enum SessionStatus { connecting, connected, failed, closed }

/// Questions a session may need to ask the user while connecting.
abstract class SessionPrompts {
  Future<bool> confirmHostKey({
    required String hostPort,
    required KnownHostEntry offered,
    KnownHostEntry? previous,
  });

  /// Returns null if the user cancels.
  Future<String?> askSecret({required String title, required String message});
}

/// One SSH connection with its terminal buffer.
class TerminalSession extends ChangeNotifier {
  TerminalSession({
    required this.host,
    required this.repository,
    required this.knownHosts,
    required this.prompts,
    this.keys,
    this.jumpHosts = const [],
    this.chainLabel,
  }) : terminal = Terminal(maxLines: 10000, platform: _terminalPlatform()) {
    highlighter = CommandHighlighter(
      terminal,
      () =>
          highlightSettings?.call() ??
          (enabled: false, colors: const <HighlightToken, int>{}),
    );
    terminal.onTitleChange = (t) {
      title = t;
      notifyListeners();
    };
  }

  final String id = Host.newId();
  final Host host;
  final HostRepository repository;
  final KnownHostsStore knownHosts;
  final SessionPrompts prompts;

  /// Saved keys (Keys page), for hosts that use one.
  final KeyRepository? keys;

  /// Intermediate jump hosts traversed before reaching [host] (empty for
  /// direct connections; non-empty for Onion multi-hop chains).
  final List<Host> jumpHosts;

  /// Optional label shown on the tab strip for an Onion chain.
  final String? chainLabel;

  /// Whether this session connects through one or more intermediate jump hops.
  bool get isOnion => jumpHosts.isNotEmpty;

  /// Ordered hop chain from entry node to final destination [host].
  List<Host> get hopChain => [...jumpHosts, host];

  /// Tab title for single-pane tabs.
  String get displayLabel =>
      (chainLabel != null && chainLabel!.trim().isNotEmpty)
      ? chainLabel!.trim()
      : host.displayName;

  final Terminal terminal;

  /// The desktop renderer receives ANSI output, including banners and AI
  /// command boxes. Keep the Dart buffer for read_terminal and highlighting.
  /// Only one emulator may send device responses back to the PTY.
  /// Returns false when the screen is locked or detached.
  bool Function(String data)? onDisplay;

  void writeTerminal(String text) {
    final displayed = onDisplay?.call(text) ?? false;
    final input = terminal.onOutput;
    // A device reply belongs to this PTY only. Never route it through
    // the user's keyboard handler, which may broadcast to other panes.
    terminal.onOutput = displayed ? null : sendInput;
    try {
      terminal.write(text);
    } finally {
      terminal.onOutput = input;
    }
  }

  /// A shell on this computer rather than an SSH connection.
  bool get isLocal => false;

  /// The script the info panel runs (see [serverStatsCommand]).
  String get statsCommand => serverStatsCommand;

  /// What to type to make the shell go to [folder].
  String cdCommand(String folder) => ' cd -- ${shellQuote(folder)}\r';

  /// Folder the shell should start in (e.g. from "Open new terminal here" in
  /// the file browser). Applied once on the first successful connect.
  String? initialDirectory;
  bool _initialDirectoryApplied = false;

  /// Sends `cd` to [initialDirectory] once after connecting.
  @visibleForTesting
  void applyInitialDirectory() {
    if (_initialDirectoryApplied) return;
    final dir = initialDirectory;
    if (dir == null || dir.isEmpty) return;
    _initialDirectoryApplied = true;
    sendInput(cdCommand(dir));
    onCommandEntered?.call();
  }

  SessionStatus status = SessionStatus.connecting;
  String? error;

  /// Window title set by the remote shell (e.g. `user@server: ~`).
  String? title;

  /// When the current connection's shell opened.
  DateTime? connectedAt;

  /// Called with what the user types here (broadcast input to other
  /// panes uses it).
  void Function(String data)? onUserInput;

  /// Colors the command being typed (settings read each time).
  late final CommandHighlighter highlighter;
  HighlightSettings Function()? highlightSettings;

  /// Optional custom socket opener (used to route SSH through the configured
  /// SSH network proxy).
  SshSocketConnector? socketConnector;

  /// Called when the user presses Enter here (the file browser follows
  /// `cd` with it).
  void Function()? onCommandEntered;

  Future<RemoteFs>? _fs;

  /// SFTP access to this connection's server, opened on first use.
  Future<RemoteFs> remoteFs() {
    final client = _client;
    if (client == null || status != SessionStatus.connected) {
      return Future.error(StateError('not connected'));
    }
    final existing = _fs;
    if (existing != null) return existing;
    final opening = client.sftp().then<RemoteFs>(SftpRemoteFs.new);
    _fs = opening;
    // A failed open is retried next time.
    opening.then<void>(
      (_) {},
      onError: (Object _) {
        if (identical(_fs, opening)) _fs = null;
      },
    );
    return opening;
  }

  /// Test switch: open shells without [shellMarkerVar], as on servers
  /// that refuse it.
  @visibleForTesting
  static bool debugNoShellMarker = false;

  /// Servers that refused [shellMarkerVar] (asked only once per run).
  static final _noEnvServers = <String>{};

  /// Whether this shell carries [shellMarkerVar].
  bool _markerSet = false;

  /// Server clock (epoch seconds) when the shell opened, to find it by
  /// start time when it carries no marker.
  int? _shellStartedAt;

  Future<void> _recordShellStart(int gen) async {
    try {
      final r = await exec('date +%s', timeout: const Duration(seconds: 5));
      if (gen == _generation) _shellStartedAt = int.tryParse(r.stdout.trim());
    } catch (_) {}
  }

  /// The folder this tab's shell is in (Linux), or null if it can't be
  /// told. Found by [shellMarkerVar] when the server took it, otherwise as
  /// the newest shell on the terminal of the login shell started closest
  /// to when this one opened.
  Future<String?> shellCwd() async {
    try {
      final script = _markerSet
          ? shellCwdScript(id)
          : shellCwdByStartScript(_shellStartedAt);
      final r = await exec(
        'sh -c ${shellQuote(script)}',
        timeout: const Duration(seconds: 5),
      );
      final cwd = r.stdout.trim();
      return cwd.startsWith('/') ? cwd : null;
    } catch (_) {
      return null;
    }
  }

  /// Test hook: sees everything [sendInput] sends.
  @visibleForTesting
  void Function(String data)? debugOnSend;

  /// Sends [data] to the shell as if typed here (not passed on to
  /// [onUserInput], so broadcasting can't loop).
  void sendInput(String data) {
    debugOnSend?.call(data);
    highlighter.onInput(data);
    _shell?.write(utf8.encode(data));
  }

  SSHClient? _client;
  final List<SSHClient> _jumpClients = [];
  SSHSession? _shell;
  final _subs = <StreamSubscription<String>>[];

  // Bumped on every connect/close so callbacks from an old connection
  // are ignored after reconnecting.
  int _generation = 0;
  bool _disposed = false;

  // --- Auto-reconnect ---

  /// How to reconnect after an unexpected drop (from the settings, read
  /// each time). Null: never.
  ReconnectPolicy Function()? reconnectPolicy;

  /// The automatic attempt waiting or running (1-based); 0 when none.
  int reconnectAttempt = 0;

  /// Attempts allowed in this round (shown as "2/3").
  int reconnectTotal = 0;

  /// When the waiting attempt starts.
  DateTime? reconnectAt;
  Timer? _reconnectTimer;

  bool get reconnectPending => _reconnectTimer?.isActive ?? false;

  /// Stops waiting to reconnect.
  void cancelReconnect() {
    if (_reconnectTimer == null && reconnectAttempt == 0) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    reconnectAttempt = 0;
    reconnectAt = null;
    if (!_disposed) notifyListeners();
  }

  /// Plans the next automatic attempt, or gives up when they're used up
  /// (or turned off). Returns whether one was planned.
  bool _scheduleReconnect() {
    final p = reconnectPolicy?.call();
    if (_disposed ||
        p == null ||
        !p.enabled ||
        reconnectAttempt >= p.attempts) {
      if (reconnectAttempt > 0) {
        writeTerminal(
          '\x1b[31m${currentL10n.reconnectGaveUp(reconnectAttempt)}\x1b[0m\r\n',
        );
        log.info('ssh', 'Gave up reconnecting to ${host.target}');
      }
      reconnectAttempt = 0;
      reconnectAt = null;
      return false;
    }
    reconnectAttempt++;
    reconnectTotal = p.attempts;
    reconnectAt = DateTime.now().add(p.delay);
    writeTerminal(
      '\x1b[2m${currentL10n.reconnectingIn(p.delay.inSeconds, reconnectAttempt, p.attempts)}\x1b[0m\r\n',
    );
    log.info(
      'ssh',
      'Reconnecting to ${host.target} in ${p.delay.inSeconds}s '
          '($reconnectAttempt/${p.attempts})',
    );
    _reconnectTimer = Timer(p.delay, () {
      _reconnectTimer = null;
      reconnectAt = null;
      if (!_disposed) connect(auto: true);
    });
    if (!_disposed) notifyListeners();
    return true;
  }

  /// Connects. [auto]: an automatic reconnect attempt (others reset the
  /// count).
  Future<void> connect({bool auto = false}) async {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    if (!auto) reconnectAttempt = 0;
    _teardown();
    final gen = ++_generation;
    _setStatus(SessionStatus.connecting);
    if (isOnion) {
      final route = hopChain.map((h) => h.displayName).join(' → ');
      log.info(
        'ssh',
        'Connecting onion chain (${hopChain.length} hops): $route',
      );
      writeTerminal(
        '\x1b[2m${currentL10n.onionStartingChain(hopChain.length, route)}\x1b[0m\r\n',
      );
    } else {
      log.info('ssh', 'Connecting to ${host.target}');
      writeTerminal(
        '\x1b[2m${currentL10n.connectingTo(host.target)}\x1b[0m\r\n',
      );
    }

    try {
      final SSHClient client;
      if (isOnion) {
        final result = await openOnionSshClient(
          chain: hopChain,
          repository: repository,
          knownHosts: knownHosts,
          prompts: prompts,
          keys: keys,
          entrySocketConnector: socketConnector,
          onUserauthBanner: (banner) =>
              writeTerminal(banner.replaceAll('\n', '\r\n')),
          onIntermediateCreated: _jumpClients.add,
          onTargetCreated: (c) => _client = c,
          onHopConnecting: (step, total, hop) {
            log.info('ssh', 'Onion [$step/$total] connecting to ${hop.target}');
            writeTerminal(
              '\x1b[2m${currentL10n.onionConnectingHop(step, total, '${hop.displayName} (${hop.target})')}\x1b[0m\r\n',
            );
          },
          onHopForwarding: (step, total, from, to) {
            log.info(
              'ssh',
              'Onion [$step/$total] forwarding ${from.displayName} -> ${to.target}',
            );
            writeTerminal(
              '\x1b[32m${currentL10n.onionForwardingHop(step, total, from.displayName, '${to.displayName} (${to.target})')}\x1b[0m\r\n',
            );
          },
          isCancelled: () => gen != _generation,
        );
        client = result.client;
      } else {
        client = await openAuthenticatedSshClient(
          host: host,
          repository: repository,
          knownHosts: knownHosts,
          prompts: prompts,
          keys: keys,
          connectSocket: socketConnector,
          onUserauthBanner: (banner) =>
              writeTerminal(banner.replaceAll('\n', '\r\n')),
          onClientCreated: (c) => _client = c,
          isCancelled: () => gen != _generation,
        );
      }
      if (gen != _generation) return;

      final pty = SSHPtyConfig(
        width: terminal.viewWidth,
        height: terminal.viewHeight,
      );
      // Marks this shell (and what it starts) so its current folder can be
      // found later (see shellCwd). Servers that don't accept the variable
      // (no AcceptEnv LC_*) refuse the request; then the shell opens
      // without it and is found another way.
      final serverKey = '${host.address}:${host.port}';
      SSHSession shell;
      if (_noEnvServers.contains(serverKey) || debugNoShellMarker) {
        shell = await client.shell(pty: pty);
        _markerSet = false;
      } else {
        try {
          shell = await client.shell(
            pty: pty,
            environment: {shellMarkerVar: id},
          );
          _markerSet = true;
        } on SSHChannelRequestError catch (e) {
          log.info('ssh', '${host.target} refused $shellMarkerVar ($e)');
          _noEnvServers.add(serverKey);
          if (gen != _generation) return;
          shell = await client.shell(pty: pty);
          _markerSet = false;
        }
      }
      if (gen != _generation) {
        shell.close();
        return;
      }
      _shell = shell;

      for (final stream in [shell.stdout, shell.stderr]) {
        _subs.add(
          stream
              .cast<List<int>>()
              .transform(const Utf8Decoder(allowMalformed: true))
              .listen((data) {
                writeTerminal(data);
                highlighter.afterOutput();
              }),
        );
      }
      terminal.onOutput = (data) {
        highlighter.onInput(data);
        shell.write(utf8.encode(data));
        onUserInput?.call(data);
        if (data.contains('\r')) onCommandEntered?.call();
      };
      terminal.onResize = (w, h, pw, ph) => shell.resizeTerminal(w, h, pw, ph);

      connectedAt = DateTime.now();
      log.info('ssh', 'Connected to ${host.target}');
      reconnectAttempt = 0;
      reconnectAt = null;
      _setStatus(SessionStatus.connected);
      applyInitialDirectory();
      if (!_markerSet) unawaited(_recordShellStart(gen));

      unawaited(
        shell.done.then(
          (_) => _onRemoteClosed(gen, shell),
          onError: (Object _) => _onRemoteClosed(gen, shell),
        ),
      );
    } catch (e) {
      if (gen != _generation) return;
      _teardown();
      error = describeConnectError(e, host);
      log.warn('ssh', 'Connection to ${host.target} failed: $e');
      writeTerminal('\r\n\x1b[31m$error\x1b[0m\r\n');
      _setStatus(SessionStatus.failed);
      // Keep trying only when it may come back by itself (network, server
      // restarting) - not after a wrong password or a refused host key.
      if (auto && _worthRetrying(e)) {
        _scheduleReconnect();
      } else if (auto) {
        reconnectAttempt = 0;
        notifyListeners();
      }
    }
  }

  /// Runs [command] on a separate channel of this connection (nothing
  /// shows in the terminal) and returns its stdout, or null if not
  /// connected, it fails, or it takes longer than [timeout].
  Future<String?> runCommand(
    String command, {
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final client = _client;
    if (client == null || status != SessionStatus.connected) return null;
    try {
      final out = await client.run(command, stderr: false).timeout(timeout);
      return utf8.decode(out, allowMalformed: true);
    } catch (_) {
      return null;
    }
  }

  /// Runs [command] on its own channel (not in the terminal) and returns
  /// stdout, stderr and the exit code. Output beyond [maxBytes] per stream
  /// is dropped; after [timeout] the command is killed. Throws
  /// [StateError] when not connected.
  Future<CommandResult> exec(
    String command, {
    Duration timeout = const Duration(seconds: 60),
    int maxBytes = 64 * 1024,
    void Function(String text)? onStdout,
    void Function(String text)? onStderr,
    Future<void>? cancel,
  }) async {
    final client = _client;
    if (client == null || status != SessionStatus.connected) {
      throw StateError('not connected');
    }
    final channel = await client.execute(command);
    final out = <int>[], err = <int>[];
    var truncated = false;
    void collect(List<int> into, List<int> chunk) {
      final room = maxBytes - into.length;
      if (room <= 0) {
        truncated = true;
      } else if (chunk.length > room) {
        into.addAll(chunk.take(room));
        truncated = true;
      } else {
        into.addAll(chunk);
      }
    }

    // Live copies for [onStdout] / [onStderr], decoded across chunk
    // boundaries.
    ByteConversionSink? live(void Function(String)? f) => f == null
        ? null
        : const Utf8Decoder(allowMalformed: true)
              .startChunkedConversion(_FnSink(f));
    final liveOut = live(onStdout), liveErr = live(onStderr);
    final subs = [
      channel.stdout.listen((c) {
        final before = out.length;
        collect(out, c);
        if (out.length > before) liveOut?.add(out.sublist(before));
      }),
      channel.stderr.listen((c) {
        final before = err.length;
        collect(err, c);
        if (err.length > before) liveErr?.add(err.sublist(before));
      }),
    ];
    var timedOut = false;
    // Stop (e.g. the AI panel's Stop button): end the command on the
    // server too, not just stop waiting for it.
    cancel?.then((_) {
      try {
        channel.kill(SSHSignal.TERM);
      } catch (_) {}
      channel.close();
    });
    try {
      await channel.done.timeout(timeout);
    } on TimeoutException {
      timedOut = true;
      channel.kill(SSHSignal.KILL);
      channel.close();
    } finally {
      for (final s in subs) {
        await s.cancel();
      }
      liveOut?.close();
      liveErr?.close();
    }
    return CommandResult(
      stdout: utf8.decode(out, allowMalformed: true),
      stderr: utf8.decode(err, allowMalformed: true),
      exitCode: channel.exitCode,
      truncated: truncated,
      timedOut: timedOut,
    );
  }

  /// Runs [command] like [exec] and shows it in this terminal while it
  /// runs: a "[AI] $ command" line, the output as it arrives, then the
  /// exit code. The shell isn't involved (it runs on its own channel);
  /// afterwards the line the cursor was on (the prompt and anything typed)
  /// is drawn again so the shell's view of the screen still matches.
  /// Skipped while a full-screen program (vim, top) owns the screen.
  Future<CommandResult> execShown(
    String command, {
    String label = 'AI',
    Duration timeout = const Duration(seconds: 60),
    Future<void>? cancel,
  }) async {
    if (terminal.isUsingAltBuffer) {
      return exec(command, timeout: timeout, cancel: cancel);
    }
    final buffer = terminal.buffer;
    final promptLine = buffer.lines[buffer.absoluteCursorY]
        .getText()
        .trimRight();
    final cursorX = buffer.cursorX;
    var atLineStart = true;
    void show(String text, {String? color}) {
      if (text.isEmpty) return;
      final crlf = text.replaceAll('\r\n', '\n').replaceAll('\n', '\r\n');
      writeTerminal(color == null ? crlf : '$color$crlf\x1b[0m');
      atLineStart = text.endsWith('\n');
    }

    // What the assistant runs is set apart from the user's own commands:
    //   ┌──────────────────────────┐
    //   │         UESSH AI         │
    //   ├──────────────────────────┤
    //   │ $ df -h                  │
    //   └──────────────────────────┘
    //   (output)
    //   ── ✓ exit 0 · 0.3s ──────────
    final width = (terminal.viewWidth - 1).clamp(20, 120);
    String rule(String label) {
      final head = '── $label ';
      return head + '─' * (width - head.length).clamp(3, width);
    }

    const border = '\x1b[35m', bold = '\x1b[1m', reset = '\x1b[0m';
    final box = StringBuffer('\r\n');
    for (final line in aiCommandBox(command, width, title: 'UESSH $label')) {
      // Border in color, the title and command in bold.
      if (line.startsWith('│')) {
        final inside = line.substring(1, line.length - 1);
        box.write('$border│$reset$bold$inside$reset$border│$reset\r\n');
      } else {
        box.write('$border$line$reset\r\n');
      }
    }
    writeTerminal(box.toString());
    final watch = Stopwatch()..start();
    try {
      final r = await exec(
        command,
        timeout: timeout,
        cancel: cancel,
        onStdout: (t) => show(t),
        onStderr: (t) => show(t, color: '\x1b[31m'),
      );
      if (!atLineStart) writeTerminal('\r\n');
      final secs = (watch.elapsedMilliseconds / 1000).toStringAsFixed(1);
      final ok = r.exitCode == 0;
      final note = [
        if (r.timedOut) 'killed after ${timeout.inSeconds}s',
        if (r.truncated) 'output cut',
      ].join(', ');
      final status =
          '${ok ? '✓' : '✗'} exit ${r.exitCode ?? '?'} · ${secs}s'
          '${note.isEmpty ? '' : ' · $note'}';
      writeTerminal(
        '${ok ? '\x1b[32m' : '\x1b[31m'}${rule(status)}\x1b[0m\r\n',
      );
      return r;
    } catch (e) {
      if (!atLineStart) writeTerminal('\r\n');
      writeTerminal('\x1b[31m${rule('✗ $e')}\x1b[0m\r\n');
      rethrow;
    } finally {
      // Put the prompt line back, cursor where it was.
      writeTerminal(promptLine);
      if (cursorX < promptLine.length) {
        writeTerminal(cursorX == 0 ? '\r' : '\r\x1b[${cursorX}C');
      }
    }
  }

  void close() {
    _generation++;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    reconnectAttempt = 0;
    _teardown();
    if (status != SessionStatus.failed) _setStatus(SessionStatus.closed);
  }

  @override
  void dispose() {
    close();
    _disposed = true;
    super.dispose();
  }

  void _onRemoteClosed(int gen, SSHSession shell) {
    if (gen != _generation || _disposed) return;
    // `exit` (or the shell ending) reports an exit status; a dropped
    // connection doesn't.
    final dropped = shell.exitCode == null && shell.exitSignal == null;
    log.info(
      'ssh',
      'Connection to ${host.target} ${dropped ? 'dropped' : 'closed'}',
    );
    _teardown();
    writeTerminal(
      '\r\n\x1b[2m${currentL10n.connectionClosedMarker}\x1b[0m\r\n',
    );
    _setStatus(SessionStatus.closed);
    if (dropped) _scheduleReconnect();
  }

  /// Test hook: as if the connection dropped (no exit status).
  @visibleForTesting
  void debugConnectionDropped() {
    _teardown();
    _setStatus(SessionStatus.closed);
    _scheduleReconnect();
  }

  static bool _worthRetrying(Object e) =>
      e is SocketException ||
      e is TimeoutException ||
      e is SSHSocketError ||
      (e is SSHError &&
          e is! SSHAuthAbortError &&
          e is! SSHAuthFailError &&
          e is! SSHHostkeyError &&
          e is! SSHKeyDecryptError &&
          e is! SSHKeyDecodeError) ||
      e is HandshakeException;

  void _teardown() {
    connectedAt = null;
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    terminal.onOutput = null;
    terminal.onResize = null;
    _shell?.close();
    _shell = null;
    _fs = null;
    _client?.close();
    _client = null;
    // Close intermediate onion jump clients from innermost to outermost.
    for (final jump in _jumpClients.reversed) {
      try {
        jump.close();
      } catch (_) {}
    }
    _jumpClients.clear();
  }

  void _setStatus(SessionStatus s) {
    if (_disposed) return;
    status = s;
    if (s != SessionStatus.failed) error = null;
    notifyListeners();
  }

  static TerminalTargetPlatform _terminalPlatform() {
    switch (defaultTargetPlatform) {
      case TargetPlatform.macOS:
        return TerminalTargetPlatform.macos;
      case TargetPlatform.windows:
        return TerminalTargetPlatform.windows;
      case TargetPlatform.linux:
        return TerminalTargetPlatform.linux;
      default:
        return TerminalTargetPlatform.unknown;
    }
  }
}

class _FnSink implements Sink<String> {
  _FnSink(this.f);
  final void Function(String) f;

  @override
  void add(String data) => f(data);

  @override
  void close() {}
}

/// Automatic reconnect settings: on/off, how many tries, how long between.
typedef ReconnectPolicy = ({bool enabled, int attempts, Duration delay});

/// Environment variable set on each tab's shell, valued with the session
/// id, so the shell process can be found on the server.
const shellMarkerVar = 'LC_UESSH_SESSION';

/// Prints the working folder of the newest shell process carrying
/// [shellMarkerVar]=[id] (the one the user is typing into, also inside
/// a nested shell).
String shellCwdScript(String id) =>
    'best=; bt=0; '
    'for p in /proc/[0-9]*; do '
    "grep -qsxz '$shellMarkerVar=$id' \"\$p/environ\" 2>/dev/null || continue; "
    'case \$(cat \$p/comm 2>/dev/null) in '
    'bash|sh|zsh|fish|dash|ksh|mksh|tcsh|csh|ash|busybox) ;; *) continue;; esac; '
    "t=\$(cut -d' ' -f22 \$p/stat 2>/dev/null); "
    '[ "\${t:-0}" -ge "\$bt" ] && { bt=\$t; best=\$p; }; '
    'done; '
    '[ -n "\$best" ] && readlink "\$best/cwd"';

/// Like [shellCwdScript], for shells without the marker: the login shell
/// (owned by this user, parent sshd) that started closest to [startedAt]
/// (server epoch seconds; now if null), then the newest shell on its
/// terminal (a nested shell), and print that one's folder.
String shellCwdByStartScript(int? startedAt) =>
    r'''
T=__T__; hz=$(getconf CLK_TCK 2>/dev/null || echo 100)
bt=$(awk '/^btime/{print $2}' /proc/stat)
shells='bash sh zsh fish dash ksh mksh tcsh csh ash'
isshell() { for s in $shells; do [ "$1" = "$s" ] && return 0; done; return 1; }
best=; bd=; tty=
for p in /proc/[0-9]*; do
  [ -O "$p" ] || continue
  isshell "$(cat "$p/comm" 2>/dev/null)" || continue
  set -- $(sed 's/^.*) //' "$p/stat" 2>/dev/null)
  [ "${5:-0}" = 0 ] && continue
  case "$(cat "/proc/$2/comm" 2>/dev/null)" in sshd*) ;; *) continue;; esac
  st=$(( bt + ${20} / hz )); d=$(( st > T ? st - T : T - st ))
  if [ -z "$bd" ] || [ "$d" -lt "$bd" ]; then bd=$d; best=$p; tty=$5; fi
done
[ -n "$best" ] || exit 0
nb=$best; ns=0
for p in /proc/[0-9]*; do
  [ -O "$p" ] || continue
  isshell "$(cat "$p/comm" 2>/dev/null)" || continue
  set -- $(sed 's/^.*) //' "$p/stat" 2>/dev/null)
  [ "$5" = "$tty" ] || continue
  if [ "${20}" -ge "$ns" ]; then ns=${20}; nb=$p; fi
done
readlink "$nb/cwd"
'''
        .replaceAll('__T__', startedAt?.toString() ?? r'$(date +%s)');

/// Output of [TerminalSession.exec].
class CommandResult {
  const CommandResult({
    required this.stdout,
    required this.stderr,
    required this.exitCode,
    this.truncated = false,
    this.timedOut = false,
  });

  final String stdout;
  final String stderr;
  final int? exitCode;
  final bool truncated;
  final bool timedOut;
}

class _ConnectError implements Exception {
  const _ConnectError(this.message);
  final String message;
}

/// Custom socket opener for [openAuthenticatedSshClient] (e.g. HTTP/SOCKS5
/// proxy routing).
typedef SshSocketConnector = Future<SSHSocket> Function(
  String host,
  int port,
  Duration timeout,
);

/// Opens and authenticates an [SSHClient] for [host], shared by terminal
/// sessions and standalone port-forwarding tunnels so both follow the exact
/// same key loading, credential prompt, proxy, and known_hosts verification flow.
Future<SSHClient> openAuthenticatedSshClient({
  required Host host,
  required HostRepository repository,
  required KnownHostsStore knownHosts,
  required SessionPrompts prompts,
  KeyRepository? keys,
  SshSocketConnector? connectSocket,
  void Function(String banner)? onUserauthBanner,
  void Function(SSHClient client)? onClientCreated,
  bool Function()? isCancelled,
}) async {
  final secrets = await repository.readSecrets(host.id);

  List<SSHKeyPair>? identities;
  if (host.authMethod == AuthMethod.key) {
    identities = await _loadHostKeyPairs(
      host: host,
      secrets: secrets,
      keys: keys,
      prompts: prompts,
    );
  }

  const connectTimeout = Duration(seconds: 10);
  final socket = connectSocket != null
      ? await connectSocket(host.address, host.port, connectTimeout)
      : await SSHSocket.connect(
          host.address,
          host.port,
          timeout: connectTimeout,
        );
  if (isCancelled?.call() ?? false) {
    socket.destroy();
    throw _ConnectError(currentL10n.loginCancelled);
  }

  // Ask for a password at most once per attempt, even if the server tries both
  // "password" and "keyboard-interactive".
  Future<String?>? password;
  Future<String?> getPassword() => password ??= _resolveHostPassword(
    host: host,
    secrets: secrets,
    prompts: prompts,
  );

  final client = SSHClient(
    socket,
    username: host.username,
    identities: identities,
    onPasswordRequest: host.authMethod == AuthMethod.password
        ? getPassword
        : null,
    onUserInfoRequest: host.authMethod == AuthMethod.password
        ? (req) => _answerHostKeyboardInteractive(
            request: req,
            prompts: prompts,
            getPassword: getPassword,
          )
        : null,
    onVerifyHostKey: (type, fingerprint) => knownHosts.verify(
      address: host.address,
      port: host.port,
      keyType: type,
      fingerprint: fingerprint,
      prompt: prompts.confirmHostKey,
    ),
    onUserauthBanner: onUserauthBanner,
    keepAliveInterval: const Duration(seconds: 30),
  );
  onClientCreated?.call(client);
  // Socket errors after login surface here; handled via caller's done hooks too.
  client.done.catchError((Object _) {});

  await client.authenticated;
  if (isCancelled?.call() ?? false) {
    client.close();
    throw _ConnectError(currentL10n.loginCancelled);
  }
  return client;
}

/// Generic multi-hop chain builder (`A -> B -> ... -> Z`), factored out so
/// hop ordering, channel forwarding, and reverse-order cleanup on error or
/// cancellation can be unit-tested deterministically.
Future<({T client, List<T> jumpClients})> establishOnionChain<T>({
  required List<Host> chain,
  required Future<T> Function(
    Host hop,
    SSHSocket? forwardedSocket,
    bool isTarget,
  )
  connectHop,
  required Future<SSHSocket> Function(T prevClient, Host from, Host to)
  forwardNext,
  required void Function(T client) closeClient,
  bool Function()? isCancelled,
  void Function(int step, int total, Host hop)? onHopConnecting,
  void Function(int step, int total, Host from, Host to)? onHopForwarding,
}) async {
  assert(chain.isNotEmpty, 'onion chain must have at least one host');
  final opened = <T>[];
  SSHSocket? nextSocket;

  void closeOpened() {
    for (final c in opened.reversed) {
      try {
        closeClient(c);
      } catch (_) {}
    }
    opened.clear();
  }

  try {
    final total = chain.length;
    for (var i = 0; i < total; i++) {
      if (isCancelled?.call() ?? false) {
        nextSocket?.destroy();
        closeOpened();
        throw _ConnectError(currentL10n.loginCancelled);
      }
      final hop = chain[i];
      final isTarget = i == total - 1;
      onHopConnecting?.call(i + 1, total, hop);

      final client = await connectHop(hop, nextSocket, isTarget);
      nextSocket = null;
      opened.add(client);

      if (isCancelled?.call() ?? false) {
        closeOpened();
        throw _ConnectError(currentL10n.loginCancelled);
      }

      if (!isTarget) {
        final nextHop = chain[i + 1];
        onHopForwarding?.call(i + 1, total, hop, nextHop);
        nextSocket = await forwardNext(client, hop, nextHop);
      }
    }

    final target = opened.removeLast();
    return (client: target, jumpClients: opened);
  } catch (_) {
    nextSocket?.destroy();
    closeOpened();
    rethrow;
  }
}

/// Connects an end-to-end encrypted multi-hop SSH chain `[A, B, ..., target]`
/// using `direct-tcpip` (`forwardLocal`) on each intermediate hop, matching
/// OpenSSH `ProxyJump` (`ssh -J`).
Future<({SSHClient client, List<SSHClient> jumpClients})> openOnionSshClient({
  required List<Host> chain,
  required HostRepository repository,
  required KnownHostsStore knownHosts,
  required SessionPrompts prompts,
  KeyRepository? keys,
  SshSocketConnector? entrySocketConnector,
  void Function(String banner)? onUserauthBanner,
  void Function(SSHClient client)? onIntermediateCreated,
  void Function(SSHClient client)? onTargetCreated,
  void Function(int step, int total, Host hop)? onHopConnecting,
  void Function(int step, int total, Host from, Host to)? onHopForwarding,
  bool Function()? isCancelled,
}) {
  return establishOnionChain<SSHClient>(
    chain: chain,
    isCancelled: isCancelled,
    onHopConnecting: onHopConnecting,
    onHopForwarding: onHopForwarding,
    connectHop: (hop, forwardedSocket, isTarget) => openAuthenticatedSshClient(
      host: hop,
      repository: repository,
      knownHosts: knownHosts,
      prompts: prompts,
      keys: keys,
      connectSocket: forwardedSocket != null
          ? (_, _, _) async => forwardedSocket
          : entrySocketConnector,
      onUserauthBanner: isTarget ? onUserauthBanner : null,
      onClientCreated: (c) {
        if (isTarget) {
          onTargetCreated?.call(c);
        } else {
          onIntermediateCreated?.call(c);
        }
      },
      isCancelled: isCancelled,
    ),
    forwardNext: (prevClient, from, to) async {
      try {
        return await prevClient
            .forwardLocal(to.address, to.port)
            .timeout(const Duration(seconds: 10));
      } catch (e) {
        throw _ConnectError(
          currentL10n.onionHopForwardFailed(
            from.displayName,
            '${to.displayName} (${to.target})',
            '$e',
          ),
        );
      }
    },
    closeClient: (c) => c.close(),
  );
}

Future<List<SSHKeyPair>> _loadHostKeyPairs({
  required Host host,
  required HostSecrets secrets,
  required KeyRepository? keys,
  required SessionPrompts prompts,
}) async {
  String? pem = secrets.privateKey;
  String? passphrase = secrets.passphrase;
  final keyId = host.keyId;
  if (keyId != null) {
    final saved = await keys?.readSecrets(keyId);
    pem = saved?.privateKey;
    passphrase = saved?.passphrase;
    if (pem == null || pem.trim().isEmpty) {
      throw _ConnectError(currentL10n.keyDeletedError);
    }
  }
  if (pem == null || pem.trim().isEmpty) {
    throw _ConnectError(currentL10n.noKeyError);
  }
  if (SSHKeyPair.isEncryptedPem(pem) && (passphrase ?? '').isEmpty) {
    passphrase = await prompts.askSecret(
      title: currentL10n.enterKeyPassphrase,
      message: currentL10n.keyIsEncrypted(host.displayName),
    );
    if (passphrase == null) throw _ConnectError(currentL10n.loginCancelled);
  }
  return SSHKeyPair.fromPem(pem, passphrase);
}

Future<String?> _resolveHostPassword({
  required Host host,
  required HostSecrets secrets,
  required SessionPrompts prompts,
}) async {
  final saved = secrets.password;
  if (saved != null && saved.isNotEmpty) return saved;
  return prompts.askSecret(
    title: currentL10n.enterPassword,
    message: currentL10n.loginTo(host.target),
  );
}

Future<List<String>?> _answerHostKeyboardInteractive({
  required SSHUserInfoRequest request,
  required SessionPrompts prompts,
  required Future<String?> Function() getPassword,
}) async {
  final answers = <String>[];
  var passwordUsed = false;
  for (final p in request.prompts) {
    String? answer;
    if (!p.echo && !passwordUsed) {
      // The usual case: a single hidden "Password:" prompt.
      passwordUsed = true;
      answer = await getPassword();
    } else {
      answer = await prompts.askSecret(
        title: request.name.isNotEmpty
            ? request.name
            : currentL10n.serverVerification,
        message: p.promptText.trim(),
      );
    }
    if (answer == null) return null;
    answers.add(answer);
  }
  return answers;
}

/// Turns connection failures into a short message for the user.
String describeConnectError(Object e, Host host) {
  if (e is _ConnectError) return e.message;
  if (e is ProxyConnectException) return e.message;
  if (e is SocketException) {
    final reason = e.osError?.message ?? e.message;
    return currentL10n.cannotConnect('${host.address}:${host.port}', reason);
  }
  if (e is TimeoutException) {
    return currentL10n.connectTimeout('${host.address}:${host.port}');
  }
  if (e is SSHAuthAbortError) return currentL10n.loginCancelled;
  if (e is SSHAuthFailError) return currentL10n.authFailed;
  if (e is SSHHostkeyError) return currentL10n.hostKeyRejected;
  if (e is SSHKeyDecryptError) return currentL10n.keyWrongPassphrase;
  if (e is SSHKeyDecodeError) return currentL10n.keyFormatShort;
  if (e is SSHError) return currentL10n.sshError('$e');
  return currentL10n.connectFailed('$e');
}

/// Columns [rune] takes in a terminal: 2 for wide (CJK, full-width,
/// emoji), 0 for combining marks, else 1.
int terminalCellWidth(int rune) {
  if ((rune >= 0x0300 && rune <= 0x036F) ||
      (rune >= 0x200B && rune <= 0x200F) ||
      (rune >= 0xFE00 && rune <= 0xFE0F)) {
    return 0;
  }
  if ((rune >= 0x1100 && rune <= 0x115F) ||
      (rune >= 0x2E80 && rune <= 0xA4CF) ||
      (rune >= 0xAC00 && rune <= 0xD7A3) ||
      (rune >= 0xF900 && rune <= 0xFAFF) ||
      (rune >= 0xFE30 && rune <= 0xFE4F) ||
      (rune >= 0xFF00 && rune <= 0xFF60) ||
      (rune >= 0xFFE0 && rune <= 0xFFE6) ||
      (rune >= 0x1F300 && rune <= 0x1FAFF) ||
      (rune >= 0x20000 && rune <= 0x3FFFD)) {
    return 2;
  }
  return 1;
}

int _textWidth(String s) => s.runes.fold(0, (w, r) => w + terminalCellWidth(r));

/// The box drawn above a command the assistant runs, [width] columns wide:
/// [title] centered, a line, then `$ command` (wrapped to fit; at most
/// [maxLines] lines, then "…"). Control and bidi characters in the command
/// are shown as escapes ([visibleCommand]), so it can't redraw or disguise
/// what's on screen.
List<String> aiCommandBox(
  String command,
  int width, {
  String title = 'UESSH AI',
  int maxLines = 12,
}) {
  final inner = width - 2; // between the borders
  final room = inner - 4; // "␣$␣" / "␣␣␣" before, "␣" after
  String row(String text) =>
      '│$text${' ' * (inner - _textWidth(text)).clamp(0, inner)}│';

  final titleWidth = _textWidth(title);
  final left = ((inner - titleWidth) / 2).floor().clamp(0, inner);

  final shown = visibleCommand(command.trim()).replaceAll('\t', '  ');
  final rows = <String>[];
  for (final line in shown.split('\n')) {
    var chunk = StringBuffer();
    var used = 0;
    for (final rune in line.runes) {
      final w = terminalCellWidth(rune);
      if (used + w > room && used > 0) {
        rows.add(chunk.toString());
        chunk = StringBuffer();
        used = 0;
      }
      chunk.writeCharCode(rune);
      used += w;
    }
    rows.add(chunk.toString());
  }
  final cut = rows.length > maxLines;
  final visible = cut ? rows.take(maxLines - 1).toList() : rows;
  return [
    '┌${'─' * inner}┐',
    row('${' ' * left}$title'),
    '├${'─' * inner}┤',
    for (var i = 0; i < visible.length; i++)
      row(' ${i == 0 ? r'$' : ' '} ${visible[i]}'),
    if (cut) row('   …'),
    '└${'─' * inner}┘',
  ];
}
