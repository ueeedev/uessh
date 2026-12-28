part of 'bridge.dart';

/// Browser drop events only expose File objects. Stage their contents in a
/// private temporary folder, never accept a "local path" from page script.
class _Drop {
  _Drop(this.sessionId, this.directory, this.target);
  final String sessionId;
  final Directory directory;
  final String target;
  final names = <String>{};
  Future<void> discard() async {
    try {
      await directory.delete(recursive: true);
    } on FileSystemException {
      /* Already removed. */
    }
  }
}

extension FilesBridge on ArcBridge {
  bool get acceptsFileDrop =>
      !_disposed &&
      _send != null &&
      !_locked &&
      _prompts.isEmpty &&
      !ref.read(sessionsProvider).homeActive &&
      !ref.read(snippetEditorsProvider).hasActive;

  Future<String> _terminalDirectory(TerminalSession session) async =>
      await session.shellCwd() ?? await (await session.remoteFs()).home();

  // The page supplies only a destination. Recheck that it is a visible pane
  // or a directory in this pane's current listing (including column view).
  Future<String?> _dropDestination(
    TerminalSession session, {
    required bool terminal,
    String? folder,
  }) async {
    if (!acceptsFileDrop || session.status != SessionStatus.connected) {
      return null;
    }
    final tab = ref.read(sessionsProvider).activeTab!;
    if (!tab.paneIds.contains(session.id) ||
        (tab.zoomedId != null && tab.zoomedId != session.id)) {
      return null;
    }
    if (terminal) {
      return _terminalDirectory(session);
    }
    final settings = ref.read(settingsProvider);
    if (folder == null ||
        tab.focusedId != session.id ||
        !settings.showFilePanel ||
        (session.isLocal && Platform.isWindows && folder == '/')) {
      return null;
    }
    final state = ref.read(fileBrowserProvider(session.id));
    var dir = state.path;
    while (dir != null) {
      if (folder == dir ||
          state.listings[dir]?.value?.any((e) => e.isDir && e.path == folder) ==
              true) {
        return folder;
      }
      if (settings.fileViewMode != FileViewMode.columns || dir == '/') break;
      dir = parentPath(dir);
    }
    return null;
  }

  // Called by the desktop DropTarget only, never by filesCall. The OS owns
  // the source paths and macOS bookmarks for the entire transfer.
  Future<void> nativeFileDrop(
    String id,
    List<UploadSource> sources, {
    required bool terminal,
    String? folder,
  }) async {
    if (!acceptsFileDrop || sources.isEmpty) return;
    final session = ref.read(sessionsProvider).session(id);
    if (session == null) return;
    _activity();
    final path = await _dropDestination(
      session,
      terminal: terminal,
      folder: folder,
    );
    if (path == null || !acceptsFileDrop) return;
    await _upload(session, path, sources);
  }

  void _cancelDrops() {
    for (final drop in _drops.values) {
      unawaited(drop.discard());
    }
    _drops.clear();
  }

  Json filesState() {
    final session = ref.read(sessionsProvider).active;
    final state = session == null
        ? null
        : ref.read(fileBrowserProvider(session.id));
    final path = state?.path;
    return {
      'local': session?.isLocal,
      'connected': session?.status == SessionStatus.connected,
      'id': session?.id,
      'selected': state?.selected,
      'sort': state?.sort.name,
      'ascending': state?.ascending,
      'revision': state == null ? null : identityHashCode(state.listings),
      'path': path,
      'follow': state?.follow,
      'busy':
          state != null &&
          (state.refreshing ||
              state.locating ||
              state.current?.isLoading == true),
      'error': state?.error ?? state?.current?.error?.toString(),
      'back': state?.back.isNotEmpty,
      'forward': state?.forward.isNotEmpty,
      'jobs': [
        for (final job in ref.read(uploadsProvider))
          {
            'id': job.id,
            'current': job.current,
            'done': job.doneFiles,
            'count': job.totalFiles,
            'progress': job.progress,
            'error': job.error,
            'state': job.state.name,
          },
      ],
    };
  }

  Future<void> _upload(
    TerminalSession s,
    String path,
    List<UploadSource> sources,
  ) async {
    bool connected() =>
        !_disposed &&
        _send != null &&
        !_locked &&
        s.status == SessionStatus.connected &&
        ref.read(sessionsProvider).session(s.id) == s;
    if (sources.isEmpty || !connected()) return;
    final existing = (await (await s.remoteFs()).list(path))
        .map((e) => e.name)
        .toSet();
    if (!connected()) return;
    final skip = <String>{};
    if (s.isLocal) {
      // A case-insensitive volume can report an existing destination even
      // if the spelling used by Finder/Explorer differs from the listing.
      for (final source in sources) {
        final dest = joinPath(path, source.name);
        final native = Platform.isWindows && dest.startsWith('/')
            ? dest.substring(1)
            : dest;
        if (await FileSystemEntity.type(native, followLinks: false) ==
            FileSystemEntityType.notFound) {
          continue;
        }
        existing.add(source.name);
        if (await FileSystemEntity.type(native) !=
                FileSystemEntityType.notFound &&
            await FileSystemEntity.identical(
              await File(source.path).resolveSymbolicLinks(),
              await File(native).resolveSymbolicLinks(),
            )) {
          skip.add(source.name);
        }
      }
    }
    if (!connected() || sources.every((e) => skip.contains(e.name))) return;
    final duplicates =
        sources.map((e) => e.name).where(existing.contains).toSet()
          ..removeAll(skip);
    if (duplicates.isNotEmpty) {
      final l = currentL10n;
      final replace = await ask('overwrite', {
        'title': l.overwriteTitle,
        'message': l.overwriteBody(path, duplicates.join('、')),
      });
      if (replace == null) return;
      if (replace != true) skip.addAll(duplicates);
    }
    if (connected()) {
      await ref
          .read(uploadsProvider.notifier)
          .upload(session: s, targetDir: path, sources: sources, skip: skip);
    }
  }

