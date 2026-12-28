import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import '../core/app_log.dart';
import '../core/app_providers.dart';
import '../core/open_url.dart';
import '../core/proxy_settings.dart';
import '../core/proxy_transport.dart' show testProxyReachability;
import '../core/vault.dart';
import '../features/ai/ai_chat.dart';
import '../features/ai/ai_client.dart';
import '../features/ai/ai_config.dart';
import '../features/ai/ai_history.dart';
import '../features/ai/command_safety.dart';
import '../features/files/file_browser.dart';
import '../features/files/remote_fs.dart';
import '../features/files/uploads.dart';
import '../features/forwarding/forwarding_providers.dart';
import '../features/forwarding/port_forward.dart';
import '../features/forwarding/tunnel_engine.dart';
import '../features/hosts/host.dart';
import '../features/hosts/host_geo.dart';
import '../features/hosts/hosts_providers.dart';
import '../features/hosts/reachability.dart';
import '../features/keys/keys_providers.dart';
import '../features/keys/ssh_key.dart';
import '../features/mcp/mcp_controller.dart';
import '../features/mcp/mcp_server.dart';
import '../features/mcp/mcp_tools.dart';
import '../features/onion/onion_providers.dart';
import '../features/onion/onion_route.dart';
import '../features/security/vault_controller.dart';
import '../features/settings/app_settings.dart';
import '../features/settings/app_updater.dart';
import '../features/settings/settings_providers.dart';
import '../features/settings/update_api.dart';
import '../features/snippets/snippet.dart';
import '../features/snippets/snippet_editor_tabs.dart';
import '../features/snippets/snippet_runner.dart';
import '../features/snippets/snippets_providers.dart';
import '../features/terminal/command_highlight.dart';
import '../features/terminal/known_hosts.dart';
import '../features/terminal/server_stats.dart';
import '../features/terminal/sessions_providers.dart';
import '../features/terminal/terminal_session.dart';
import '../features/terminal/workspace_layout.dart';
import '../l10n/l10n.dart';
import 'terminal_snapshot.dart';

part 'workbench.dart';
part 'assistant.dart';
part 'settings.dart';
part 'sessions.dart';
part 'files.dart';

typedef Json = Map<String, dynamic>;

/// Desktop commands are explicitly dispatched. There is no general-purpose
/// process, file-system, vault, network or provider access from JavaScript.
class ArcBridge implements SessionPrompts {
  ArcBridge(this.ref) {
    _subscriptions.add(ref.listen(hostsProvider, (_, _) => changed()));
    _subscriptions.add(ref.listen(keysProvider, (_, _) => changed()));
    _subscriptions.add(ref.listen(onionRoutesProvider, (_, _) => changed()));
    _subscriptions.add(ref.listen(portForwardsProvider, (_, _) => changed()));
    _subscriptions.add(
      ref.listen(forwardingRuntimeProvider, (_, _) => changed()),
    );
    _subscriptions.add(ref.listen(hostGeoProvider, (_, _) => changed()));
    _subscriptions.add(ref.listen(reachabilityProvider, (_, _) => changed()));
    _subscriptions.add(ref.listen(snippetsProvider, (_, _) => changed()));
    _subscriptions.add(ref.listen(snippetEditorsProvider, (_, _) => changed()));
    _subscriptions.add(ref.listen(mcpControllerProvider, (_, _) => changed()));
    _subscriptions.add(ref.listen(uploadsProvider, (_, _) => changed()));
    _subscriptions.add(
      ref.listen(sessionsProvider, (_, next) {
        _observe(next);
        changed();
      }, fireImmediately: true),
    );
    _subscriptions.add(
      ref.listen(settingsProvider, (prev, next) {
        if (next.autoLockMinutes != prev?.autoLockMinutes) _activity();
        changed();
      }),
    );
    _subscriptions.add(
      ref.listen(vaultControllerProvider, (prev, next) {
        _activity();
        if (next.locked) {
          _dismissAll();
          _out.clear();
          _cancelDrops();
          for (final s in _observed.keys) {
            if (ref.read(aiChatProvider(s.id)).busy) {
              ref.read(aiChatProvider(s.id).notifier).stop();
            }
          }
        } else if (prev == null || prev.locked) {
          _hasUnlocked = true;
          ref.invalidate(aiConfigProvider);
          ref.invalidate(aiHistoryProvider);
          if (_aiSubscriptions.isEmpty) {
            _aiSubscriptions.add(
              ref.listen(aiConfigProvider, (_, _) => changed()),
            );
            _aiSubscriptions.add(
              ref.listen(aiHistoryProvider, (_, _) => changed()),
            );
          }
        }
        changed();
      }, fireImmediately: true),
    );
  }

