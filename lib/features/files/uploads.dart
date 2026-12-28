import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_log.dart';
import '../terminal/terminal_session.dart';
import 'file_browser.dart';
import 'remote_fs.dart';

/// A local file or folder to upload. [bookmark]: macOS sandbox access for
/// files dropped from outside the app.
class UploadSource {
  const UploadSource(this.path, {this.bookmark});

  final String path;
  final Uint8List? bookmark;

  String get name => path.split(Platform.pathSeparator).last;
}

enum UploadState { running, done, failed }

/// One upload (a drop or a pick, possibly many files).
class UploadJob {
  const UploadJob({
    required this.id,
    required this.sessionId,
    required this.targetDir,
    required this.totalBytes,
    required this.totalFiles,
    this.sentBytes = 0,
    this.doneFiles = 0,
    this.current = '',
    this.state = UploadState.running,
    this.error,
  });

  final int id;
  final String sessionId;
  final String targetDir;
  final int totalBytes;
  final int totalFiles;
  final int sentBytes;
  final int doneFiles;

  /// Name of the file being sent.
  final String current;
  final UploadState state;
  final String? error;

  double get progress => totalBytes == 0
      ? (state == UploadState.done ? 1 : 0)
      : sentBytes / totalBytes;

  UploadJob copyWith({
    int? sentBytes,
    int? doneFiles,
    String? current,
    UploadState? state,
    String? error,
  }) => UploadJob(
    id: id,
    sessionId: sessionId,
    targetDir: targetDir,
    totalBytes: totalBytes,
    totalFiles: totalFiles,
    sentBytes: sentBytes ?? this.sentBytes,
    doneFiles: doneFiles ?? this.doneFiles,
    current: current ?? this.current,
    state: state ?? this.state,
    error: error ?? this.error,
  );
}

/// Running and recent uploads. Finished ones disappear after a moment.
class UploadsNotifier extends Notifier<List<UploadJob>> {
  int _nextId = 1;

  @override
  List<UploadJob> build() => const [];

  /// Uploads [sources] into [targetDir] on [session]'s server, folders
  /// with their contents. Names in [skip] are left out.
  Future<UploadJob> upload({
    required TerminalSession session,
    required String targetDir,
    required List<UploadSource> sources,
    Set<String> skip = const {},
  }) async {
    final access = <Uint8List>[];
    for (final s in sources) {
      final b = s.bookmark;
      if (b != null && b.isNotEmpty) {
        try {
          if (await DesktopDrop.instance.startAccessingSecurityScopedResource(
            bookmark: b,
          )) {
            access.add(b);
          }
        } catch (_) {}
      }
    }

    // What to send: folders to create, files with their remote paths.
    final dirs = <String>[];
    final files = <(File, String, int)>[];
    for (final s in sources) {
      if (skip.contains(s.name)) continue;
      final remote = joinPath(targetDir, s.name);
      final type = FileSystemEntity.typeSync(s.path);
      if (type == FileSystemEntityType.directory) {
        dirs.add(remote);
        final root = Directory(s.path);
        for (final e in root.listSync(recursive: true, followLinks: false)) {
          final rel = e.path
              .substring(root.path.length)
              .split(Platform.pathSeparator)
              .where((p) => p.isNotEmpty)
              .join('/');
          final target = '$remote/$rel';
          if (e is Directory) {
            dirs.add(target);
          } else if (e is File) {
            files.add((e, target, e.lengthSync()));
          }
        }
      } else if (type == FileSystemEntityType.file) {
        final f = File(s.path);
        files.add((f, remote, f.lengthSync()));
      }
    }

    var job = UploadJob(
      id: _nextId++,
      sessionId: session.id,
      targetDir: targetDir,
      totalBytes: files.fold(0, (a, f) => a + f.$3),
      totalFiles: files.length,
    );
    state = [...state, job];
    void update(UploadJob j) {
      job = j;
      if (!ref.mounted) return;
      state = [for (final x in state) x.id == j.id ? j : x];
    }

    try {
      final fs = await session.remoteFs();
      for (final d in dirs) {
        await fs.mkdir(d);
      }
      var sentBefore = 0;
      for (final (file, remote, size) in files) {
        update(job.copyWith(current: remote.split('/').last));
        await fs.upload(
          file,
          remote,
          onProgress: (sent) =>
              update(job.copyWith(sentBytes: sentBefore + sent)),
        );
        sentBefore += size;
        update(
          job.copyWith(sentBytes: sentBefore, doneFiles: job.doneFiles + 1),
        );
      }
      update(job.copyWith(state: UploadState.done));
      log.info('files', 'Uploaded ${files.length} file(s) to $targetDir');
    } catch (e) {
      log.warn('files', 'Upload to $targetDir failed: $e');
      update(job.copyWith(state: UploadState.failed, error: '$e'));
    } finally {
      for (final b in access) {
        unawaited(
          DesktopDrop.instance
              .stopAccessingSecurityScopedResource(bookmark: b)
              .catchError((Object _) => false),
        );
      }
    }

    // Show the new files where the browser is looking.
    if (ref.mounted && ref.read(fileBrowserProvider(session.id).exists)) {
      unawaited(
        ref
            .read(fileBrowserProvider(session.id).notifier)
            .load(targetDir, force: true, quiet: true),
      );
    }
    final finished = job;
    Timer(
      Duration(seconds: finished.state == UploadState.failed ? 10 : 4),
      () => dismiss(finished.id),
    );
    return finished;
  }

  void dismiss(int id) {
    if (!ref.mounted) return;
    state = [
      for (final j in state)
        if (j.id != id || j.state == UploadState.running) j,
    ];
  }
}

final uploadsProvider = NotifierProvider<UploadsNotifier, List<UploadJob>>(
  UploadsNotifier.new,
);
