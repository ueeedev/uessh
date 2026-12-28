import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uessh/material/features/terminal/terminal_selection.dart';
import 'package:xterm2/xterm.dart';

void main() {
  group('pure selection helpers', () {
    test(
      'computeAnchoredSelectionRange handles forward, backward, CJK, and block',
      () {
        final terminal = Terminal(maxLines: 500);
        terminal.resize(40, 10);
        terminal.write('hello world\r\n');
        terminal.write('中文测试line\r\n');
        terminal.write('third line here\r\n');

        // Forward line drag from (2, 0) to (5, 2).
        final forward = computeAnchoredSelectionRange(
          terminal.buffer,
          anchorCell: const CellOffset(2, 0),
          extentCell: const CellOffset(5, 2),
          mode: SelectionMode.line,
        );
        expect(forward.begin, const CellOffset(2, 0));
        expect(forward.end, const CellOffset(6, 2));

        // Backward line drag from (5, 2) to (2, 0).
        final backward = computeAnchoredSelectionRange(
          terminal.buffer,
          anchorCell: const CellOffset(5, 2),
          extentCell: const CellOffset(2, 0),
          mode: SelectionMode.line,
        );
        expect(backward.begin, const CellOffset(6, 2));
        expect(backward.end, const CellOffset(2, 0));

        // Wide CJK character at row 1: '中' occupies columns 0..1, '文' occupies 2..3.
        // Dragging from the trailing half of '中' (col 1) to trailing half of '文' (col 3)
        // expands cleanly to cover both full glyphs [0, 4).
        final wide = computeAnchoredSelectionRange(
          terminal.buffer,
          anchorCell: const CellOffset(1, 1),
          extentCell: const CellOffset(3, 1),
          mode: SelectionMode.line,
        );
        expect(wide.begin, const CellOffset(0, 1));
        expect(wide.end, const CellOffset(4, 1));
        expect(
          terminal.buffer.getText(BufferRangeLine(wide.begin, wide.end)),
          '中文',
        );

        // Block drag up-and-right from (2, 2) to (6, 0) covers columns [2, 7) on rows 0..2.
        final block = computeAnchoredSelectionRange(
          terminal.buffer,
          anchorCell: const CellOffset(2, 2),
          extentCell: const CellOffset(6, 0),
          mode: SelectionMode.block,
        );
        expect(block.begin, const CellOffset(2, 0));
        expect(block.end, const CellOffset(7, 2));
      },
    );

    test('clampAndResolveExtentCell prevents off-screen overshoot', () {
      final calls = <Offset>[];
      CellOffset fakeCellAt(Offset o) {
        calls.add(o);
        return CellOffset((o.dx ~/ 10).clamp(0, 79), 50 + (o.dy ~/ 20));
      }

      // Pointer 150px above viewport in line mode pins to (0, topVisibleRow).
      final aboveLine = clampAndResolveExtentCell(
        localPosition: const Offset(125, -150),
        viewportSize: const Size(800, 400),
        viewWidth: 80,
        mode: SelectionMode.line,
        cellAt: fakeCellAt,
      );
      expect(aboveLine, const CellOffset(0, 50));
      expect(calls.last.dy, 0);

      // Pointer 150px above viewport in block mode preserves column at topVisibleRow.
      final aboveBlock = clampAndResolveExtentCell(
        localPosition: const Offset(125, -150),
        viewportSize: const Size(800, 400),
        viewWidth: 80,
        mode: SelectionMode.block,
        cellAt: fakeCellAt,
      );
      expect(aboveBlock, const CellOffset(12, 50));

      // Pointer 150px below viewport in line mode pins to (viewWidth - 1, bottomVisibleRow).
      final belowLine = clampAndResolveExtentCell(
        localPosition: const Offset(125, 550),
        viewportSize: const Size(800, 400),
        viewWidth: 80,
        mode: SelectionMode.line,
        cellAt: fakeCellAt,
      );
      expect(belowLine, const CellOffset(79, 69));
    });

    test('computeAutoScrollStep scales smoothly with edge overshoot', () {
      expect(computeAutoScrollStep(localDy: 100, viewportHeight: 400), 0);
      expect(computeAutoScrollStep(localDy: 0, viewportHeight: 400), 0);
      expect(computeAutoScrollStep(localDy: 400, viewportHeight: 400), 0);
      expect(
        computeAutoScrollStep(localDy: -10, viewportHeight: 400),
        lessThan(0),
      );
      expect(computeAutoScrollStep(localDy: -200, viewportHeight: 400), -32.0);
      expect(
        computeAutoScrollStep(localDy: 410, viewportHeight: 400),
        greaterThan(0),
      );
      expect(computeAutoScrollStep(localDy: 600, viewportHeight: 400), 32.0);
    });
  });

  group('cross-screen terminal selection widget tests', () {
    Future<
      ({
        Terminal terminal,
        AnchoredTerminalController controller,
        ScrollController scrollController,
        GlobalKey<TerminalViewState> viewKey,
      })
    >
    pumpTerminal(
      WidgetTester tester, {
      int lineCount = 120,
      int maxLines = 1000,
    }) async {
      tester.view.physicalSize = const Size(900, 500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final terminal = Terminal(maxLines: maxLines);
      final controller = AnchoredTerminalController();
      final scrollController = ScrollController();
      final viewKey = GlobalKey<TerminalViewState>();
      addTearDown(() {
        controller.dispose();
        scrollController.dispose();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              // Leave space above and below so drags can move past both edges.
              padding: const EdgeInsets.symmetric(vertical: 80, horizontal: 40),
              child: TerminalSelectionStabilizer(
                terminal: terminal,
                controller: controller,
                terminalViewKey: viewKey,
                scrollController: scrollController,
                child: TerminalView(
                  terminal,
                  key: viewKey,
                  controller: controller,
                  scrollController: scrollController,
                  padding: const EdgeInsets.all(8),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (var i = 0; i < lineCount; i++) {
        terminal.write(
          'LINE-${i.toString().padLeft(3, '0')}-ABCDEFGHIJKLMNOP\r\n',
        );
      }
      await tester.pumpAndSettle();

      return (
        terminal: terminal,
        controller: controller,
        scrollController: scrollController,
        viewKey: viewKey,
      );
    }

    testWidgets(
      'dragging up while scrolling across multiple screens keeps start anchor pinned (no drift)',
      (tester) async {
        final ctx = await pumpTerminal(tester);
        final rt = ctx.viewKey.currentState!.renderTerminal;
        expect(ctx.scrollController.position.maxScrollExtent, greaterThan(600));

        // Pick a starting point near the bottom of the visible screen.
        final startGlobal = rt.localToGlobal(
          Offset(rt.cellSize.width * 5 + 2, rt.size.height - rt.lineHeight * 2),
        );
        final expectedStartCell = rt.getCellOffset(
          rt.globalToLocal(startGlobal),
        );
        final initialPixels = ctx.scrollController.offset;

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: startGlobal);
        await mouse.down(startGlobal);
        await tester.pump();

        // Move past pan slop to enter active drag selection.
        final midGlobal = startGlobal - Offset(0, rt.lineHeight);
        await mouse.moveTo(midGlobal);
        await tester.pump();
        expect(ctx.controller.selection, isNotNull);

        // Scroll up multiple screens while still holding the mouse button
        // (simulating wheel/trackpad scroll or auto-scroll across pages).
        final scrolledPixels = (initialPixels - rt.size.height * 2.5).clamp(
          0.0,
          ctx.scrollController.position.maxScrollExtent,
        );
        ctx.scrollController.jumpTo(scrolledPixels);
        await tester.pump();

        // Move the mouse slightly at the new viewport position.
        final endGlobal = rt.localToGlobal(
          Offset(rt.cellSize.width * 2 + 2, rt.lineHeight * 1.5),
        );
        await mouse.moveTo(endGlobal);
        await tester.pump();

        final expectedEndCell = rt.getCellOffset(rt.globalToLocal(endGlobal));
        expect(expectedEndCell.y, lessThan(expectedStartCell.y - 20));

        final selection = ctx.controller.selection!;
        // The starting anchor must remain glued to expectedStartCell — zero drift!
        expect(
          selection.begin,
          CellOffset(expectedStartCell.x + 1, expectedStartCell.y),
        );
        expect(selection.end, expectedEndCell);

        final selectedText = ctx.terminal.buffer.getText(selection);
        expect(
          selectedText,
          startsWith(
            'LINE-${expectedEndCell.y.toString().padLeft(3, '0')}-'.substring(
              expectedEndCell.x,
            ),
          ),
        );
        expect(
          selectedText,
          contains(
            'LINE-${(expectedStartCell.y - 1).toString().padLeft(3, '0')}',
          ),
        );
        expect(
          selectedText,
          endsWith(
            'LINE-${expectedStartCell.y.toString().padLeft(3, '0')}'.substring(
              0,
              expectedStartCell.x + 1,
            ),
          ),
        );

        await mouse.up();
        await tester.pumpAndSettle();

        // Selection stays intact after releasing mouse.
        expect(ctx.controller.selection, selection);
      },
    );

    testWidgets(
      'holding cursor above top edge continuously auto-scrolls across screens without anchor drift',
      (tester) async {
        final ctx = await pumpTerminal(tester);
        final rt = ctx.viewKey.currentState!.renderTerminal;
        final initialPixels = ctx.scrollController.offset;
        expect(initialPixels, greaterThan(400));

        final startGlobal = rt.localToGlobal(
          Offset(rt.cellSize.width * 8 + 2, rt.size.height - rt.lineHeight * 3),
        );
        final expectedStartCell = rt.getCellOffset(
          rt.globalToLocal(startGlobal),
        );

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: startGlobal);
        await mouse.down(startGlobal);
        await tester.pump();

        // Drag 50px ABOVE the terminal viewport and hold still.
        final aboveTop = rt.localToGlobal(const Offset(50, -50));
        await mouse.moveTo(aboveTop);

        // Hold stationary for 450ms: must keep scrolling well past the 50px
        // overDrag limit where Flutter's EdgeDraggingAutoScroller stalls.
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }

        final scrolledDistance = initialPixels - ctx.scrollController.offset;
        expect(scrolledDistance, greaterThan(200));

        final selection = ctx.controller.selection!;
        // Start anchor remained completely pinned to expectedStartCell.
        expect(
          selection.begin,
          CellOffset(expectedStartCell.x + 1, expectedStartCell.y),
        );
        // Active end is clamped cleanly to the top visible row (col 0), never
        // overshooting off-screen into invisible lines above the viewport.
        final topVisibleRow = rt.getCellOffset(Offset.zero).y;
        expect(selection.end, CellOffset(0, topVisibleRow));

        await mouse.up();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'dragging down from top across multiple screens keeps top anchor pinned',
      (tester) async {
        final ctx = await pumpTerminal(tester);
        final rt = ctx.viewKey.currentState!.renderTerminal;

        // Scroll to the very top first.
        ctx.scrollController.jumpTo(0);
        await tester.pump();

        final startGlobal = rt.localToGlobal(
          Offset(rt.cellSize.width * 3 + 2, rt.lineHeight * 2.5),
        );
        final expectedStartCell = rt.getCellOffset(
          rt.globalToLocal(startGlobal),
        );

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: startGlobal);
        await mouse.down(startGlobal);
        await tester.pump();

        // Drag past the bottom edge and hold.
        final belowBottom = rt.localToGlobal(Offset(80, rt.size.height + 50));
        await mouse.moveTo(belowBottom);
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }

        expect(ctx.scrollController.offset, greaterThan(200));
        final selection = ctx.controller.selection!;
        expect(selection.begin, expectedStartCell);
        final bottomVisibleRow = rt
            .getCellOffset(Offset(0, rt.size.height - 0.001))
            .y;
        expect(
          selection.end,
          CellOffset(ctx.terminal.viewWidth, bottomVisibleRow),
        );

        await mouse.up();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'Shift+Click extends selection across screens without clearing',
      (tester) async {
        final ctx = await pumpTerminal(tester);
        final rt = ctx.viewKey.currentState!.renderTerminal;

        // Create an initial selection near the bottom via short drag.
        final startGlobal = rt.localToGlobal(
          Offset(rt.cellSize.width * 4 + 2, rt.size.height - rt.lineHeight * 2),
        );
        final anchorCell = rt.getCellOffset(rt.globalToLocal(startGlobal));
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: startGlobal);
        await mouse.down(startGlobal);
        await tester.pump();
        await mouse.moveTo(startGlobal + Offset(rt.cellSize.width * 3, 0));
        await tester.pump();
        await mouse.up();
        await tester.pumpAndSettle();
        expect(ctx.controller.selection, isNotNull);

        // Scroll up to the top of scrollback.
        ctx.scrollController.jumpTo(0);
        await tester.pump();

        // Hold Shift and click row 2 col 1.
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        final shiftTarget = rt.localToGlobal(
          Offset(rt.cellSize.width * 1 + 2, rt.lineHeight * 2.5),
        );
        final targetCell = rt.getCellOffset(rt.globalToLocal(shiftTarget));
        await mouse.down(shiftTarget);
        await tester.pump();
        await mouse.up();
        await tester.pumpAndSettle();
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

        final selection = ctx.controller.selection;
        expect(selection, isNotNull);
        expect(selection!.begin, CellOffset(anchorCell.x + 1, anchorCell.y));
        expect(selection.end, targetCell);

        // Plain click without Shift (after double-tap timeout) clears selection.
        await tester.pump(const Duration(milliseconds: 400));
        await mouse.down(shiftTarget);
        await tester.pump();
        await mouse.up();
        await tester.pumpAndSettle();
        expect(ctx.controller.selection, isNull);
      },
    );

    testWidgets(
      'buffer eviction while dragging keeps anchor attached to the original line',
      (tester) async {
        // Small maxLines so writing new lines evicts old lines from the top.
        final ctx = await pumpTerminal(tester, lineCount: 60, maxLines: 60);
        final rt = ctx.viewKey.currentState!.renderTerminal;

        final startGlobal = rt.localToGlobal(
          Offset(rt.cellSize.width * 5 + 2, rt.size.height - rt.lineHeight * 2),
        );
        final startCellBefore = rt.getCellOffset(rt.globalToLocal(startGlobal));
        final originalLineText = ctx.terminal.buffer.lines[startCellBefore.y]
            .getText();

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: startGlobal);
        await mouse.down(startGlobal);
        await tester.pump();
        await mouse.moveTo(startGlobal - Offset(0, rt.lineHeight));
        await tester.pump();

        // Push 10 new lines -> oldest 10 lines are evicted, shifting every line
        // index upward by 10!
        for (var i = 0; i < 10; i++) {
          ctx.terminal.write('NEW-OUTPUT-$i\r\n');
        }
        await tester.pump();

        // Move mouse up to trigger selection update after eviction.
        await mouse.moveTo(startGlobal - Offset(0, rt.lineHeight * 3));
        await tester.pump();

        final selection = ctx.controller.selection!;
        // The anchor row moved cleanly with the evicted buffer and still points
        // to the exact same text line!
        expect(
          ctx.terminal.buffer.lines[selection.begin.y].getText(),
          originalLineText,
        );

        await mouse.up();
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'does not hijack drag selection when a TUI app enables mouse reporting',
      (tester) async {
        final ctx = await pumpTerminal(tester, lineCount: 40);
        final rt = ctx.viewKey.currentState!.renderTerminal;

        // Enable X10/normal mouse tracking (?1000h) as vim/tmux/htop do.
        ctx.terminal.write('\x1b[?1000h');
        await tester.pump();
        expect(ctx.terminal.mouseMode, isNot(MouseMode.none));

        final startGlobal = rt.localToGlobal(const Offset(40, 100));
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: startGlobal);
        await mouse.down(startGlobal);
        await tester.pump();
        await mouse.moveTo(rt.localToGlobal(const Offset(120, -40)));
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        await mouse.up();
        await tester.pumpAndSettle();

        expect(ctx.controller.selection, isNull);
        expect(ctx.controller.isDragSelectionActive, isFalse);
      },
    );

    testWidgets(
      'holding click and scrolling downward with mouse wheel selects full range without drifting',
      (tester) async {
        final ctx = await pumpTerminal(tester);
        final rt = ctx.viewKey.currentState!.renderTerminal;

        // Start at the top of scrollback.
        ctx.scrollController.jumpTo(0);
        await tester.pump();

        final startGlobal = rt.localToGlobal(
          Offset(rt.cellSize.width * 3 + 2, rt.lineHeight * 2.5),
        );
        final startCell = rt.getCellOffset(rt.globalToLocal(startGlobal));
        expect(startCell, const CellOffset(3, 2));

        // Press primary button and immediately scroll down with mouse wheel
        // (without even moving the pointer past pan slop first!).
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: startGlobal);
        await mouse.down(startGlobal);
        await tester.pump();

        for (var i = 0; i < 6; i++) {
          tester.binding.handlePointerEvent(
            PointerScrollEvent(
              position: startGlobal,
              scrollDelta: const Offset(0, 120),
            ),
          );
          await tester.pump();
        }
        expect(ctx.scrollController.offset, greaterThan(400));

        // Releasing without moving keeps the full cross-screen selection intact.
        await mouse.up();
        await tester.pumpAndSettle();

        final selAfterWheel = ctx.controller.selection;
        expect(selAfterWheel, isNotNull);
        expect(selAfterWheel!.begin, startCell);
        expect(selAfterWheel.end.y, greaterThan(startCell.y + 20));

        final copied = ctx.terminal.buffer.getText(selAfterWheel, true);
        expect(copied, startsWith('E-002-ABCDEFGHIJKLMNOP'));
        expect(
          copied,
          contains(
            'LINE-${(selAfterWheel.end.y - 1).toString().padLeft(3, '0')}',
          ),
        );
      },
    );
  });
}