  Future<dynamic> filesCall(String method, Json a) async {
    final id = a['id'] as String;
    final s =
        ref.read(sessionsProvider).session(id) ??
        (throw StateError('Session closed'));
    final provider = fileBrowserProvider(id);
    final browser = ref.read(provider.notifier);
    final path = a['path'] as String? ?? ref.read(provider).path;
    switch (method) {
      case 'files.select':
        browser.select(a['value'] as String?);
      case 'files.sort':
        browser.sortBy(FileSort.values.byName(a['value'] as String));
      case 'files.start':
        await browser.start();
      case 'files.locate':
        await browser.locate();
      case 'files.refresh':
        await browser.refresh();
      case 'files.follow':
        browser.setFollow(a['value'] == true);
      case 'files.back':
        await browser.goBack();
      case 'files.forward':
        await browser.goForward();
      case 'files.up':
        await browser.up();
      case 'files.go':
        await browser.go(path!);
      case 'files.cd':
        browser.cdInTerminal(path!);
      case 'files.list':
        final dir = path!;
        if (ref.read(provider).listings[dir]?.hasError != true ||
            a['refresh'] == true) {
          await browser.load(dir, force: a['refresh'] == true);
        }
        final items = ref.read(provider).listings[dir];
        if (items?.hasError == true) throw StateError(items!.error.toString());
        return [
          for (final e in items?.value ?? const <RemoteEntry>[])
            {
              'name': e.name,
              'path': e.path,
              'dir': e.isDir,
              'link': e.isLink,
              'size': e.size,
              'modified': e.modified?.millisecondsSinceEpoch,
              'mode': e.mode,
              'ext': e.extension,
            },
        ];
      case 'files.openHere':
        final n = ref.read(sessionsProvider.notifier);
        if (s.isOnion) {
          n.openOnion(
            targetHost: s.host,
            jumpHosts: s.jumpHosts,
            label: s.chainLabel,
            initialDirectory: path,
          );
        } else {
          n.open(s.isLocal ? localHost() : s.host, initialDirectory: path);
        }
      case 'files.preview':
        final bytes = await browser.preview(
          path!,
          maxBytes: a['image'] == true ? 8 << 20 : 64 << 10,
        );
        return base64Encode(bytes);
      case 'files.mkdir':
        final name = a['name'] as String;
        _validSegment(name);
        await (await s.remoteFs()).mkdir(joinPath(path!, name));
        await browser.load(path, force: true);
      case 'files.download':
        final location = await getSaveLocation(
          suggestedName: path!.split('/').last,
        );
        if (location == null || _locked) return false;
        await (await s.remoteFs()).download(path, File(location.path));
        return true;
      case 'files.upload':
        final picked = await openFiles();
        await _upload(s, path!, [
          for (final file in picked) UploadSource(file.path),
        ]);
      case 'files.dropStart':
        if (!acceptsFileDrop || s.status != SessionStatus.connected) {
          return null;
        }
        final dir = a['terminal'] == true ? await _terminalDirectory(s) : path!;
        if (!acceptsFileDrop || ref.read(sessionsProvider).session(id) != s) {
          return null;
        }
        final key = Host.newId();
        final temp = await Directory.systemTemp.createTemp('uessh-drop-');
        if (!acceptsFileDrop || ref.read(sessionsProvider).session(id) != s) {
          await temp.delete();
          return null;
        }
        _drops[key] = _Drop(id, temp, dir);
        return key;
      case 'files.dropChunk':
        final drop = _drops[a['key']];
        if (drop == null || drop.sessionId != id) {
          throw StateError('Drop expired');
        }
        final parts = (a['name'] as String).split('/');
        for (final part in parts) {
          _validSegment(part);
        }
        drop.names.add(parts.first);
        final path = [
          drop.directory.path,
          ...parts,
        ].join(Platform.pathSeparator);
        if (a['directory'] == true) {
          await Directory(path).create(recursive: true);
        } else {
          final file = File(path);
          await file.parent.create(recursive: true);
          await file.writeAsBytes(
            base64Decode(a['data']),
            mode: a['append'] == true ? FileMode.append : FileMode.write,
          );
        }
      case 'files.dropEnd':
        final drop = _drops.remove(a['key']);
        if (drop == null) return;
        try {
          if (a['cancel'] != true && drop.sessionId == id) {
            await _upload(s, drop.target, [
              for (final name in drop.names)
                UploadSource(
                  '${drop.directory.path}${Platform.pathSeparator}$name',
                ),
            ]);
          }
        } finally {
          await drop.discard();
        }
      default:
        throw UnsupportedError(method);
    }
    changed();
    return null;
  }

  void _validSegment(String name) {
    if (name.isEmpty ||
        name == '.' ||
        name == '..' ||
        name.contains(RegExp(r'[/\\\x00]')) ||
        (Platform.isWindows &&
            (name.contains(':') || name.endsWith('.') || name.endsWith(' ')))) {
      throw const FormatException('Invalid file name');
    }
  }
}
