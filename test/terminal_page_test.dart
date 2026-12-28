import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uessh/material/app.dart';
import 'package:uessh/features/hosts/host.dart';
import 'package:uessh/features/settings/app_settings.dart';
import 'package:uessh/material/features/terminal/info_panel.dart';
import 'package:uessh/features/terminal/sessions_providers.dart';
import 'package:uessh/material/features/terminal/terminal_page.dart';
import 'package:uessh/material/theme/terminal_theme.dart';
import 'package:xterm2/xterm.dart';

import 'package:uessh/features/ai/ai_config.dart';

import 'test_helpers.dart';

void main() {
  late TestEnv env;
  setUp(() => env = TestEnv());
  tearDown(() => env.dispose());

  /// Opens the terminal page with one session to a port nobody listens
  /// on, so it fails fast without real network access.
  Future<void> pumpWithSession(WidgetTester tester) async {
    final port = (await tester.runAsync(() async {
      final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final p = s.port;
      await s.close();
      return p;
    }))!;
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(overrides: env.overrides, child: const UesshApp()),
    );
    await settleIo(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(UesshApp)),
    );
    container
        .read(sessionsProvider.notifier)
        .open(
          Host(
            id: 'h',
            label: 'test-box',
            address: '127.0.0.1',
            port: port,
            username: 'root',
            authMethod: AuthMethod.password,
          ),
        );
    await tester.pump(); // opening a session shows its tab
    await pumpUntil(tester, () => find.text('重新连接').evaluate().isNotEmpty);
  }

  testWidgets('the terminal sits in a card with rounded corners', (
    tester,
  ) async {
    await pumpWithSession(tester);
    final card = tester.widget<ClipRRect>(
      find.byKey(const ValueKey('terminal-card')),
    );
    expect(card.borderRadius, BorderRadius.circular(terminalCardRadius));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('terminal-card')),
        matching: find.byType(TerminalView),
      ),
      findsOneWidget,
    );
    // Inset from the page edges so the corners are visible.
    final rect = tester.getRect(find.byKey(const ValueKey('terminal-card')));
    final page = tester.getRect(find.byType(TerminalPage));
    expect(rect.right, lessThan(page.right));
    expect(rect.bottom, lessThan(page.bottom));
  });

  testWidgets(
    'terminal context menu shows copy, paste and clear icons on one row',
    (tester) async {
      await pumpWithSession(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(UesshApp)),
      );
      final session = container.read(sessionsProvider).active!;
      session.terminal.write('first line\r\nsecond line\r\nprompt\$ ');
      await tester.pump();

      await tester.tap(find.byType(TerminalView), buttons: kSecondaryButton);
      await tester.pumpAndSettle();

      final copy = find.byKey(const ValueKey('terminal-menu-copy'));
      final paste = find.byKey(const ValueKey('terminal-menu-paste'));
      final clear = find.byKey(const ValueKey('terminal-menu-clear'));
      expect(copy, findsOneWidget);
      expect(paste, findsOneWidget);
      expect(clear, findsOneWidget);

      final copyRect = tester.getRect(copy);
      final pasteRect = tester.getRect(paste);
      final clearRect = tester.getRect(clear);
      expect(copyRect.top, pasteRect.top);
      expect(pasteRect.top, clearRect.top);
      expect(copyRect.right, lessThanOrEqualTo(pasteRect.left));
      expect(pasteRect.right, lessThanOrEqualTo(clearRect.left));

      // Copy is disabled with no selection.
      expect(tester.widget<IconButton>(copy).onPressed, isNull);
      expect(tester.widget<IconButton>(paste).onPressed, isNotNull);
      expect(tester.widget<IconButton>(clear).onPressed, isNotNull);

      // Clear removes previous output while keeping the active prompt line.
      await tester.tap(clear);
      await tester.pumpAndSettle();
      final content = session.terminal.buffer.getText();
      expect(content, isNot(contains('first line')));
      expect(content, isNot(contains('second line')));
      expect(content, contains('prompt\$'));
      await settleIo(tester);
    },
  );

  testWidgets('info panel slides in beside the terminal and is remembered', (
    tester,
  ) async {
    await pumpWithSession(tester);
    expect(find.byType(TerminalInfoPanel), findsNothing);
    final fullWidth = tester
        .getRect(find.byKey(const ValueKey('terminal-card')))
        .width;

    final closedButton = tester.getRect(find.byTooltip('显示信息栏'));
    final closedCard = tester.getRect(
      find.byKey(const ValueKey('terminal-card')),
    );
    expect(closedButton.left - closedCard.right, closeTo(8, 0.5));

    await tester.tap(find.byTooltip('显示信息栏'));
    await tester.pump(); // animation starts on this frame
    await tester.pump(const Duration(milliseconds: 100));
    final mid = tester.getRect(find.byKey(const ValueKey('terminal-card')));
    expect(mid.width, lessThan(fullWidth));
    expect(mid.width, greaterThan(fullWidth - infoPanelWidth - 12));
    await tester.pumpAndSettle();

    final panel = tester.getRect(find.byType(TerminalInfoPanel));
    final card = tester.getRect(find.byKey(const ValueKey('terminal-card')));
    expect(panel.width, infoPanelWidth);
    expect(panel.left, greaterThan(card.right), reason: 'right of terminal');
    expect(card.width, closeTo(fullWidth - infoPanelWidth - 12, 0.5));
    // The rail's buttons sit as close to the panel as to the terminal
    // when it's closed (8 pt), not further.
    final button = tester.getRect(find.byTooltip('隐藏信息栏'));
    expect(button.left - panel.right, closeTo(8, 0.5));

    // The selected tab stays visible while system information waits for SSH.
    expect(find.text('test-box'), findsWidgets);
    expect(
      find.descendant(
        of: find.byType(TerminalInfoPanel),
        matching: find.text('连接失败'),
      ),
      findsNothing,
    );
    expect(find.text('连接后显示服务器的系统信息'), findsOneWidget);

    await settleIo(tester);
    final saved = (await tester.runAsync(
      () => SettingsStore(dataDir: env.dataDir).load(),
    ))!;
    expect(saved.openPanels, {TerminalPanel.info});

    await tester.tap(find.byTooltip('关闭信息栏'));
    await tester.pumpAndSettle();
    expect(find.byType(TerminalInfoPanel), findsNothing);
    expect(
      tester.getRect(find.byKey(const ValueKey('terminal-card'))).width,
      fullWidth,
    );
  });

  group('switching tabs with ⌘/Ctrl + number', () {
    Future<SessionsNotifier> pumpThreeTabs(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(overrides: env.overrides, child: const UesshApp()),
      );
      await settleIo(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(UesshApp)),
      );
      final notifier = container.read(sessionsProvider.notifier);
      for (final name in ['one', 'two', 'three']) {
        // Port 1 is refused at once, so the tabs settle as "failed".
        notifier.open(
          Host(
            id: name,
            label: name,
            address: '127.0.0.1',
            port: 1,
            username: 'root',
            authMethod: AuthMethod.password,
          ),
        );
      }
      await tester.pump(); // opening a session shows its tab
      await settleIo(tester);
      await tester.pumpAndSettle();
      return notifier;
    }

    Future<void> press(
      WidgetTester tester,
      LogicalKeyboardKey mod,
      LogicalKeyboardKey digit,
    ) async {
      await tester.sendKeyDownEvent(mod);
      await tester.sendKeyEvent(digit);
      await tester.sendKeyUpEvent(mod);
      await tester.pumpAndSettle();
    }

    for (final (platform, mod) in [
      (TargetPlatform.macOS, LogicalKeyboardKey.metaLeft),
      (TargetPlatform.windows, LogicalKeyboardKey.controlLeft),
    ]) {
      testWidgets('${platform.name}: 1, 2, 9 = last; missing tab ignored', (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final notifier = await pumpThreeTabs(tester);
        String? active() => notifier.state.active?.host.id;
        expect(active(), 'three');

        bool home() => notifier.state.homeActive;
        // 1 is the workbench; SSH tabs follow; 9 is the last tab.
        await press(tester, mod, LogicalKeyboardKey.digit1);
        expect(home(), isTrue);
        await press(tester, mod, LogicalKeyboardKey.digit2);
        expect(home(), isFalse);
        expect(active(), 'one');
        await press(tester, mod, LogicalKeyboardKey.digit3);
        expect(active(), 'two');
        await press(tester, mod, LogicalKeyboardKey.digit9);
        expect(active(), 'three');
        await press(tester, mod, LogicalKeyboardKey.digit5);
        expect(active(), 'three', reason: 'no 4th SSH tab');
        // Also from the workbench.
        await press(tester, mod, LogicalKeyboardKey.digit1);
        await press(tester, mod, LogicalKeyboardKey.digit2);
        expect(home(), isFalse);
        expect(active(), 'one');
        debugDefaultTargetPlatformOverride = null;
      });
    }
  });

  group('closing tabs', () {
    /// A session stuck in "connecting": the server accepts the TCP
    /// connection but never speaks SSH.
    Future<void> pumpWithLiveSession(WidgetTester tester) async {
      final server = (await tester.runAsync(
        () => ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
      ))!;
      final held = <Socket>[];
      server.listen(held.add);
      addTearDown(() async {
        await tester.runAsync(() async {
          for (final s in held) {
            s.destroy();
          }
          await server.close();
        });
      });
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(overrides: env.overrides, child: const UesshApp()),
      );
      await settleIo(tester);
      ProviderScope.containerOf(tester.element(find.byType(UesshApp)))
          .read(sessionsProvider.notifier)
          .open(
            Host(
              id: 'live',
              label: 'live-box',
              address: '127.0.0.1',
              port: server.port,
              username: 'root',
              authMethod: AuthMethod.password,
            ),
          );
      await tester.pump(); // opening a session shows its tab
      // The connecting animation never settles, so pump by time.
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('正在连接'), findsWidgets);
    }

    Future<void> pressClose(WidgetTester tester, LogicalKeyboardKey mod) async {
      await tester.sendKeyDownEvent(mod);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyW);
      await tester.sendKeyUpEvent(mod);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    final confirm = find.text('关闭标签页？');
    final tab = find.text('live-box');

    testWidgets('macOS: ⌘W asks first; cancel keeps the tab', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await pumpWithLiveSession(tester);

      await pressClose(tester, LogicalKeyboardKey.metaLeft);
      expect(confirm, findsOneWidget);
      expect(find.textContaining('live-box 的 SSH 连接会断开'), findsOneWidget);

      await tester.tap(find.text('取消'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(confirm, findsNothing);
      expect(tab, findsWidgets, reason: 'still open');

      await pressClose(tester, LogicalKeyboardKey.metaLeft);
      await tester.tap(find.widgetWithText(FilledButton, '关闭'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tab, findsNothing);
      // No SSH tabs left: back on the workbench.
      expect(find.byKey(const ValueKey('home-card')), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('Windows: Ctrl+W asks first, Enter confirms', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await pumpWithLiveSession(tester);

      await pressClose(tester, LogicalKeyboardKey.controlLeft);
      expect(confirm, findsOneWidget);
      // A second Ctrl+W while asking doesn't stack another dialog.
      await pressClose(tester, LogicalKeyboardKey.controlLeft);
      expect(confirm, findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tab, findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('the tab close button asks too', (tester) async {
      await pumpWithLiveSession(tester);
      await tester.tap(find.byTooltip('关闭').first);
      await tester.pump(const Duration(milliseconds: 300));
      expect(confirm, findsOneWidget);
    });

    testWidgets('a failed connection closes without asking', (tester) async {
      await pumpWithSession(tester); // connection refused -> failed
      await tester.tap(find.byTooltip('关闭').first);
      await tester.pumpAndSettle();
      expect(confirm, findsNothing);
      // No SSH tabs left: back on the workbench.
      expect(find.byKey(const ValueKey('home-card')), findsOneWidget);
    });
  });

  testWidgets('tabs look like browser tabs: selected one joins the page', (
    tester,
  ) async {
    await pumpWithSession(tester);
    final tab = find.byType(BrowserTab);
    expect(tab, findsOneWidget);

    final painter =
        tester
                .widget<CustomPaint>(
                  find
                      .descendant(of: tab, matching: find.byType(CustomPaint))
                      .first,
                )
                .painter!
            as BrowserTabPainter;
    final scheme = Theme.of(tester.element(tab)).colorScheme;
    // Selected tab = the terminal window's background, unlike the strip.
    expect(painter.fill, terminalThemeFor(scheme).background);
    final strip = tester.widget<ColoredBox>(
      find.byKey(const ValueKey('tab-strip')),
    );
    expect(strip.color, isNot(painter.fill));

    // The tab sits right on top of the terminal card: one piece.
    final tabRect = tester.getRect(tab);
    final card = tester.getRect(find.byKey(const ValueKey('terminal-card')));
    expect(tabRect.bottom, card.top);
    // ...and its curved feet land past the card's rounded corner.
    expect(
      tabRect.left - BrowserTabPainter.foot,
      greaterThanOrEqualTo(card.left + terminalCardRadius),
    );

    // The outline curves out past both sides at the bottom.
    final bounds = BrowserTabPainter.tabPath(const Size(200, 38)).getBounds();
    expect(bounds.left, -BrowserTabPainter.foot);
    expect(bounds.right, 200 + BrowserTabPainter.foot);
  });

  testWidgets('drag the handle to resize the info panel; it is remembered', (
    tester,
  ) async {
    await pumpWithSession(tester);
    await tester.tap(find.byTooltip('显示信息栏'));
    await tester.pumpAndSettle();
    final card = find.byKey(const ValueKey('terminal-card'));
    final handle = find.byKey(const ValueKey('info-panel-handle'));
    final cardBefore = tester.getRect(card).width;
    expect(tester.getRect(find.byType(TerminalInfoPanel)).width, 300);

    // Drag left: the panel grows by the same amount, the terminal shrinks.
    await tester.drag(handle, const Offset(-100, 0));
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byType(TerminalInfoPanel)).width,
      closeTo(400, 1),
    );
    expect(tester.getRect(card).width, closeTo(cardBefore - 100, 1));

    await settleIo(tester);
    final saved = (await tester.runAsync(
      () => SettingsStore(dataDir: env.dataDir).load(),
    ))!;
    expect(saved.infoPanelWidth, closeTo(400, 1));

    // Clamped at both ends.
    await tester.drag(handle, const Offset(800, 0));
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byType(TerminalInfoPanel)).width,
      AppSettings.minInfoPanelWidth,
    );
    await tester.drag(handle, const Offset(-2000, 0));
    await tester.pumpAndSettle();
    final page = tester.getRect(find.byType(TerminalPage)).width;
    expect(
      tester.getRect(find.byType(TerminalInfoPanel)).width,
      lessThanOrEqualTo(page * 0.6),
    );

    // Double-click resets to the default.
    await tester.tap(handle);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(handle);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(TerminalInfoPanel)).width, 300);
  });

  testWidgets('"+" is a square button with the icon centred', (tester) async {
    await pumpWithSession(tester);
    final plus = find.byKey(const ValueKey('new-tab'));
    final box = tester.getRect(plus);
    expect(box.size, const Size.square(newTabButtonSize));
    final icon = tester.getCenter(
      find.descendant(of: plus, matching: find.byIcon(Icons.add)),
    );
    expect((icon - box.center).distance, lessThan(0.5));
    // Vertically centred on the tabs.
    final tab = tester.getRect(find.byType(BrowserTab).first);
    expect((box.center.dy - tab.center.dy).abs(), lessThan(0.5));
  });

  group('new session picker', () {
    void writeHosts() {
      File('${env.dataDir.path}/hosts.json').writeAsStringSync('''
{"version":2,"groups":[{"id":"g","name":"生产"}],"hosts":[
 {"id":"a","label":"alpha","address":"127.0.0.1","port":1,"username":"u","authMethod":"password","groupId":"g"},
 {"id":"b","label":"bravo","address":"127.0.0.1","port":1,"username":"u","authMethod":"password"},
 {"id":"c","label":"charlie","address":"127.0.0.1","port":1,"username":"u","authMethod":"password"}
]}''');
    }

    final picker = find.byKey(const ValueKey('host-picker'));

    testWidgets('"+" after the last tab opens the host list under it', (
      tester,
    ) async {
      writeHosts();
      await pumpWithSession(tester);
      final plus = find.byKey(const ValueKey('new-tab'));
      final lastTab = tester.getRect(find.byType(BrowserTab).last);
      final plusRect = tester.getRect(plus);
      expect(plusRect.left, greaterThanOrEqualTo(lastTab.right));
      expect(
        plusRect.left - lastTab.right,
        lessThan(40),
        reason: 'right after',
      );

      await tester.tap(plus);
      await tester.pumpAndSettle();
      expect(picker, findsOneWidget);
      final p = tester.getRect(picker);
      expect(p.top, greaterThan(plusRect.bottom), reason: 'drops below');
      expect((p.left - plusRect.left).abs(), lessThan(1));
      expect(find.text('生产'), findsOneWidget, reason: 'grouped');
      expect(find.text('alpha'), findsOneWidget);

      // Search, then ↓ + Enter opens the second match.
      await tester.enterText(
        find.descendant(of: picker, matching: find.byType(TextField)),
        'a',
      );
      await tester.pumpAndSettle();
      expect(find.text('alpha'), findsOneWidget);
      expect(find.text('bravo'), findsOneWidget);
      expect(find.text('charlie'), findsOneWidget);
      await tester.enterText(
        find.descendant(of: picker, matching: find.byType(TextField)),
        'r',
      );
      await tester.pumpAndSettle();
      expect(find.text('alpha'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(picker, findsNothing);
      expect(find.byType(BrowserTab), findsNWidgets(2));
      final active = tester
          .widgetList<BrowserTab>(find.byType(BrowserTab))
          .firstWhere((t) => t.selected);
      expect(active.session.host.label, 'charlie');
    });

    testWidgets('clicking a host opens it; Esc closes without opening', (
      tester,
    ) async {
      writeHosts();
      await pumpWithSession(tester);
      await tester.tap(find.byKey(const ValueKey('new-tab')));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(picker, findsNothing);
      expect(find.byType(BrowserTab), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('new-tab')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('bravo'));
      await tester.pumpAndSettle();
      expect(find.byType(BrowserTab), findsNWidgets(2));
    });

    testWidgets('no SSH tabs: the workbench tab, and "+" opens the picker', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(overrides: env.overrides, child: const UesshApp()),
      );
      await settleIo(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-tab')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-card')), findsOneWidget);
      expect(find.byType(BrowserTab), findsNothing);
      await tester.tap(find.byKey(const ValueKey('new-tab')));
      await tester.pumpAndSettle();
      expect(picker, findsOneWidget);

      // No hosts yet: offer to go and add one.
      expect(find.text('还没有主机'), findsWidgets);
      await tester.tap(find.text('去添加主机'));
      await tester.pumpAndSettle();
      expect(picker, findsNothing);
      expect(find.text('新建主机'), findsOneWidget, reason: 'on hosts page');
    });
  });

  group('side panels in two halves', () {
    final info = find.byType(TerminalInfoPanel);
    final ai = find.byKey(const ValueKey('ai-panel'));
    final split = find.byKey(const ValueKey('panel-split-handle'));

    Future<void> openBoth(WidgetTester tester) async {
      await pumpWithSession(tester);
      // The AI panel's settings, loaded outside the fake clock.
      final c = ProviderScope.containerOf(
        tester.element(find.byType(UesshApp)),
      );
      await tester.runAsync(() => c.read(aiConfigProvider.future));
      await tester.tap(find.byTooltip('显示信息栏'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('toggle-ai-panel')));
      await settleIo(tester);
      await tester.pumpAndSettle();
    }

    Future<AppSettings> saved(WidgetTester tester) async {
      await settleIo(tester);
      return (await tester.runAsync(
        () => SettingsStore(dataDir: env.dataDir).load(),
      ))!;
    }

    testWidgets('drag the line between them; double-click: half and half', (
      tester,
    ) async {
      await openBoth(tester);
      final top0 = tester.getRect(info), bottom0 = tester.getRect(ai);
      expect(top0.height, closeTo(bottom0.height, 1));
      expect(bottom0.top - top0.bottom, 12);
      final total = top0.height + bottom0.height;

      await tester.drag(split, const Offset(0, 100));
      await tester.pumpAndSettle();
      final top1 = tester.getRect(info), bottom1 = tester.getRect(ai);
      expect(top1.height, closeTo(top0.height + 100, 1));
      expect(bottom1.height, closeTo(bottom0.height - 100, 1));
      expect(top1.height + bottom1.height, closeTo(total, 0.5));
      expect(
        (await saved(tester)).panelSplit,
        closeTo((top0.height + 100) / total, 0.01),
      );

      // Each half keeps at least 200, with the AI panel fully inside it
      // (laid out at that height, not clipped; no overflow).
      await tester.drag(split, const Offset(0, 2000));
      await tester.pumpAndSettle();
      final half = tester.getRect(
        find.byKey(const ValueKey('panel-half-bottom')),
      );
      expect(half.height, closeTo(200, 1));
      expect(tester.getRect(ai).height, closeTo(200, 1));
      expect(tester.getRect(ai).bottom, lessThanOrEqualTo(half.bottom));

      await tester.tap(split);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(split);
      await tester.pumpAndSettle();
      expect(tester.getRect(info).height, closeTo(total / 2, 1));
    });

    testWidgets('one width for both; dragging the edge widens both', (
      tester,
    ) async {
      await openBoth(tester);
      expect(tester.getRect(info).width, 300);
      expect(tester.getRect(ai).width, 300);
      await tester.drag(
        find.byKey(const ValueKey('info-panel-handle')),
        const Offset(-80, 0),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(info).width, closeTo(380, 1));
      expect(tester.getRect(ai).width, closeTo(380, 1));
      expect(tester.getRect(info).left, tester.getRect(ai).left);
    });

    testWidgets('both open is remembered', (tester) async {
      await openBoth(tester);
      expect((await saved(tester)).openPanels, {
        TerminalPanel.info,
        TerminalPanel.ai,
      });
    });

    testWidgets('resizing panels stays safe between pointer moves', (
      tester,
    ) async {
      await openBoth(tester);
      final gesture = await tester.startGesture(tester.getCenter(split));
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
      await gesture.moveBy(const Offset(0, 30));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(info, findsOneWidget);
      expect(ai, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('panel settings', () {
    test('one panel per half; toggling opens beside or closes', () {
      var s = const AppSettings();
      s = s.togglePanel(TerminalPanel.info);
      expect(s.openPanels, {TerminalPanel.info});
      s = s.togglePanel(TerminalPanel.ai);
      expect(s.panelIn(PanelSlot.top), TerminalPanel.info);
      expect(s.panelIn(PanelSlot.bottom), TerminalPanel.ai);
      s = s.togglePanel(TerminalPanel.info);
      expect(s.openPanels, {TerminalPanel.ai});
      s = s.closePanel(TerminalPanel.ai);
      expect(s.panelsOpen, isFalse);
    });

    test('settings from 0.1.4 (one panel + open flag) carry over', () {
      expect(
        AppSettings.fromJson({'showTerminalInfo': true, 'terminalPanel': 'ai'})
            .openPanels,
        {TerminalPanel.ai},
      );
      expect(
        AppSettings.fromJson({'showTerminalInfo': false, 'terminalPanel': 'ai'})
            .openPanels,
        isEmpty,
      );
      final s = AppSettings.fromJson({
        'openPanels': ['info', 'ai', 'nope'],
        'panelSplit': 5,
      });
      expect(s.openPanels, {TerminalPanel.info, TerminalPanel.ai});
      expect(s.panelSplit, AppSettings.maxPanelSplit);
      final back = AppSettings.fromJson(s.toJson());
      expect(back.openPanels, s.openPanels);
    });
  });

  group('IME key handling', () {
    KeyDownEvent down(LogicalKeyboardKey key, {String? character}) =>
        KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.keyA,
          logicalKey: key,
          character: character,
          timeStamp: Duration.zero,
        );

    test(
      'defers plain printable keys and IME process keys to platform IME',
      () {
        for (final key in [
          LogicalKeyboardKey.keyN,
          LogicalKeyboardKey.digit1,
          LogicalKeyboardKey.comma,
          LogicalKeyboardKey.slash,
          LogicalKeyboardKey.process,
        ]) {
          expect(
            deferPrintableKeyToIme(
              down(key),
              hasInputConnection: true,
              kittyKeyboardMode: 0,
              ctrlPressed: false,
              altPressed: false,
              metaPressed: false,
            ),
            KeyEventResult.skipRemainingHandlers,
            reason: '${key.debugName} should go to IME',
          );
        }
      },
    );

    test('keeps control, navigation, space and shortcut keys in terminal', () {
      for (final key in [
        LogicalKeyboardKey.enter,
        LogicalKeyboardKey.backspace,
        LogicalKeyboardKey.tab,
        LogicalKeyboardKey.escape,
        LogicalKeyboardKey.space,
        LogicalKeyboardKey.arrowUp,
        LogicalKeyboardKey.f1,
        LogicalKeyboardKey.shiftLeft,
      ]) {
        expect(
          deferPrintableKeyToIme(
            down(key),
            hasInputConnection: true,
            kittyKeyboardMode: 0,
            ctrlPressed: false,
            altPressed: false,
            metaPressed: false,
          ),
          KeyEventResult.ignored,
          reason: '${key.debugName} should stay in terminal',
        );
      }
      // Modifiers stay in terminal / shortcuts.
      expect(
        deferPrintableKeyToIme(
          down(LogicalKeyboardKey.keyC),
          hasInputConnection: true,
          kittyKeyboardMode: 0,
          ctrlPressed: true,
          altPressed: false,
          metaPressed: false,
        ),
        KeyEventResult.ignored,
      );
      expect(
        deferPrintableKeyToIme(
          down(LogicalKeyboardKey.keyV),
          hasInputConnection: true,
          kittyKeyboardMode: 0,
          ctrlPressed: false,
          altPressed: false,
          metaPressed: true,
        ),
        KeyEventResult.ignored,
      );
      // Without an input connection or with Kitty report-all-keys, fall back.
      expect(
        deferPrintableKeyToIme(
          down(LogicalKeyboardKey.keyA),
          hasInputConnection: false,
          kittyKeyboardMode: 0,
          ctrlPressed: false,
          altPressed: false,
          metaPressed: false,
        ),
        KeyEventResult.ignored,
      );
      expect(
        deferPrintableKeyToIme(
          down(LogicalKeyboardKey.keyA),
          hasInputConnection: true,
          kittyKeyboardMode: 8,
          ctrlPressed: false,
          altPressed: false,
          metaPressed: false,
        ),
        KeyEventResult.ignored,
      );
    });
  });
}
