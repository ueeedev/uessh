import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uessh/arc/bridge.dart';
import 'package:uessh/core/vault.dart';

import 'test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TestEnv env;
  late ProviderContainer ref;
  late ArcBridge bridge;
  late Json state;

  setUp(() async {
    env = TestEnv();
    final vault = (await Vault.open(env.dataDir)).vault
      ..kdfMemoryKiB = 1024
      ..kdfIterations = 1;
    await vault.write('fixture', 'preserved');
    await vault.setPassword('fixture-example');
    env.vault = (await Vault.open(env.dataDir)).vault;
    ref = ProviderContainer(overrides: env.overrides);
    bridge = ArcBridge(ref);
    bridge.attach((message) {
      if (message['type'] == 'state') state = message['state'] as Json;
    });
  });
  tearDown(() {
    bridge.dispose();
    ref.dispose();
    env.dispose();
  });

  test('a confirmed reset is available on a locked cold start', () async {
    expect(state['locked'], isTrue);
    expect(state['settings']['canResetVault'], isTrue);
    await expectLater(
      bridge.handle('settings.reset', {'confirm': ''}),
      throwsA(isA<VaultLockedException>()),
    );
    expect(env.vault.isUnlocked, isFalse);
    await bridge.handle('settings.reset', {'confirm': 'RESET'});
    await bridge.handle('sync', {});
    expect(state['locked'], isFalse);
    expect(env.vault.read('fixture'), isNull);
  });

  test('locking a live workspace permits unlock but never reset', () async {
    final opening = bridge.handle('settings.unlock', {
      'password': 'fixture-example',
    });
    await expectLater(
      bridge.handle('settings.reset', {'confirm': 'RESET'}),
      throwsA(isA<VaultLockedException>()),
    );
    await opening;
    await bridge.handle('settings.lock', {});
    await bridge.handle('sync', {});
    expect(state['locked'], isTrue);
    expect(state['settings']['canResetVault'], isFalse);
    expect(state.containsKey('sessions'), isFalse);
    await expectLater(
      bridge.handle('settings.reset', {'confirm': 'RESET'}),
      throwsA(isA<VaultLockedException>()),
    );
    expect(env.vault.isUnlocked, isFalse);
    await bridge.handle('settings.unlock', {'password': 'fixture-example'});
    await bridge.handle('sync', {});
    expect(state['locked'], isFalse);
    expect(env.vault.read('fixture'), 'preserved');
  });
}
