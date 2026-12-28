import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uessh/arc/bridge.dart';
import 'package:uessh/core/vault.dart';
import 'package:uessh/features/files/local_fs.dart';
import 'package:uessh/features/files/remote_fs.dart';
import 'package:uessh/features/forwarding/forwarding_providers.dart';
import 'package:uessh/features/hosts/host.dart';
import 'package:uessh/features/hosts/host_repository.dart';
import 'package:uessh/features/hosts/hosts_providers.dart';
import 'package:uessh/features/keys/keys_providers.dart';
import 'package:uessh/features/keys/ssh_key.dart';
import 'package:uessh/features/onion/onion_providers.dart';
import 'package:uessh/features/settings/settings_providers.dart';
import 'package:uessh/features/terminal/known_hosts.dart';
import 'package:uessh/features/terminal/sessions_providers.dart';
import 'package:uessh/features/terminal/terminal_session.dart';

import 'fixture_keys.dart';
import 'test_helpers.dart';

/// Only the session transport is replaced. The real browser reads and writes
/// an isolated directory through LocalFs. No socket or shell is opened.
class _Session extends TerminalSession {
  _Session(
    TestEnv env,
    Host host,
    this.folder, {
    super.jumpHosts,
    super.chainLabel,
  }) : super(
         host: host,
         repository: HostRepository(dataDir: env.dataDir, secrets: env.secrets),
         prompts: FakePrompts(),
         knownHosts: KnownHostsStore(dataDir: env.dataDir),
       );

  final String folder;
  final typed = <String>[];

  @override
  Future<void> connect({bool auto = false}) async {
    status = SessionStatus.connected;
    notifyListeners();
  }

  @override
  Future<String?> shellCwd() async => folder;

  @override
  Future<RemoteFs> remoteFs() async => LocalFs();

  @override
  void sendInput(String data) => typed.add(data);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TestEnv env;
  late ProviderContainer container;
  late ArcBridge bridge;
  late String folder;
  late Json snapshot;

  setUp(() async {
    env = TestEnv();
    final root = await Directory('${env.dataDir.path}/files').create();
    folder = LocalFs().fromNative(root.path);
    container = ProviderContainer(
      overrides: [
        ...env.overrides,
        sessionFactoryProvider.overrideWithValue(
          (host) => _Session(env, host, folder),
        ),
        onionSessionFactoryProvider.overrideWithValue(
          ({
            required Host targetHost,
            required List<Host> jumpHosts,
            String? chainLabel,
          }) => _Session(
            env,
            targetHost,
            folder,
            jumpHosts: jumpHosts,
            chainLabel: chainLabel,
          ),
        ),
        forwardTransportConnectorProvider.overrideWithValue(
          (_, {required isCancelled}) async =>
              throw StateError('offline fixture'),
        ),
      ],
    );
    bridge = ArcBridge(container);
    await container.read(hostsProvider.future);
    await container.read(keysProvider.future);
    await container.read(onionRoutesProvider.future);
    await container.read(portForwardsProvider.future);
    bridge.attach((message) {
      if (message['type'] == 'state') snapshot = message['state'] as Json;
    });
  });

  tearDown(() async {
    // Wait behind background writes made when the fake shell connected.
    await container
        .read(settingsStoreProvider)
        .save(container.read(settingsProvider));
    bridge.dispose();
    container.dispose();
    env.dispose();
  });

  Future<dynamic> work(String method, [Json args = const {}]) =>
      bridge.handle('workbench.$method', args);

  Future<String> createHost(
    String name, {
    int port = 22,
    Json extra = const {},
  }) async {
    await work('saveHost', {
      'label': name,
      'address': '$name.test',
      'port': '$port',
      'username': 'ops',
      'authMethod': 'password',
      ...extra,
    });
    return container.read(hostsProvider).requireValue.hosts.last.id;
  }

  test(
    'group changes retain hosts and secrets stay out of state snapshots',
    () async {
      final id = await createHost(
        'alpha',
        extra: {
          'password': 'secret-fixture',
          'newGroupName': ' Fleet ',
          'icon': {'kind': 'icon', 'symbol': 'cloud', 'color': 0xff1e88e5},
        },
      );
      final group = container.read(hostsProvider).requireValue.groups.single;
      expect(group.name, 'Fleet');
      await work('saveGroup', {'id': group.id, 'name': 'Ops'});
      await expectLater(
        work('saveGroup', {'name': 'ops'}),
        throwsArgumentError,
      );
      await bridge.handle('sync', {});
      final host = snapshot['workbench']['hosts'].single;
      expect(host['groupId'], group.id);
      expect(host['icon']['symbol'], 'cloud');
      expect(host['target'], 'ops@alpha.test');
      expect(snapshot['workbench']['groups'].single['name'], 'Ops');
      expect(jsonEncode(snapshot), isNot(contains('secret-fixture')));
      expect(
        (await work('hostSecrets', {'id': id}))['password'],
        'secret-fixture',
      );
      await work('deleteGroup', {'id': group.id});
      final reloaded = await container.read(hostRepositoryProvider).load();
      expect(reloaded.groups, isEmpty);
      expect(reloaded.hosts.single.groupId, isNull);
      await work('deleteHost', {'id': id});
      expect(container.read(hostsProvider).requireValue.hosts, isEmpty);
      expect(env.secrets.values, isEmpty);
    },
  );

