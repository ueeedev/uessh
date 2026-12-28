import 'dart:async';
import 'dart:math' show max, min;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:xterm2/xterm.dart';

/// Resolves a global pointer position into a buffer [CellOffset] clamped to
/// the visible terminal viewport.
typedef TerminalExtentResolver = CellOffset? Function(
  Offset globalPosition,
  SelectionMode mode,
);

/// Computes the inclusive selection endpoints `(begin, end)` in [buffer] for a
/// drag from [anchorCell] to [extentCell], honoring wide (width-2) characters
/// and both [SelectionMode.line] and [SelectionMode.block].
({CellOffset begin, CellOffset end}) computeAnchoredSelectionRange(
  Buffer buffer, {
  required CellOffset anchorCell,
  required CellOffset extentCell,
  required SelectionMode mode,
}) {
  final anchor = _clampCell(buffer, anchorCell);
  final extent = _clampCell(buffer, extentCell);
  final anchorStart = _cellSelectionStart(buffer, anchor);
  final anchorEnd = _cellSelectionEnd(buffer, anchor);
  final extentStart = _cellSelectionStart(buffer, extent);
  final extentEnd = _cellSelectionEnd(buffer, extent);

  if (mode == SelectionMode.block) {
    return (
      begin: CellOffset(
        min(anchorStart.x, extentStart.x),
        min(anchor.y, extent.y),
      ),
      end: CellOffset(max(anchorEnd.x, extentEnd.x), max(anchor.y, extent.y)),
    );
  }

  if (extent.isAfterOrSame(anchor)) {
    return (begin: anchorStart, end: extentEnd);
  }
  return (begin: anchorEnd, end: extentStart);
}

CellOffset _clampCell(Buffer buffer, CellOffset cell) {
  final maxRow = max(0, buffer.lines.length - 1);
  final maxCol = max(0, buffer.viewWidth - 1);
  return CellOffset(cell.x.clamp(0, maxCol), cell.y.clamp(0, maxRow));
}

CellOffset _cellSelectionStart(Buffer buffer, CellOffset position) {
  final line = buffer.lines[position.y];
  if (position.x > 0 &&
      line.getWidth(position.x) == 0 &&
      line.getWidth(position.x - 1) == 2) {
    return CellOffset(position.x - 1, position.y);
  }
  return position;
}

CellOffset _cellSelectionEnd(Buffer buffer, CellOffset position) {
  final start = _cellSelectionStart(buffer, position);
  final line = buffer.lines[start.y];
  final width = switch (line.getWidth(start.x)) {
    2 => 2,
    _ => 1,
  };
  return CellOffset(min(start.x + width, buffer.viewWidth), start.y);
}

/// Maps [localPosition] into a buffer cell clamped vertically to the visible
/// viewport so dragging above or below the terminal tracks the visible edge
/// instead of overshooting into off-screen rows.
CellOffset clampAndResolveExtentCell({
  required Offset localPosition,
  required Size viewportSize,
  required int viewWidth,
  required SelectionMode mode,
  required CellOffset Function(Offset clampedLocal) cellAt,
}) {
  if (viewportSize.width <= 0 || viewportSize.height <= 0) {
    return cellAt(localPosition);
  }
  final maxX = max(0.0, viewportSize.width - 0.001);
  final maxY = max(0.0, viewportSize.height - 0.001);
  final clampedX = localPosition.dx.clamp(0.0, maxX);

  if (localPosition.dy < 0) {
    final topCell = cellAt(Offset(clampedX, 0));
    return mode == SelectionMode.line ? CellOffset(0, topCell.y) : topCell;
  }
  if (localPosition.dy >= viewportSize.height) {
    final bottomCell = cellAt(Offset(clampedX, maxY));
    return mode == SelectionMode.line
        ? CellOffset(max(0, viewWidth - 1), bottomCell.y)
        : bottomCell;
  }
  return cellAt(Offset(clampedX, localPosition.dy));
}

