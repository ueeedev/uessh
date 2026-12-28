import 'dart:math' show min;

import 'package:xterm2/xterm.dart';

const _maxRows = 10000;

/// Paint a fresh terminal of the same dimensions as [t]. Only the cell grid
/// and known display/input modes are used. Replaying the original byte stream
/// could reissue queries, launch hyperlinks or write to the clipboard.
String renderTerminalSnapshot(Terminal t) {
  final out = StringBuffer('\x1b[?25l');
  final altRows = t.isUsingAltBuffer ? min(t.viewHeight, _maxRows) : 0;
  _paint(out, t.mainBuffer, _maxRows - altRows);
  _position(out, t.mainBuffer, !t.isUsingAltBuffer && t.originMode);
  if (t.isUsingAltBuffer) {
    // Save the normal cursor for the application's eventual DECRST 1049.
    out.write('\x1b[?1049h\x1b[H');
    _paint(out, t.altBuffer, altRows);
    _position(out, t.altBuffer, t.originMode);
  }
  final cursor = t.cursor;
  _style(
    out,
    cursor.attrs,
    cursor.foreground,
    cursor.background,
    cursor.underlineColor,
  );
  _modes(out, t);
  return out.toString();
}

void _paint(StringBuffer out, Buffer buffer, int limit) {
  final lines = buffer.lines;
  final first = (lines.length - limit).clamp(0, lines.length);
  // Keep the newest scrollback when pathological per-cell colour changes
  // would make the bridge message too large. Always include the viewport.
  final rows = <String>[];
  var size = 0;
  for (var y = lines.length - 1; y >= first; y--) {
    if (y < buffer.scrollBack && size >= 4 * 1024 * 1024) break;
    final line = lines[y];
    final wraps = y + 1 < lines.length && lines[y + 1].isWrapped;
    final row = StringBuffer();
    var end = min(line.length, buffer.viewWidth);
    // Preserve trailing coloured blanks, and fill to the margin for soft
    // wraps so copying or resizing a long command keeps it on one line.
    if (!wraps) {
      while (end > 0 &&
          line.getCodePoint(end - 1) == 0 &&
          line.getBackground(end - 1) == 0 &&
          line.getAttributes(end - 1) & CellAttr.visualMask == 0) {
        end--;
      }
    }
    var flags = 0, fg = 0, bg = 0, underline = 0;
    for (var x = 0; x < end; x++) {
      final nextFlags = line.getAttributes(x) & CellAttr.visualMask;
      final nextFg = line.getForeground(x);
      final nextBg = line.getBackground(x);
      final nextUnderline = line.getUnderlineColor(x);
      if (flags != nextFlags ||
          fg != nextFg ||
          bg != nextBg ||
          underline != nextUnderline) {
        flags = nextFlags;
        fg = nextFg;
        bg = nextBg;
        underline = nextUnderline;
        _style(row, flags, fg, bg, underline);
      }
      final cp = line.getCodePoint(x);
      row.writeCharCode(_printable(cp) ? cp : 0x20);
      final marks = line.getCombiningCharacters(x);
      if (marks != null) {
        for (final mark in marks.runes) {
          if (_printable(mark)) row.writeCharCode(mark);
        }
      }
      if (line.getWidth(x) == 2) x++;
    }
    if ((flags | fg | bg | underline) != 0) row.write('\x1b[0m');
    if (row.isEmpty && line.isWrapped) row.write(' ');
    if (!wraps && y + 1 < lines.length) row.write('\r\n');
    rows.add(row.toString());
    size += row.length;
  }
  out.writeAll(rows.reversed);
}

// Exclude C0, DEL, C1 (including 8-bit CSI/OSC) and invalid Unicode scalars.
bool _printable(int cp) =>
    cp >= 0x20 &&
    (cp < 0x7f || cp > 0x9f) &&
    (cp < 0xd800 || cp > 0xdfff) &&
    cp <= 0x10ffff;