  final ProviderContainer ref;
  final _subscriptions = <ProviderSubscription<dynamic>>[];
  final _aiSubscriptions = <ProviderSubscription<dynamic>>[];
  final _observed = <TerminalSession, List<ProviderSubscription<dynamic>>>{};
  final _updates = _ArcUpdates();
  final _stats = <String, ({DateTime? since, CpuTimes? times})>{};
  final _drops = <String, _Drop>{};
  final _out = <String, StringBuffer>{};
  int _outputSequence = 0;
  final _prompts =
      <int, ({String kind, Json data, Completer<dynamic> response})>{};
  int _promptId = 0;
  Timer? _idle, _flush, _frame;
  void Function(Json)? _send;
  String _locale = 'zh';
  bool _night = false;
  int? _accent;
  // A normal lock preserves live sessions. Only the initial locked screen
  // can reset a forgotten password without exposing that workspace.
  bool _hasUnlocked = false;
  bool _vaultActionPending = false;
  bool get _locked =>
      ref.read(vaultControllerProvider).locked ||
      !ref.read(vaultProvider).isUnlocked;
  bool _disposed = false;

  void appearance(String locale, bool dark, int? accent) {
    if (_locale == locale && dark == _night && _accent == accent) return;
    _locale = locale;
    _night = dark;
    _accent = accent;
    changed();
  }

  void attach(void Function(Json) send) {
    _send = send;
    _publish();
  }

  void detach() {
    _send = null;
    _dismissAll();
    _out.clear();
    _cancelDrops();
  }

  void dispose() {
    _disposed = true;
    detach();
    _idle?.cancel();
    _flush?.cancel();
    _frame?.cancel();
    _updates.cancelToken?.cancel();
    for (final sub in [..._subscriptions, ..._aiSubscriptions]) {
      sub.close();
    }
    _observe(const SessionsState());
  }

  void _activity() {
    _idle?.cancel();
    final vault = ref.read(vaultControllerProvider);
    final minutes = ref.read(settingsProvider).autoLockMinutes;
    if (vault.hasPassword && !vault.locked && minutes > 0) {
      _idle = Timer(
        Duration(minutes: minutes),
        () => ref.read(vaultControllerProvider.notifier).lock(),
      );
    }
  }

  void _observe(SessionsState state) {
    for (final s in _observed.keys.toList()) {
      if (state.sessions.contains(s)) continue;
      s.removeListener(changed);
      s.onDisplay = null;
      _out.remove(s.id);
      _stats.remove(s.id);
      for (final entry in _drops.entries.toList()) {
        if (entry.value.sessionId == s.id) {
          _drops.remove(entry.key);
          unawaited(entry.value.discard());
        }
      }
      for (final sub in _observed.remove(s)!) {
        sub.close();
      }
      ref.invalidate(aiChatProvider(s.id));
      ref.invalidate(fileBrowserProvider(s.id));
    }
    for (final s in state.sessions) {
      if (_observed.containsKey(s)) continue;
      s.addListener(changed);
      s.onDisplay = (chunk) {
        if (_locked || _send == null) return false;
        (_out[s.id] ??= StringBuffer()).write(chunk);
        _frame ??= Timer(const Duration(milliseconds: 12), _emitOutput);
        return true;
      };
      _observed[s] = [
        ref.listen(aiChatProvider(s.id), (_, _) => changed()),
        ref.listen(fileBrowserProvider(s.id), (_, _) => changed()),
      ];
    }
  }