/// Per-frame (16ms) vertical scroll step in pixels while dragging past the
/// top or bottom edge of the terminal viewport, or `0` when inside.
double computeAutoScrollStep({
  required double localDy,
  required double viewportHeight,
}) {
  if (viewportHeight <= 0) return 0;
  if (localDy < 0) {
    final overshoot = -localDy;
    return -(overshoot * 0.28).clamp(4.0, 32.0);
  }
  if (localDy > viewportHeight) {
    final overshoot = localDy - viewportHeight;
    return (overshoot * 0.28).clamp(4.0, 32.0);
  }
  return 0;
}

/// A [TerminalController] that pins the drag-selection origin to a real
/// [CellAnchor] in the terminal buffer.
///
/// Upstream `xterm2`'s `TerminalGestureHandler` stores the drag start as a
/// viewport-relative pixel offset (`startDetails.localPosition`) and passes it
/// back into `RenderTerminal.selectCharacters` on every drag move and auto-
/// scroll tick. Whenever the viewport scrolls mid-selection, `getCellOffset`
/// adds the new `_scrollOffset` to the stale viewport pixel, making the
/// selection's starting anchor drift along with the scrollback.
///
/// Anchoring the start to a [CellAnchor] keeps cross-screen selection (both
/// edge auto-scroll and wheel/trackpad scrolling during drag, plus Shift+Click
/// extension) rock-solid even across scrollback eviction.
class AnchoredTerminalController extends TerminalController {
  AnchoredTerminalController({
    super.selectionMode,
    super.pointerInputs,
    super.suspendPointerInput,
  });

  Terminal? _terminal;
  TerminalExtentResolver? _resolveExtent;

  int? _activePointer;
  bool _pointerMoved = false;
  bool _dragSelectionActive = false;
  Offset? _lastPointerGlobal;
  SelectionMode _activeDragMode = SelectionMode.line;
  bool _suppressNextClear = false;

  /// Anchor created at mouse-down for the in-progress drag.
  CellAnchor? _dragAnchor;

  /// Anchor of the start cell of the current committed selection, kept alive
  /// so Shift+Click across screens can extend from the exact original cell.
  CellAnchor? _stableSelectionAnchor;

  bool get isDragSelectionActive => _dragSelectionActive;

  Offset? get lastPointerGlobal => _lastPointerGlobal;

  void attachViewport({
    required Terminal terminal,
    required TerminalExtentResolver resolveExtent,
  }) {
    if (_terminal != terminal) {
      _endDragState();
      _clearStableAnchor();
    }
    _terminal = terminal;
    _resolveExtent = resolveExtent;
  }

  void detachViewport(Terminal terminal) {
    if (_terminal != terminal) return;
    _endDragState();
    _terminal = null;
    _resolveExtent = null;
  }

  void beginPointerPress({
    required int pointer,
    required Offset globalPosition,
    required CellOffset cell,
    required bool shiftPressed,
    required SelectionMode mode,
  }) {
    _endDragState();
    final terminal = _terminal;
    if (terminal == null) return;
    final buffer = terminal.buffer;
    if (buffer.lines.length == 0 || buffer.viewWidth <= 0) return;

    final clampedCell = _clampCell(buffer, cell);

    // Shift+Click extends an existing local selection across screens instead
    // of letting TerminalView._onTapDown clear it.
    final canShiftExtend =
        shiftPressed &&
        (terminal.mouseMode == MouseMode.none ||
            !terminal.mouseShiftCaptureMode);
    if (canShiftExtend) {
      final existing = selectionFor(buffer);
      if (existing != null) {
        final anchorCell =
            (_stableSelectionAnchor != null &&
                buffer.ownsAnchor(_stableSelectionAnchor!))
            ? _stableSelectionAnchor!.offset
            : _clampCell(buffer, existing.begin);
        _dragAnchor = buffer.createAnchorFromOffset(anchorCell);
        _activePointer = pointer;
        _pointerMoved = false;
        _dragSelectionActive = true;
        _lastPointerGlobal = globalPosition;
        _activeDragMode = mode;
        _suppressNextClear = true;
        _applyAnchoredSelection(
          buffer,
          anchorCell: anchorCell,
          extentCell: clampedCell,
          mode: mode,
        );
        return;
      }
    }

    _dragAnchor = buffer.createAnchorFromOffset(clampedCell);
    _activePointer = pointer;
    _pointerMoved = false;
    _dragSelectionActive = false;
    _lastPointerGlobal = globalPosition;
    _activeDragMode = mode;
  }

