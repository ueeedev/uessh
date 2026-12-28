part of 'bridge.dart';

Json _layout(LayoutNode node) => switch (node) {
  PaneNode(:final sessionId) => {'id': sessionId},
  SplitNode(:final axis, :final children, :final weights) => {
    'axis': axis.name,
    'weights': weights,
    'children': children.map(_layout).toList(),
  },
};

extension SessionsBridge on ArcBridge {
  Json sessionsState() {
    final state = ref.read(sessionsProvider);
    return {
      'home': state.homeActive,
      'active': state.activeId,
      'tab': state.activeTabId,
      'tabs': [
        for (final tab in state.tabs)
          {
            'id': tab.id,
            'name': tab.name,
            'number': tab.number,
            'focused': tab.focusedId,
            'zoomed': tab.zoomedId,
            'broadcast': tab.broadcast,
            'panes': tab.paneIds,
            'layout': _layout(tab.layout),
          },
      ],
      'items': {
        for (final s in state.sessions)
          s.id: {
            'id': s.id,
            'hostId': s.host.id,
            'label': s.displayLabel,
            'target': s.host.target,
            'title': s.title,
            'local': s.isLocal,
            'onion': s.isOnion,
            'route': s.hopChain.map((h) => h.displayName).join(' → '),
            'status': s.status.name,
            'error': s.error,
            'connectedAt': s.connectedAt?.millisecondsSinceEpoch,
            'retryAt': s.reconnectPending
                ? s.reconnectAt?.millisecondsSinceEpoch
                : null,
            'attempt': s.reconnectAttempt,
            'total': s.reconnectTotal,
          },
      },
    };
  }

  Future<dynamic> sessionsCall(String method, Json a) async {
    final n = ref.read(sessionsProvider.notifier);
    final st = ref.read(sessionsProvider);
    final id = a['id'] as String?;
    TerminalSession getSession() =>
        st.session(id) ?? (throw StateError('Session closed'));
    DropSide side() => DropSide.values.byName(a['side'] as String);
    void hideEditor() => ref.read(snippetEditorsProvider.notifier).deactivate();
    switch (method) {
      case 'sessions.home':
        hideEditor();
        n.showHome();
      case 'sessions.local':
        return n.openLocal().id;
      case 'sessions.tab':
        hideEditor();
        n.activateTab(id!);
      case 'sessions.focus':
        hideEditor();
        n.activate(id!);
      case 'sessions.neighbour':
        n.focusNeighbour(PaneDirection.values.byName(a['direction']));
      case 'sessions.close':
        n.close(id!);
      case 'sessions.closeTab':
        n.closeTab(id!);
      case 'sessions.move':
        n.moveTab(id!, a['index'] as int);
      case 'sessions.zoom':
        n.toggleZoom(id!);
      case 'sessions.equal':
        n.equalizeTab(id!);
      case 'sessions.broadcast':
        n.toggleBroadcast(id!);
      case 'sessions.detach':
        n.detachToTab(id!, index: a['index'] as int?);
      case 'sessions.rename':
        n.rename(id!, a['name'] as String);
      case 'sessions.merge':
        return n.mergeTabInto(id!, a['target'], side());
      case 'sessions.movePane':
        return n.movePaneTo(id!, a['target'], side());
      case 'sessions.resizeSplit':
        final weights = (a['weights'] as List)
            .cast<num>()
            .map((v) => v.toDouble())
            .toList();
        if (weights.every((v) => v.isFinite && v > 0)) {
          n.resize(id!, (a['path'] as List).cast<int>(), weights);
        }
      case 'sessions.open':
        final hostId = a['hostId'] as String;
        final host = hostId == localHostId
            ? localHost()
            : ref
                  .read(hostsProvider)
                  .requireValue
                  .hosts
                  .firstWhere((h) => h.id == hostId);
        return n
            .open(
              host,
              splitFrom: id,
              side: id == null ? DropSide.right : side(),
            )
            .id;
      case 'sessions.reconnect':
        final s = getSession();
        if (s.status != SessionStatus.connecting &&
            s.status != SessionStatus.connected) {
          unawaited(s.connect(auto: s.reconnectPending));
        }
      case 'sessions.cancel':
        final s = getSession();
        if (s.status == SessionStatus.connecting && s.reconnectAttempt > 0) {
          s.close();
        } else {
          s.cancelReconnect();
        }
      case 'sessions.input':
        final text = a['text'] as String;
        if (text.isNotEmpty) getSession().terminal.onOutput?.call(text);
      case 'sessions.reply':
        getSession().sendInput(a['text'] as String);
      case 'sessions.size':
        getSession().terminal.resize(
          (a['cols'] as int).clamp(2, 1000),
          (a['rows'] as int).clamp(1, 500),
        );
      case 'sessions.clear':
        getSession().terminal.clear();
      case 'sessions.restore':
        // A fresh rendering of cells, never a replay of server commands.
        // Drop any queued data already represented by this snapshot.
        final t = getSession().terminal;
        _out.remove(id);
        return {
          'text': renderTerminalSnapshot(t),
          'cols': t.viewWidth,
          'rows': t.viewHeight,
          'sequence': _outputSequence,
        };
      case 'sessions.stats':
        return _collectStats(getSession());
      case 'sessions.copy':
        await Clipboard.setData(ClipboardData(text: a['text'] as String));
      case 'sessions.paste':
        final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
        if (!_locked && text != null) getSession().terminal.paste(text);
      case 'sessions.panel':
        final p = TerminalPanel.values.byName(a['panel']);
        ref.read(settingsProvider.notifier).update((s) => s.togglePanel(p));
      default:
        throw UnsupportedError(method);
    }
    return null;
  }

  Future<Json?> _collectStats(TerminalSession session) async {
    final since = session.connectedAt;
    if (since == null) return null;
    final text = await session.runCommand(session.statsCommand);
    if (text == null ||
        !text.contains('@@end') ||
        session.connectedAt != since ||
        _locked) {
      return null;
    }
    final s = ServerStats.parse(text);
    final prev = _stats[session.id];
    final prior = prev?.since == since ? prev?.times : null;
    _stats[session.id] = (since: since, times: s.cpuTimes);
    final cpu =
        s.cpuPercent ??
        (prior != null ? (s.cpuTimes?.usageSince(prior) ?? 0) * 100 : null);
    return {
      'name': s.hostname,
      'os': s.os,
      'kernel': s.kernel,
      'platform': s.platform?.name,
      'load': s.load,
      'uptime': s.uptime == null ? null : formatDuration(s.uptime!),
      'cores': s.cpuCount,
      'cpu': cpu?.isFinite == true ? cpu : null,
      'memory': s.memTotal,
      'used': s.memUsed,
      'disks': [
        for (final d in s.disks)
          {
            'device': d.device,
            'mount': d.mountPoint,
            'total': d.total,
            'used': d.used,
            'free': d.available,
          },
      ],
      'processes': [
        for (final p in s.processes)
          {
            'pid': p.pid,
            'name': p.name,
            'user': p.user,
            'cpu': p.cpuPercent,
            'memory': p.memoryBytes,
          },
      ],
    };
  }
}
