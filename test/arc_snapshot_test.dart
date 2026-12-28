import 'package:flutter_test/flutter_test.dart';
import 'package:uessh/arc/terminal_snapshot.dart';
import 'package:xterm2/xterm.dart';

Terminal _screen({int columns = 80, int rows = 24}) {
  final terminal = Terminal(maxLines: 12000)..resize(columns, rows);
  addTearDown(terminal.dispose);
  return terminal;
}

Terminal _restore(Terminal source) {
  final output = <String>[];
  source.onOutput = output.add;
  final target = _screen(columns: source.viewWidth, rows: source.viewHeight)
    ..onOutput = output.add
    ..write(renderTerminalSnapshot(source));
  expect(output, isEmpty, reason: 'restoring must never type into a session');
  return target;
}

void main() {
  test('round trips rows below the cursor, CJK, accents and cell colours', () {
    final source = _screen()
      ..write('\x1b[1;3;94;48;5;36m中e\u0301文\x1b[0m')
      ..write('\x1b[10;2H\x1b[4;38;2;4;8;16;58;5;9mfooter')
      ..write('\x1b[0;32m\x1b[2;5H');
    final copy = _restore(source);
    expect(copy.lines[0].getText(), '中e\u0301文');
    expect(copy.lines[9].getText(), ' footer');
    for (final (row, column) in [(0, 0), (0, 2), (9, 1)]) {
      final original = source.lines[row].createCellData(column);
      final painted = copy.lines[row].createCellData(column);
      expect(painted.foreground, original.foreground);
      expect(painted.background, original.background);
      expect(painted.flags, original.flags);
      expect(painted.underlineColor, original.underlineColor);
    }
    expect(copy.buffer.cursorX, 4);
    expect(copy.buffer.cursorY, 1);
    copy.write('x');
    expect(copy.lines[1].getForeground(4), source.cursor.foreground);
    expect(source.lines[1].getText(), isEmpty);
  });

  test('retains the normal screen and cursor beneath a full-screen app', () {
    final source = _screen()
      ..write('shell> \x1b[?1049h\x1b[Heditor')
      ..write('\x1b[24;1Hstatus\x1b[6;9H\x1b[?25l');
    final copy = _restore(source);
    expect(copy.isUsingAltBuffer, isTrue);
    expect(copy.cursorVisibleMode, isFalse);
    expect(copy.lines[0].getText(), 'editor');
    expect(copy.lines[23].getText(), 'status');
    expect(copy.buffer.cursorX, 8);
    expect(copy.buffer.cursorY, 5);
    copy.write('\x1b[?1049lready');
    expect(copy.isUsingAltBuffer, isFalse);
    expect(copy.lines[0].getText(), 'shell> ready');
    expect(copy.lines[23].getText(), isEmpty);
    expect(source.isUsingAltBuffer, isTrue);
    expect(source.buffer.cursorY, 5);
  });

  test('restores margins, cursor shape, keyboard, paste and mouse modes', () {
    final source = _screen()
      ..write('\x1b[3;20r\x1b[?6h\x1b[2;4H\x1b[5 q')
      ..write('\x1b[?1h\x1b[?66h\x1b[?7l\x1b[?2004h')
      ..write('\x1b[?1002h\x1b[?1006h\x1b[4h');
    final copy = _restore(source);
    expect(copy.buffer.marginTop, 2);
    expect(copy.buffer.marginBottom, 19);
    expect(copy.buffer.cursorY, 3);
    expect(copy.buffer.cursorX, 3);
    expect(copy.originMode, isTrue);
    expect(copy.applicationCursorType, TerminalCursorType.verticalBar);
    expect(copy.cursorBlinkMode, isTrue);
    expect(copy.cursorVisibleMode, isTrue);
    expect(copy.cursorKeysMode, isTrue);
    expect(copy.appKeypadMode, isTrue);
    expect(copy.autoWrapMode, isFalse);
    expect(copy.bracketedPasteMode, isTrue);
    expect(copy.mouseMode, MouseMode.upDownScrollDrag);
    expect(copy.mouseReportMode, MouseReportMode.sgr);
    expect(copy.insertMode, isTrue);
  });

  test('retains soft wraps and hard line breaks', () {
    final source = _screen(columns: 8, rows: 4)..write('123456789\r\nnext');
    final copy = _restore(source);
    expect(copy.lines[0].getText(), '12345678');
    expect(copy.lines[1].getText(), '9');
    expect(copy.lines[1].isWrapped, isTrue);
    expect(copy.lines[2].getText(), 'next');
    expect(copy.lines[2].isWrapped, isFalse);
  });

  test(
    'never replays device queries or control characters embedded in cells',
    () {
      final source = _screen()
        ..write('\x1b]0;do-not-replay\x07\x1b[6n\x1b[c')
        ..write('\x1b]8;;https://example.invalid\x1b\\visible\x1b]8;;\x1b\\');
      // Raw buffer writes bypass the parser. Treat even combining marks as
      // untrusted, since blindly joining them could construct an escape.
      final row = source.lines[1];
      const raw = '\x1b[6n\x07\x05\x7f\x9b5n\x9d';
      for (var i = 0; i < raw.length; i++) {
        row.setCell(i, raw.codeUnitAt(i), 1, CursorStyle());
      }
      row.addCombiningCharacter(1, 0x1b);
      final text = renderTerminalSnapshot(source);
      expect(text, isNot(contains('do-not-replay')));
      expect(text, isNot(contains('example.invalid')));
      // Only explicitly generated CSI operations and CR/LF are allowed.
      final printable = text.replaceAll(
        RegExp(r'\x1b\[\??[0-9;:]*[mHhlr]|\x1b\[[0-9] q|\r\n'),
        '',
      );
      expect(printable, isNot(matches(RegExp(r'[\x00-\x1f\x7f-\x9f]'))));
      final copy = _restore(source);
      expect(copy.lines[0].getText(), 'visible');
      expect(copy.lines[1].getText(), contains('[6n'));
    },
  );

  test('uses a shared 10000 row limit for scrollback and alternate screen', () {
    final source = _screen(columns: 12, rows: 4);
    for (var i = 0; i < 10010; i++) {
      source.write('row-$i\r\n');
    }
    source.write('last\x1b[?1049h\x1b[Htop');
    final copy = _restore(source);
    expect(copy.mainBuffer.height + copy.altBuffer.height, 10000);
    expect(copy.mainBuffer.lines[0].getText(), 'row-15');
    expect(copy.lines[0].getText(), 'top');
    copy.write('\x1b[?1049l');
    expect(copy.lines[copy.buffer.absoluteCursorY].getText(), 'last');
  });
}