  void updatePointerMove({
    required int pointer,
    required Offset globalPosition,
    required SelectionMode mode,
  }) {
    if (_activePointer != pointer) return;
    _pointerMoved = true;
    _lastPointerGlobal = globalPosition;
    _activeDragMode = mode;
  }

  void endPointerPress(int pointer) {
    if (_activePointer != pointer) return;
    if (_suppressNextClear) {
      // TapGestureRecognizer dispatches onTapDown synchronously later inside
      // the same PointerUpEvent. Reset right after this turn if unused.
      Future<void>.microtask(() => _suppressNextClear = false);
    }
    _endDragState();
  }

  /// Recomputes the active drag selection after the terminal scrolls (whether
  /// from edge auto-scroll, mouse wheel, or trackpad) while keeping the start
  /// anchor pinned to its original buffer line and column.
  void syncDragSelectionOnScroll({bool shiftPressed = false}) {
    if (_activePointer == null) return;
    final terminal = _terminal;
    final resolveExtent = _resolveExtent;
    final anchor = _dragAnchor;
    final pointer = _lastPointerGlobal;
    if (terminal == null ||
        resolveExtent == null ||
        anchor == null ||
        pointer == null) {
      return;
    }
    final buffer = terminal.buffer;
    if (!buffer.ownsAnchor(anchor)) {
      _endDragState();
      return;
    }
    final extentCell = resolveExtent(pointer, _activeDragMode);
    if (extentCell == null) return;

    if (!_dragSelectionActive) {
      // Allow starting a cross-screen selection by holding primary click and
      // scrolling with the wheel/trackpad even before moving the pointer past
      // pan slop, as long as a TUI app is not capturing pointer drags.
      final appOwnsDrag =
          terminal.mouseMode != MouseMode.none &&
          (!shiftPressed || terminal.mouseShiftCaptureMode);
      if (appOwnsDrag || extentCell == anchor.offset) return;
      _dragSelectionActive = true;
      if (!_pointerMoved) {
        // Prevent TapGestureRecognizer from clearing the scroll-dragged
        // selection on PointerUp when the mouse stayed stationary.
        _suppressNextClear = true;
      }
    }

    _applyAnchoredSelection(
      buffer,
      anchorCell: anchor.offset,
      extentCell: extentCell,
      mode: _activeDragMode,
    );
  }

  @override
  void setSelection(CellAnchor base, CellAnchor extent, {SelectionMode? mode}) {
    final isDragUpdate =
        _activePointer != null && (_pointerMoved || _dragSelectionActive);
    final terminal = _terminal;
    final resolveExtent = _resolveExtent;
    final anchor = _dragAnchor;
    final pointer = _lastPointerGlobal;

    if (isDragUpdate &&
        terminal != null &&
        resolveExtent != null &&
        anchor != null &&
        pointer != null &&
        terminal.buffer.ownsAnchor(anchor)) {
      final effectiveMode = mode ?? _activeDragMode;
      _activeDragMode = effectiveMode;
      _dragSelectionActive = true;
      final extentCell = resolveExtent(pointer, effectiveMode);
      if (extentCell != null) {
        base.dispose();
        extent.dispose();
        _applyAnchoredSelection(
          terminal.buffer,
          anchorCell: anchor.offset,
          extentCell: extentCell,
          mode: effectiveMode,
        );
        return;
      }
    }

    _clearStableAnchor();
    super.setSelection(base, extent, mode: mode);
  }

  @override
  void clearSelection() {
    if (_suppressNextClear) {
      _suppressNextClear = false;
      return;
    }
    _clearStableAnchor();
    _dragSelectionActive = false;
    super.clearSelection();
  }

  void _applyAnchoredSelection(
    Buffer buffer, {
    required CellOffset anchorCell,
    required CellOffset extentCell,
    required SelectionMode mode,
  }) {
    final range = computeAnchoredSelectionRange(
      buffer,
      anchorCell: anchorCell,
      extentCell: extentCell,
      mode: mode,
    );
    final current = selectionFor(buffer);
    if (current != null &&
        selectionMode == mode &&
        current.begin == range.begin &&
        current.end == range.end) {
      return;
    }
    _setStableAnchor(buffer, anchorCell);
    super.setSelection(
      buffer.createAnchorFromOffset(range.begin),
      buffer.createAnchorFromOffset(range.end),
      mode: mode,
    );
  }