  test(
    'pending or failed host reads cannot overwrite data or secrets',
    () async {
      final file = File('${env.dataDir.path}/hosts.json');
      for (final source in [
        '',
        'null',
        '{"version":2}',
        '{"hosts":[',
        '{"hosts":"invalid"}',
        '{"hosts":[],"groups":"invalid"}',
      ]) {
        await file.writeAsString(source);
        container.invalidate(hostsProvider);
        final read = expectLater(
          container.read(hostsProvider.future),
          throwsFormatException,
        );
        expect(container.read(hostsProvider).isLoading, isTrue);
        await expectLater(work('saveGroup', {'name': 'new'}), throwsStateError);
        await read.timeout(const Duration(seconds: 3));
        expect(
          bridge.workbenchState()['errors']['hosts'],
          contains('hosts.json'),
        );
        await expectLater(
          createHost('replacement', extra: {'password': 'fixture'}),
          throwsStateError,
        );
        await expectLater(work('saveGroup', {'name': 'new'}), throwsStateError);
        expect(await file.readAsString(), source);
        expect(env.secrets.values, isEmpty);
      }
    },
  );

  test('invalid ports and malformed keys fail before persistence', () async {
    await expectLater(createHost('bad', port: 65536), throwsArgumentError);
    await expectLater(
      work('saveKey', {'name': 'Bad', 'privateKey': 'text'}),
      throwsA(isA<InvalidKeyException>()),
    );
    expect(container.read(keysProvider).requireValue, isEmpty);
    expect(container.read(hostsProvider).requireValue.hosts, isEmpty);

    await work('saveKey', {'name': 'Laptop', 'privateKey': fixtureKey});
    final key = container.read(keysProvider).requireValue.single;
    expect(key.fingerprint, fixtureFingerprint);
    expect(key.publicKey, 'ssh-ed25519 $fixturePublicBlob Laptop');
    final id = await createHost(
      'beta',
      extra: {'authMethod': 'key', 'keyId': key.id},
    );
    expect((await work('hostSecrets', {'id': id}))['privateKey'], isEmpty);
    expect(
      (await work('keySecrets', {'id': key.id}))['privateKey'],
      fixtureKey.trim(),
    );
    await bridge.handle('sync', {});
    expect(jsonEncode(snapshot), isNot(contains('PRIVATE KEY')));
    await work('deleteKey', {'id': key.id});
    await expectLater(
      createHost('invalid', extra: {'authMethod': 'key', 'keyId': key.id}),
      throwsStateError,
    );
    expect(container.read(hostsProvider).requireValue.hosts.single.id, id);
  });

  test(
    'multi-hop order and destination survive opening a folder in a new tab',
    () async {
      final a = await createHost('a');
      final b = await createHost('b', port: 2222);
      final c = await createHost('c');
      await expectLater(
        work('saveRoute', {
          'jumpHostIds': [a, a],
          'targetHostId': c,
        }),
        throwsArgumentError,
      );
      await work('saveRoute', {
        'name': 'Via two',
        'jumpHostIds': [b, a],
        'targetHostId': c,
      });
      final route = bridge.workbenchState()['routes'].single;
      expect(route['command'], 'ssh -J ops@b.test:2222,ops@a.test ops@c.test');
      final id = await work('connectRoute', {'id': route['id']});
      await bridge.handle('files.openHere', {'id': id, 'path': folder});
      final sessions = container.read(sessionsProvider).sessions;
      expect(sessions, hasLength(2));
      for (final s in sessions) {
        expect(s.hopChain.map((h) => h.id), [b, a, c]);
        expect(s.chainLabel, 'Via two');
      }
      expect(sessions.last.initialDirectory, folder);
      await work('deleteHost', {'id': a});
      expect(bridge.workbenchState()['routes'].single['available'], isFalse);
      await expectLater(
        work('connectRoute', {'id': route['id']}),
        throwsStateError,
      );
      await work('deleteRoute', {'id': route['id']});
      expect(container.read(onionRoutesProvider).requireValue, isEmpty);
    },
  );

