import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uessh/app.dart' as arc;
import 'package:uessh/core/json_file.dart';
import 'package:uessh/features/mcp/mcp_controller.dart';
import 'package:uessh/features/settings/app_settings.dart';
import 'package:uessh/features/terminal/sessions_providers.dart';
import 'package:uessh/main.dart' show createDesktop;
import 'package:uessh/material/app.dart' as material;
import 'package:uessh/material/features/mcp/mcp_approval_dialog.dart';
import 'package:uessh/material/features/terminal/session_prompts.dart';

import 'test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('older or unrecognized settings keep Arc UI and the saved theme', () {
    for (final json in [
      {'themeMode': 'dark'},
      {'themeMode': 'dark', 'uiFramework': 'other'},
    ]) {
      final settings = AppSettings.fromJson(json);
      expect(settings.uiFramework, UiFramework.arc);
      expect(settings.themeMode, ThemeMode.dark);
    }
  });

  test(
    'changing desktop does not replace the active SSH prompt handler',
    () async {
      final env = TestEnv();
      addTearDown(env.dispose);
      final (container, app) = createDesktop(
        env.dataDir,
        env.settings,
        env.vault,
      );
      addTearDown(container.dispose);
      final bridge = (app as arc.UesshApp).bridge;
      addTearDown(bridge.dispose);
      await expectLater(
        bridge.handle('settings.set', {
          'key': 'uiFramework',
          'value': 'unknown',
        }),
        throwsArgumentError,
      );
      await bridge.handle('settings.set', {
        'key': 'uiFramework',
        'value': 'material3',
      });
      expect(container.read(sessionPromptsProvider), same(bridge));
      await JsonFile(File('${env.dataDir.path}/settings.json')).flush();
      final settings = await SettingsStore(dataDir: env.dataDir).load();
      expect(settings.uiFramework, UiFramework.material3);
      final next = settings.withLastConnected('host1', DateTime(2026));
      final (native, desktop) = createDesktop(env.dataDir, next, env.vault);
      addTearDown(native.dispose);
      expect(desktop, isA<material.UesshApp>());
      expect(native.read(sessionPromptsProvider), isA<DialogSessionPrompts>());
      expect(native.read(mcpApprovalProvider), approveMaterialMcpRequest);
    },
  );

  testWidgets('Material appearance saves Arc UI without closing Material', (
    tester,
  ) async {
    final env = TestEnv();
    addTearDown(env.dispose);
    env.settings = env.settings.copyWith(uiFramework: UiFramework.material3);
    tester.view.physicalSize = const Size(800, 520);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(overrides: env.overrides, child: const material.UesshApp()),
    );
    await settleIo(tester);
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    await selectSettingsCategory(tester, SettingsCategory.appearance);
    final arcOption = find.byKey(const ValueKey('ui-framework-arc'));
    expect(find.text('当前使用 Material Design 3'), findsOneWidget);
    await tester.tap(arcOption);
    await settleIo(tester);
    expect(find.byType(material.UesshApp), findsOneWidget);
    expect(
      tester.widget<RadioListTile<UiFramework>>(arcOption).selected,
      isTrue,
    );
    final settings = await tester.runAsync(() async {
      await JsonFile(File('${env.dataDir.path}/settings.json')).flush();
      return SettingsStore(dataDir: env.dataDir).load();
    });
    expect(settings?.uiFramework, UiFramework.arc);
    expect(settings?.language, AppLanguage.zh);
  });
}