  void _setStableAnchor(Buffer buffer, CellOffset cell) {
    final clamped = _clampCell(buffer, cell);
    if (_stableSelectionAnchor != null &&
        buffer.ownsAnchor(_stableSelectionAnchor!) &&
        _stableSelectionAnchor!.offset == clamped) {
      return;
    }
    _clearStableAnchor();
    _stableSelectionAnchor = buffer.createAnchorFromOffset(clamped);
  }

  void _clearStableAnchor() {
    _stableSelectionAnchor?.dispose();
    _stableSelectionAnchor = null;
  }

  void _endDragState() {
    _dragAnchor?.dispose();
    _dragAnchor = null;
    _activePointer = null;
    _pointerMoved = false;
    _dragSelectionActive = false;
    _lastPointerGlobal = null;
  }

  @override
  void dispose() {
    _endDragState();
    _clearStableAnchor();
    _terminal = null;
    _resolveExtent = null;
    super.dispose();
  }
}

/// Wraps a [TerminalView] to stabilize cross-screen drag selection:
///
/// 1. Captures the mouse-down buffer cell as a real [CellAnchor] so scrolling
///    across screens never drifts the start of the selection.
/// 2. Updates the selection live when scrolling with a mouse wheel, trackpad,
///    or edge auto-scroll while holding the primary mouse button.
/// 3. Continues smooth edge auto-scrolling when holding the cursor past the
///    top or bottom edge of the viewport (Flutter's `EdgeDraggingAutoScroller`
///    used by `xterm2` stops after `overDrag` pixels when the pointer pauses).
class TerminalSelectionStabilizer extends StatefulWidget {
  const TerminalSelectionStabilizer({
    super.key,
    required this.terminal,
    required this.controller,
    required this.terminalViewKey,
    required this.scrollController,
    required this.child,
  });

  final Terminal terminal;
  final AnchoredTerminalController controller;
  final GlobalKey<TerminalViewState> terminalViewKey;
  final ScrollController scrollController;
  final Widget child;

  @override
  State<TerminalSelectionStabilizer> createState() =>
      _TerminalSelectionStabilizerState();
}

