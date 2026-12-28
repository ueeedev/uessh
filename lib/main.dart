import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:window_manager/window_manager.dart';

import 'app.dart';
import 'arc/bridge.dart';
import 'features/terminal/sessions_providers.dart';
import 'features/mcp/mcp_controller.dart';
import 'core/app_providers.dart';
import 'core/app_log.dart';
import 'core/sandbox_migration.dart';
import 'core/secret_store.dart';
import 'core/system_proxy.dart';
import 'core/vault.dart';
import 'features/hosts/host.dart' show HostsData;
import 'features/hosts/host_repository.dart';
import 'shell/background_mode.dart';
import 'features/settings/app_settings.dart';
import 'features/settings/settings_providers.dart';
import 'material/app.dart' as material;
import 'material/features/mcp/mcp_approval_dialog.dart';
import 'material/features/terminal/session_prompts.dart';
import 'material/navigator.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final proxyOverrides = SystemProxyHttpOverrides();
  // Ensure dart:io HttpClient (AI assistant, update checks, host geo) follows
  // macOS / Windows system proxy settings even when launched from Finder/GUI
  // without shell HTTP_PROXY/HTTPS_PROXY environment variables.
  HttpOverrides.global = proxyOverrides;
  log.captureErrors();
  await windowManager.ensureInitialized();

  const options = WindowOptions(
    title: 'uessh',
    size: Size(1200, 760),
    minimumSize: Size(800, 520),
    center: true,
    // No system title bar: content goes to the top edge. macOS traffic
    // lights float over the sidebar; on Windows the app draws its own
    // caption buttons (WindowCaptionOverlay).
    titleBarStyle: TitleBarStyle.hidden,
    windowButtonVisibility: true,
  );
  windowManager.waitUntilReadyToShow(options, () async {
    await windowManager.show();
    await windowManager.focus();
  });

  final dataDir = await getApplicationSupportDirectory();
  // The macOS app used to be sandboxed: bring over its data once.
  var migrated = false;
  final home = Platform.environment['HOME'];
  if (Platform.isMacOS && home != null) {
    try {
      migrated = await migrateSandboxData(dataDir, home: home);
    } catch (e) {
      // Logged below; the app still starts (with empty data).
      log.warn('app', 'Could not copy data from the sandbox container: $e');
    }
  }
  await log.attachFile(dataDir);
  if (migrated) log.info('app', 'Copied data from the old sandbox container');
  log.info(
    'app',
    'uessh started on ${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
  );
  final detectedProxy = proxyOverrides.resolver.refresh();
  if (detectedProxy.hasProxy) {
    log.info(
      'net',
      'System proxy detected (http=${detectedProxy.httpProxy ?? '-'}, '
          'https=${detectedProxy.httpsProxy ?? '-'})',
    );
  }
  final settings = await SettingsStore(dataDir: dataDir).load();
  final vault = await openDesktopVault(dataDir);

  final (container, app) = createDesktop(dataDir, settings, vault);
  runApp(UncontrolledProviderScope(container: container, child: app));
  await BackgroundMode(container).start();
}

/// Select a single desktop and its prompt handlers at startup. A new preference
/// must not replace the UI under an existing SSH session or approval dialog.
(ProviderContainer, Widget) createDesktop(
  Directory dataDir,
  AppSettings settings,
  Vault vault,
) {
  final useMaterial = settings.uiFramework == UiFramework.material3;
  late final ArcBridge bridge;
  final container = ProviderContainer(
    overrides: [
      dataDirProvider.overrideWithValue(dataDir),
      initialSettingsProvider.overrideWithValue(settings),
      vaultProvider.overrideWithValue(vault),
      if (useMaterial) ...[
        sessionPromptsProvider.overrideWithValue(
          DialogSessionPrompts(rootNavigatorKey),
        ),
        mcpApprovalProvider.overrideWithValue(approveMaterialMcpRequest),
      ] else ...[
        sessionPromptsProvider.overrideWith((_) => bridge),
        mcpApprovalProvider.overrideWithValue(
          (r) => bridge.assistantApprove(r),
        ),
      ],
    ],
  );
  if (useMaterial) return (container, const material.UesshApp());
  bridge = ArcBridge(container);
  return (container, UesshApp(bridge: bridge));
}

/// Opens the encrypted vault. The first time (no vault yet), secrets saved
/// by older versions in the system keychain are moved into it. If the host
/// index needs repair, defer the move without preventing the UI from loading.
Future<Vault> openDesktopVault(
  Directory dataDir, {
  SecretStore? keychain,
}) async {
  const pending = 'uessh.migration.hostsPending';
  final opened = await Vault.open(dataDir);
  final vault = opened.vault;
  if (opened.created || (vault.isUnlocked && vault.read(pending) != null)) {
    late final HostsData hosts;
    try {
      hosts = await HostRepository(
        dataDir: dataDir,
        secrets: MemorySecretStore(),
      ).load();
    } catch (error) {
      // Keep the retry flag inside this vault so a reset also clears it.
      if (opened.created) await vault.write(pending, '1');
      log.warn('vault', 'Host migration deferred (${error.runtimeType})');
      return vault;
    }
    final moved = await migrateKeychainSecrets(
      keychain: keychain ?? KeychainSecretStore(),
      vault: vault,
      keys: [
        for (final h in hosts.hosts)
          for (final key in HostRepository.secretKeys(h.id))
            if (vault.read(key) == null) key,
      ],
    );
    if (!opened.created) await vault.write(pending, null);
    log.info('vault', 'Moved $moved secret(s) from keychain');
  }
  log.info('vault', 'Vault opened (${vault.mode.name} mode)');
  return vault;
}
