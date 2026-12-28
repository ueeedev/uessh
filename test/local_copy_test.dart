import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:uessh/features/files/local_fs.dart';

void main() {
  final fs = LocalFs();
  late Directory dir;
  late File source;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('uessh-local-copy-');
    source = await File('${dir.path}/note.txt').writeAsString('hello');
  });
  tearDown(() => dir.delete(recursive: true));

  test('saving a local download over its source keeps its contents', () async {
    final progress = <int>[];
    await fs.download(
      fs.fromNative(source.path),
      File(source.path),
      onProgress: progress.add,
    );
    expect(await source.readAsString(), 'hello');
    expect(progress.last, 5);
  });

  test(
    'local copies preserve the source through a symlink in either direction',
    () async {
      final alias = await Link('${dir.path}/alias').create(source.path);
      await fs.download(fs.fromNative(source.path), File(alias.path));
      expect(await source.readAsString(), 'hello');
      await fs.upload(File(alias.path), fs.fromNative(source.path));
      expect(await source.readAsString(), 'hello');
      expect(await alias.exists(), isTrue);
    },
    skip: Platform.isWindows, // Dart's Windows links target directories.
  );

  test('a different existing destination is still replaced', () async {
    final target = await File('${dir.path}/copy.txt').writeAsString('previous');
    await fs.download(fs.fromNative(source.path), target);
    expect(await target.readAsString(), 'hello');
    expect(await source.readAsString(), 'hello');
  });
}
