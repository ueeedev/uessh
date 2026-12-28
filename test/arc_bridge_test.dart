import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uessh/arc/bridge.dart';
import 'package:uessh/features/hosts/host_repository.dart';
import 'package:uessh/features/settings/settings_providers.dart';
import 'package:uessh/features/terminal/known_hosts.dart';
import 'package:uessh/features/terminal/sessions_providers.dart';
import 'package:uessh/features/terminal/terminal_session.dart';

import 'test_helpers.dart';

class _Pty extends TerminalSession {
  _Pty(TestEnv env)
    : super(
        host: localHost(),
        repository: HostRepository(dataDir: env.dataDir, secrets: env.secrets),
        knownHosts: KnownHostsStore(dataDir: env.dataDir),
        prompts: FakePrompts(),
      );

  final input = <String>[];

  @override
  bool get isLocal => true;

  @override
  Future<void> connect({bool auto = false}) async {
    status = SessionStatus.connected;
    terminal.onOutput = (text) {
      input.add(text);
      highlighter.onInput(text);
      onUserInput?.call(text);
    };
    notifyListeners();
  }

  @override
  void sendInput(String data) => input.add(data);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TestEnv env;
  late ArcBridge bridge;
  late ProviderContainer ref;
  late Json state;
  late Completer<Json> output;

  setUp(() {
    env = TestEnv();
    ref = ProviderContainer(
      overrides: [
        ...env.overrides,
        sessionFactoryProvider.overrideWithValue((_) => _Pty(env)),
      ],
    );
    output = Completer<Json>();
    bridge = ArcBridge(ref);
    bridge.attach((message) {
      final decoded = jsonDecode(jsonEncode(message)) as Json;
      if (decoded['type'] == 'state') state = decoded['state'];
      if (decoded['type'] == 'output' && !output.isCompleted) {
        output.complete(decoded);
      }
    });
  });
  tearDown(() async {
    await ref.read(settingsStoreProvider).save(ref.read(settingsProvider));
    bridge.dispose();
    ref.dispose();
    env.dispose();
  });

  test(
    'manual update check joining startup still reports an ignored release',
    () async {
      env.updates.version = '9.0.0';
      ref
          .read(settingsProvider.notifier)
          .update((s) => s.copyWith(ignoredUpdateVersion: env.updates.version));
      final results = await Future.wait([
        bridge.handle('settings.check', {}),
        bridge.handle('settings.check', {'manual': true}),
      ]);
      expect(results, [null, true]);
      expect(env.updates.checks, 1);
      await bridge.handle('sync', {});
      expect(state['settings']['update']['latest'], env.updates.version);
    },
  );

  test(
    'the first pending prompt owns the response and detaching denies trust',
    () async {
      final trust = bridge.confirmHostKey(
        hostPort: 'host.test:22',
        offered: const KnownHostEntry('ssh-ed25519', 'new'),
        previous: const KnownHostEntry('ssh-ed25519', 'previous'),
      );
      final secret = bridge.askSecret(title: 'passphrase', message: 'fixture');
      await bridge.handle('sync', {});
      expect(state['prompt']['data']['previous'], 'previous');
      final first = state['prompt']['id'] as int;
      await bridge.handle('answer', {'id': first + 1, 'value': 'stale'});
      await bridge.handle('answer', {'id': first, 'value': true});
      expect(await trust, isTrue);
      await bridge.handle('sync', {});
      expect(state['prompt']['kind'], 'secret');
      bridge.detach();
      expect(await secret, isNull);
      expect(
        await bridge.confirmHostKey(
          hostPort: 'other.test:22',
          offered: const KnownHostEntry('ssh-ed25519', 'key'),
        ),
        isFalse,
      );
    },
  );

  test('terminal renders a single stream, mirrors input once and restores the visible cells', () async {
    final id = await bridge.handle('sessions.local', {});
    final s = ref.read(sessionsProvider).active! as _Pty;
    await bridge.handle('sessions.size', {'id': id, 'cols': 120, 'rows': 40});
    s.writeTerminal('\x1b[6n\$ ');
    expect(
      s.input,
      isEmpty,
      reason: 'Only the visible emulator answers cursor position queries',
    );
    await bridge.handle('sessions.input', {'id': id, 'text': 'echo'});
    s.writeTerminal('echo');
    s.highlighter.afterOutput();
    final event = await output.future.timeout(const Duration(seconds: 5));
    expect(event['chunks'][id], '\x1b[6n\$ echo');
    expect(event['spans'][id], isNotEmpty);
    expect(s.input, ['echo']);
    final restored = await bridge.handle('sessions.restore', {'id': id});
    expect(restored['sequence'], event['sequence']);
    expect(restored['cols'], 120);
    expect(restored['text'], contains('echo'));
    expect(restored['text'], isNot(contains('\x1b[6n')));
  });

  test(
    'split, broadcast, zoom and close dispatch to the same Dart sessions',
    () async {
      final first = await bridge.handle('sessions.local', {});
      final next = await bridge.handle('sessions.open', {
        'id': first,
        'side': 'right',
        'hostId': localHostId,
      });
      final sessions = ref.read(sessionsProvider);
      final tab = sessions.activeTab!;
      await bridge.handle('sessions.broadcast', {'id': tab.id});
      await bridge.handle('sessions.reply', {'id': first, 'text': '\x1b[2;3R'});
      expect((sessions.session(first)! as _Pty).input, ['\x1b[2;3R']);
      expect((sessions.session(next)! as _Pty).input, isEmpty);
      await bridge.handle('sessions.input', {'id': first, 'text': 'x'});
      expect((sessions.session(next)! as _Pty).input, ['x']);
      await bridge.handle('sessions.zoom', {'id': next});
      await bridge.handle('sync', {});
      expect(state['sessions']['tabs'].single['zoomed'], next);
      expect(state['sessions']['tabs'].single['layout']['axis'], 'row');
      await bridge.handle('sessions.closeTab', {'id': tab.id});
      expect(ref.read(sessionsProvider).sessions, isEmpty);
      await expectLater(
        bridge.handle('sessions.input', {'id': next, 'text': 'x'}),
        throwsStateError,
      );
    },
  );

  test(
    'an inactive desktop lets the Dart emulator answer only its own PTY',
    () async {
      final id = await bridge.handle('sessions.local', {});
      final s = ref.read(sessionsProvider).session(id)! as _Pty;
      bridge.detach();
      s.writeTerminal('\x1b[6n');
      expect(s.input, ['\x1b[1;1R']);
    },
  );

  test('shell appearance is serializable and settings stay typed', () async {
    bridge.appearance('en', true, 0xff4477aa);
    await bridge.handle('settings.set', {
      'key': 'showFilePanel',
      'value': true,
    });
    await bridge.handle('sync', {});
    expect(state['accent'], '#4477aa');
    expect(state['locale'], 'en');
    expect(state['theme'], 'dark');
    expect(state['settings']['showFilePanel'], isTrue);
    await expectLater(
      bridge.handle('settings.set', {'key': 'autoLockMinutes', 'value': -1}),
      throwsArgumentError,
    );
    await expectLater(bridge.handle('unknown', {}), throwsUnsupportedError);
  });
}