class _TerminalSelectionStabilizerState
    extends State<TerminalSelectionStabilizer> {
  Timer? _autoScrollTimer;
  int? _trackedPointer;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  @override
  void didUpdateWidget(TerminalSelectionStabilizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollController != widget.scrollController) {
      oldWidget.scrollController.removeListener(_onScrollChanged);
      widget.scrollController.addListener(_onScrollChanged);
    }
    if (oldWidget.controller != widget.controller ||
        oldWidget.terminal != widget.terminal) {
      oldWidget.controller.detachViewport(oldWidget.terminal);
      _stopAutoScroll();
      _trackedPointer = null;
      widget.controller.attachViewport(
        terminal: widget.terminal,
        resolveExtent: _resolveClampedExtent,
      );
    }
  }

  @override
  void dispose() {
    _stopAutoScroll();
    widget.scrollController.removeListener(_onScrollChanged);
    widget.controller.detachViewport(widget.terminal);
    super.dispose();
  }

  void _attach() {
    widget.scrollController.addListener(_onScrollChanged);
    widget.controller.attachViewport(
      terminal: widget.terminal,
      resolveExtent: _resolveClampedExtent,
    );
  }

  void _onScrollChanged() {
    widget.controller.syncDragSelectionOnScroll(shiftPressed: _isShiftPressed);
  }

  SelectionMode _currentSelectionMode() {
    final keys = HardwareKeyboard.instance.logicalKeysPressed;
    final altPressed =
        keys.contains(LogicalKeyboardKey.altLeft) ||
        keys.contains(LogicalKeyboardKey.altRight);
    return altPressed ? SelectionMode.block : SelectionMode.line;
  }

  bool get _isShiftPressed {
    final keys = HardwareKeyboard.instance.logicalKeysPressed;
    return keys.contains(LogicalKeyboardKey.shiftLeft) ||
        keys.contains(LogicalKeyboardKey.shiftRight);
  }

  CellOffset? _resolveClampedExtent(Offset globalPosition, SelectionMode mode) {
    final viewState = widget.terminalViewKey.currentState;
    if (viewState == null) return null;
    try {
      final renderTerminal = viewState.renderTerminal;
      final local = renderTerminal.globalToLocal(globalPosition);
      return clampAndResolveExtentCell(
        localPosition: local,
        viewportSize: renderTerminal.size,
        viewWidth: widget.terminal.viewWidth,
        mode: mode,
        cellAt: renderTerminal.getCellOffset,
      );
    } catch (_) {
      return null;
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.mouse) return;
    if ((event.buttons & kPrimaryMouseButton) == 0) return;

    final viewState = widget.terminalViewKey.currentState;
    if (viewState == null) return;
    try {
      final renderTerminal = viewState.renderTerminal;
      final local = renderTerminal.globalToLocal(event.position);
      final clampedLocal = Offset(
        local.dx.clamp(0.0, max(0.0, renderTerminal.size.width - 0.001)),
        local.dy.clamp(0.0, max(0.0, renderTerminal.size.height - 0.001)),
      );
      final cell = renderTerminal.getCellOffset(clampedLocal);
      _trackedPointer = event.pointer;
      widget.controller.beginPointerPress(
        pointer: event.pointer,
        globalPosition: event.position,
        cell: cell,
        shiftPressed: _isShiftPressed,
        mode: _currentSelectionMode(),
      );
    } catch (_) {
      // Viewport not mounted yet.
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_trackedPointer != event.pointer) return;
    widget.controller.updatePointerMove(
      pointer: event.pointer,
      globalPosition: event.position,
      mode: _currentSelectionMode(),
    );
    _updateAutoScrollTimer(event.position);
  }

  void _onPointerUp(PointerUpEvent event) {
    if (_trackedPointer != event.pointer) return;
    _trackedPointer = null;
    _stopAutoScroll();
    widget.controller.endPointerPress(event.pointer);
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (_trackedPointer != event.pointer) return;
    _trackedPointer = null;
    _stopAutoScroll();
    widget.controller.endPointerPress(event.pointer);
  }

  void _updateAutoScrollTimer(Offset globalPosition) {
    final viewState = widget.terminalViewKey.currentState;
    if (viewState == null) {
      _stopAutoScroll();
      return;
    }
    try {
      final renderTerminal = viewState.renderTerminal;
      final local = renderTerminal.globalToLocal(globalPosition);
      final step = computeAutoScrollStep(
        localDy: local.dy,
        viewportHeight: renderTerminal.size.height,
      );
      if (step == 0) {
        _stopAutoScroll();
      } else {
        _autoScrollTimer ??= Timer.periodic(
          const Duration(milliseconds: 16),
          _onAutoScrollTick,
        );
      }
    } catch (_) {
      _stopAutoScroll();
    }
  }

  void _onAutoScrollTick(Timer timer) {
    if (!mounted || _trackedPointer == null) {
      _stopAutoScroll();
      return;
    }
    if (!widget.controller.isDragSelectionActive) return;
    final pointer = widget.controller.lastPointerGlobal;
    final viewState = widget.terminalViewKey.currentState;
    if (pointer == null ||
        viewState == null ||
        !widget.scrollController.hasClients) {
      return;
    }
    final position = widget.scrollController.position;
    if (position.maxScrollExtent <= position.minScrollExtent) return;
    // Yield while xterm2's EdgeDraggingAutoScroller is actively animating so
    // we never interrupt its animateTo and trigger a tight re-scroll loop.
    if (position.isScrollingNotifier.value) return;

    try {
      final renderTerminal = viewState.renderTerminal;
      final local = renderTerminal.globalToLocal(pointer);
      final step = computeAutoScrollStep(
        localDy: local.dy,
        viewportHeight: renderTerminal.size.height,
      );
      if (step == 0) {
        _stopAutoScroll();
        return;
      }
      final target = (position.pixels + step).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if ((target - position.pixels).abs() < 0.5) return;
      position.jumpTo(target.toDouble());
    } catch (_) {
      _stopAutoScroll();
    }
  }

  void _stopAutoScroll() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerCancel,
      child: widget.child,
    );
  }
}