void _position(StringBuffer out, Buffer buffer, bool origin) {
  final top = buffer.marginTop;
  final bottom = buffer.marginBottom;
  if (top != 0 || bottom != buffer.viewHeight - 1) {
    out.write('\x1b[${top + 1};${bottom + 1}r');
  }
  if (origin) out.write('\x1b[?6h');
  final y = buffer.cursorY - (origin ? top : 0);
  out.write(
    '\x1b[${y.clamp(0, buffer.viewHeight - 1) + 1};${buffer.cursorX + 1}H',
  );
}

void _style(StringBuffer out, int flags, int fg, int bg, int underline) {
  out.write('\x1b[0');
  if (flags & CellAttr.bold != 0) out.write(';1');
  if (flags & CellAttr.faint != 0) out.write(';2');
  if (flags & CellAttr.italic != 0) out.write(';3');
  if (flags & CellAttr.underline != 0) out.write(';4');
  if (flags & CellAttr.doubleUnderline != 0) out.write(';4:2');
  if (flags & CellAttr.undercurl != 0) out.write(';4:3');
  if (flags & CellAttr.dottedUnderline != 0) out.write(';4:4');
  if (flags & CellAttr.dashedUnderline != 0) out.write(';4:5');
  if (flags & CellAttr.blink != 0) out.write(';5');
  if (flags & CellAttr.inverse != 0) out.write(';7');
  if (flags & CellAttr.invisible != 0) out.write(';8');
  if (flags & CellAttr.strikethrough != 0) out.write(';9');
  if (flags & CellAttr.framed != 0) out.write(';51');
  if (flags & CellAttr.encircled != 0) out.write(';52');
  if (flags & CellAttr.overline != 0) out.write(';53');
  _color(out, 38, fg);
  _color(out, 48, bg);
  _color(out, 58, underline);
  out.write('m');
}

void _color(StringBuffer out, int channel, int color) {
  final value = color & CellColor.valueMask;
  switch (color & CellColor.typeMask) {
    case CellColor.named:
      final base = channel == 38 ? 30 : 40;
      out.write(';${base + (value < 8 ? 0 : 60) + (value & 7)}');
    case CellColor.palette:
      out.write(';$channel;5;${value & 255}');
    case CellColor.rgb:
      out.write(
        ';$channel;2;${value >> 16};${value >> 8 & 255};${value & 255}',
      );
  }
}

void _modes(StringBuffer out, Terminal t) {
  if (t.insertMode) out.write('\x1b[4h');
  if (t.lineFeedMode) out.write('\x1b[20h');
  if (t.cursorKeysMode) out.write('\x1b[?1h');
  if (t.reverseDisplayMode) out.write('\x1b[?5h');
  if (!t.autoWrapMode) out.write('\x1b[?7l');
  if (t.reverseWrapMode) out.write('\x1b[?45h');
  if (t.appKeypadMode) out.write('\x1b[?66h');
  if (t.backarrowKeyMode) out.write('\x1b[?67h');
  if (t.bracketedPasteMode) out.write('\x1b[?2004h');
  final mouse = switch (t.mouseMode) {
    MouseMode.none => null,
    MouseMode.clickOnly => 9,
    MouseMode.upDownScroll => 1000,
    MouseMode.upDownScrollDrag => 1002,
    MouseMode.upDownScrollMove => 1003,
  };
  final encoding = switch (t.mouseReportMode) {
    MouseReportMode.normal => null,
    MouseReportMode.utf => 1005,
    MouseReportMode.sgr => 1006,
    MouseReportMode.urxvt => 1015,
    MouseReportMode.sgrPixels => 1016,
  };
  if (mouse != null) out.write('\x1b[?${mouse}h');
  if (encoding != null) out.write('\x1b[?${encoding}h');
  if (t.altBufferMouseScrollMode) out.write('\x1b[?1007h');
  final shape = switch (t.applicationCursorType) {
    TerminalCursorType.block => 2,
    TerminalCursorType.underline => 4,
    TerminalCursorType.verticalBar => 6,
    null => null,
  };
  if (shape != null) {
    out.write('\x1b[${t.cursorBlinkMode ? shape - 1 : shape} q');
  } else if (t.cursorBlinkMode) {
    out.write('\x1b[?12h');
  }
  if (t.cursorVisibleMode) out.write('\x1b[?25h');
}