  void _emitOutput() {
    _frame = null;
    if (!_locked && _out.isNotEmpty) {
      _send?.call({
        'type': 'output',
        'sequence': ++_outputSequence,
        'chunks': {for (final e in _out.entries) e.key: e.value.toString()},
        'spans': {
          for (final s in _observed.keys)
            if (_out.containsKey(s.id)) s.id: s.highlighter.displaySpans(),
        },
      });
    }
    _out.clear();
  }

  void changed() {
    if (_disposed || _send == null) return;
    _flush ??= Timer(const Duration(milliseconds: 24), _publish);
  }

  void _publish() {
    _flush?.cancel();
    _flush = null;
    if (_send == null) return;
    final locked = _locked;
    final prompt = _prompts.entries.firstOrNull;
    final state = <String, dynamic>{
      'locale': _locale,
      'theme': _night ? 'dark' : 'light',
      'platform': Platform.operatingSystem,
      'accent': _accent == null
          ? null
          : '#${(_accent! & 0xffffff).toRadixString(16).padLeft(6, '0')}',
      'locked': locked,
      'settings': locked
          ? {
              'locked': true,
              'hasPassword': true,
              'canResetVault': !_hasUnlocked,
            }
          : settingsState(),
      if (!locked) ...{
        'workbench': workbenchState(),
        'assistant': assistantState(),
        'sessions': sessionsState(),
        'files': filesState(),
        if (prompt != null)
          'prompt': {
            'id': prompt.key,
            'kind': prompt.value.kind,
            'data': prompt.value.data,
          },
      },
    };
    _send?.call({'type': 'state', 'state': state});
  }

  void _dismissAll() {
    for (final p in _prompts.values) {
      p.response.complete(null);
    }
    _prompts.clear();
  }

  Future<dynamic> ask(String kind, Json data) async {
    if (_locked || _send == null) return null;
    final response = Completer<dynamic>();
    _prompts[++_promptId] = (kind: kind, data: data, response: response);
    changed();
    return response.future;
  }

  @override
  Future<bool> confirmHostKey({
    required String hostPort,
    required KnownHostEntry offered,
    KnownHostEntry? previous,
  }) async {
    final l = currentL10n;
    return await ask('fingerprint', {
              'title': previous == null
                  ? l.hostKeyNewTitle
                  : l.hostKeyChangedTitle,
              'message': previous == null
                  ? l.hostKeyNewBody(hostPort)
                  : l.hostKeyChangedBody(hostPort),
              'type': offered.keyType,
              'fingerprint': offered.fingerprint,
              'previous': previous?.fingerprint,
              'previousType': previous?.keyType,
              'accept': previous == null ? l.trustAndConnect : l.trustAnyway,
            }) ==
            true &&
        !_locked;
  }

  @override
  Future<String?> askSecret({
    required String title,
    required String message,
  }) async =>
      await ask('secret', {'title': title, 'message': message}) as String?;

  Future<dynamic> handle(String method, Json args) async {
    switch (method) {
      case 'window.drag':
        return windowManager.startDragging();
      case 'window.minimize':
        return windowManager.minimize();
      case 'window.close':
        return windowManager.close();
      case 'window.maximize':
        if (await windowManager.isMaximized()) {
          return windowManager.unmaximize();
        }
        return windowManager.maximize();
      case 'activity':
        _activity();
        return null;
      case 'sync':
        _publish();
        return null;
    }
    if (_locked && method != 'settings.unlock' && method != 'settings.reset') {
      throw VaultLockedException();
    }
    if (method == 'answer') {
      final id = args['id'];
      if (_prompts.isNotEmpty && id == _prompts.keys.first) {
        _prompts.remove(id)?.response.complete(args['value']);
        changed();
      }
      return null;
    }
    final result = await switch (method.split('.').first) {
      'workbench' => workbenchCall(method, args),
      'settings' => settingsCall(method, args),
      'assistant' => assistantCall(method, args),
      'sessions' => sessionsCall(method, args),
      'files' => filesCall(method, args),
      _ => throw UnsupportedError(method),
    };
    if (_locked && !method.startsWith('settings.')) {
      throw VaultLockedException();
    }
    return result;
  }
}