  test('forwarding validates targets, transforms SOCKS rules and reports offline errors', () async {
    final id = await createHost('gateway');
    final args = {
      'type': 'local',
      'hostId': id,
      'bindHost': '127.0.0.1',
      'bindPort': '8123',
      'targetHost': 'service.test',
      'targetPort': '8000',
    };
    await expectLater(
      work('saveForward', {...args, 'targetPort': '0'}),
      throwsArgumentError,
    );
    await work('saveForward', args);
    final rule = bridge.workbenchState()['forwards'].single;
    expect(
      rule['command'],
      'ssh -N -L 127.0.0.1:8123:service.test:8000 ops@gateway.test',
    );
    await work('saveForward', {...args, 'id': rule['id'], 'type': 'dynamic'});
    final updated = bridge.workbenchState()['forwards'].single;
    expect(updated['address'], 'socks5://127.0.0.1:8123');
    expect(updated['targetPort'], 0);
    await work('toggleForward', {'id': rule['id']});
    expect(bridge.workbenchState()['forwards'].single['status'], 'error');
    await work('deleteForward', {'id': rule['id']});
    expect(container.read(portForwardsProvider).requireValue, isEmpty);
  });

  test(
    'file listing, history and selection are scoped to the focused pane',
    () async {
      final host = await createHost('files');
      final id = await work('connect', {'id': host});
      await bridge.handle('files.start', {'id': id});
      expect(bridge.filesState()['path'], folder);
      await bridge.handle('files.mkdir', {'id': id, 'name': 'logs'});
      final rows = await bridge.handle('files.list', {'id': id});
      expect(rows.single['dir'], isTrue);
      final path = rows.single['path'];
      await bridge.handle('files.go', {'id': id, 'path': path});
      await bridge.handle('files.back', {'id': id});
      expect(bridge.filesState()['forward'], isTrue);
      await bridge.handle('files.select', {'id': id, 'value': path});
      await bridge.handle('files.sort', {'id': id, 'value': 'size'});
      await bridge.handle('files.follow', {'id': id, 'value': false});
      await work('connect', {'id': host});
      expect(bridge.filesState()['selected'], isNull);
      expect(bridge.filesState()['follow'], isTrue);
      await bridge.handle('sessions.focus', {'id': id});
      expect(bridge.filesState()['selected'], path);
      expect(bridge.filesState()['sort'], 'size');
      expect(bridge.filesState()['follow'], isFalse);
      await bridge.handle('files.forward', {'id': id});
      expect(bridge.filesState()['path'], path);
    },
  );

  test(
    'folder drops stage chunks, support empty files and permit cancellation',
    () async {
      final host = await createHost('transfer');
      final id = await work('connect', {'id': host});
      final key = await bridge.handle('files.dropStart', {
        'id': id,
        'terminal': true,
      });
      final data = {'id': id, 'key': key};
      await bridge.handle('files.dropChunk', {
        ...data,
        'name': 'sub',
        'directory': true,
      });
      for (final part in ['first ', 'second']) {
        await bridge.handle('files.dropChunk', {
          ...data,
          'name': 'sub/note.txt',
          'append': part == 'second',
          'data': base64Encode(utf8.encode(part)),
        });
      }
      await bridge.handle('files.dropChunk', {
        ...data,
        'name': 'sub/empty',
        'data': '',
      });
      await bridge.handle('files.dropEnd', data);
      final result = await bridge.handle('files.preview', {
        'id': id,
        'path': '$folder/sub/note.txt',
      });
      expect(utf8.decode(base64Decode(result as String)), 'first second');
      final entries = await bridge.handle('files.list', {
        'id': id,
        'path': '$folder/sub',
      });
      expect(entries, hasLength(2));
      expect(
        (entries as List).singleWhere((e) => e['name'] == 'empty')['size'],
        0,
      );
      final cancel = await bridge.handle('files.dropStart', {
        'id': id,
        'path': folder,
      });
      await bridge.handle('files.dropChunk', {
        'id': id,
        'key': cancel,
        'name': 'ignored',
        'data': '',
      });
      await bridge.handle('files.dropEnd', {
        'id': id,
        'key': cancel,
        'cancel': true,
      });
      expect(File(LocalFs().toNative('$folder/ignored')).existsSync(), isFalse);
    },
  );

  test(
    'a locked vault hides the workbench and refuses editor requests',
    () async {
      final id = await createHost('locked');
      env.vault
        ..kdfMemoryKiB = 1024
        ..kdfIterations = 1;
      await bridge.handle('settings.password', {
        'action': 'set',
        'next': 'fixture-passphrase',
      });
      await bridge.handle('settings.lock', {});
      await bridge.handle('sync', {});
      expect(snapshot['locked'], isTrue);
      expect(snapshot.containsKey('workbench'), isFalse);
      await expectLater(
        work('hostSecrets', {'id': id}),
        throwsA(isA<VaultLockedException>()),
      );
    },
  );
}
