part of 'bridge.dart';

/// Only a release returned by our own update API can be installed. Never take
/// a download URL, package path or checksum from the web view.
class _ArcUpdates {
  bool autoChecked = false;
  Future<(String, ReleaseInfo)>? checking;
  String? current;
  ReleaseInfo? release;
  UpdateCancelToken? cancelToken;
  UpdateProgress? progress;
  String? error;

  Json? snapshot(ProviderContainer ref) {
    if (release == null) return null;
    return {
      'current': current,
      'latest': release!.version,
      'target': ref.read(appUpdaterProvider).target.availability.name,
      'error': error,
      if (progress case final p?) ...{
        'phase': p.phase.name,
        'fraction': p.fraction,
        'size': formatDownloadBytes(p.receivedBytes, p.totalBytes),
      },
    };
  }
}

extension SettingsBridge on ArcBridge {
  Json settingsState() {
    final vault = ref.read(vaultControllerProvider);
    final settings = ref.read(settingsProvider);
    return {
      'locked': vault.locked,
      'hasPassword': vault.hasPassword,
      if (!vault.locked) ...{
        ...settings.toJson(),
        'highlightDefaults': {
          for (final token in HighlightToken.values)
            token.name: defaultHighlightColors[token],
        },
        'update': _updates.snapshot(ref),
        'hasAiProxyPassword':
            ref.read(vaultProvider).read(aiProxyPasswordKey)?.isNotEmpty ??
            false,
        'hasSshProxyPassword':
            ref.read(vaultProvider).read(sshProxyPasswordKey)?.isNotEmpty ??
            false,
      },
    };
  }

  void _changeSetting(String key, dynamic value) {
    int choice(List<int> options) {
      if (value is int && options.contains(value)) return value;
      throw ArgumentError('Invalid selection');
    }

    ref
        .read(settingsProvider.notifier)
        .update(
          (s) => switch (key) {
            'runInBackground' => s.copyWith(runInBackground: value as bool),
            'autoCheckUpdates' => s.copyWith(autoCheckUpdates: value as bool),
            'uiFramework' => s.copyWith(
              uiFramework: UiFramework.values.byName(value),
            ),
            'themeMode' => s.copyWith(
              themeMode: ThemeMode.values.byName(value),
            ),
            'language' => s.copyWith(
              language: AppLanguage.values.byName(value),
            ),
            'followSystemAccent' => s.copyWith(
              followSystemAccent: value as bool,
            ),
            'showHostOverview' => s.copyWith(showHostOverview: value as bool),
            'checkIntervalSeconds' => s.copyWith(
              checkIntervalSeconds: choice(AppSettings.checkIntervalChoices),
            ),
            'checkMethod' => s.copyWith(
              checkMethod: ReachabilityMethod.values.byName(value),
            ),
            'autoReconnect' => s.copyWith(autoReconnect: value as bool),
            'reconnectAttempts' => s.copyWith(
              reconnectAttempts: choice(AppSettings.reconnectAttemptChoices),
            ),
            'reconnectDelaySeconds' => s.copyWith(
              reconnectDelaySeconds: choice(AppSettings.reconnectDelayChoices),
            ),
            'autoLockMinutes' => s.copyWith(
              autoLockMinutes: choice(AppSettings.autoLockChoices),
            ),
            'syntaxHighlight' => s.copyWith(syntaxHighlight: value as bool),
            'showFilePanel' => s.copyWith(showFilePanel: value as bool),
            'showHiddenFiles' => s.copyWith(showHiddenFiles: value as bool),
            'fileViewMode' => s.copyWith(
              fileViewMode: FileViewMode.values.byName(value),
            ),
            'filePanelHeight' ||
            'infoPanelWidth' ||
            'openPanels' ||
            'panelSplit' => AppSettings.fromJson({...s.toJson(), key: value}),
            _ => throw ArgumentError('Invalid settings key'),
          },
        );
  }

  Future<dynamic> settingsCall(String method, Json args) async {
    final state = ref.read(vaultControllerProvider);
    final vault = ref.read(vaultControllerProvider.notifier);
    final l = currentL10n;
    if (state.locked) {
      if (_vaultActionPending) throw VaultLockedException();
      _vaultActionPending = true;
      try {
        if (method == 'settings.unlock') {
          await vault.unlock(args['password'] as String);
        } else if (method == 'settings.reset' &&
            state.canReset &&
            args['confirm'] == 'RESET') {
          await vault.reset();
        } else {
          throw VaultLockedException();
        }
      } finally {
        _vaultActionPending = false;
      }
      changed();
      return null;
    }
    switch (method) {
      case 'settings.set':
        _changeSetting(args['key'] as String, args['value']);
      case 'settings.highlight':
        final token = args['token'] as String?;
        final color = args['color'] as int?;
        final colors = {...ref.read(settingsProvider).highlightColors};
        if (token == null) {
          colors.clear();
        } else {
          final kind = HighlightToken.values.byName(token);
          if (color == null) {
            colors.remove(kind);
          } else {
            colors[kind] = 0xff000000 | (color & 0xffffff);
          }
        }
        ref
            .read(settingsProvider.notifier)
            .update((s) => s.copyWith(highlightColors: colors));
      case 'settings.lock':
        vault.lock();
      case 'settings.password':
        final action = args['action'] as String;
        final next = args['next'] as String? ?? '';
        if (action != 'remove' && next.length < 8) {
          throw ArgumentError(l.minChars(8));
        }
        if (action == 'set' && !state.hasPassword) {
          await vault.setPassword(next);
        } else if (action == 'change' && state.hasPassword) {
          await vault.changePassword(args['current'] as String, next);
        } else if (action == 'remove' && state.hasPassword) {
          await vault.removePassword(args['current'] as String);
        } else {
          throw StateError(l.wrongMasterPassword);
        }
      case 'settings.systemProxy':
        final config = ref.read(systemProxyInspectorProvider)();
        return {
          'ai': config.summary,
          'ssh': config.socksProxy == null
              ? config.summary
              : 'socks5://${config.socksProxy}',
        };
      case 'settings.proxy':
      case 'settings.testProxy':
        await _saveOrTestProxy(args, test: method == 'settings.testProxy');
      case 'settings.logs':
        final entries = log.entries;
        final revision = entries.isEmpty
            ? 'empty'
            : '${entries.length}.${entries.last.time.microsecondsSinceEpoch}';
        if (args['revision'] == revision) return null;
        return {
          'revision': revision,
          'path': log.filePath,
          'lines': [
            for (final item in entries)
              {'level': item.level.name, 'text': item.format()},
          ],
        };
      case 'settings.copyLogs':
        await Clipboard.setData(ClipboardData(text: log.export()));
        return null;
      case 'settings.clearLogs':
        log.clear();
        return null;
      case 'settings.version':
        return ref.read(appVersionProvider.future);
      case 'settings.check':
        return _checkUpdate(manual: args['manual'] == true);
      case 'settings.cancelUpdate':
        if (_updates.progress?.phase != UpdatePhase.installing) {
          _updates.cancelToken?.cancel();
        }
        return null;
      case 'settings.update':
        final release = _updates.release;
        if (release == null ||
            _updates.cancelToken != null ||
            args['version'] != release.version) {
          return null;
        }
        switch (args['action']) {
          case 'install':
            return _installUpdate(release);
          case 'open':
            await openInBrowser(release.url);
          case 'ignore':
            ref
                .read(settingsProvider.notifier)
                .update(
                  (s) => s.copyWith(ignoredUpdateVersion: release.version),
                );
            _updates.release = null;
          case 'later':
            _updates.release = null;
          default:
            throw ArgumentError('Invalid update action');
        }
      default:
        throw ArgumentError('Unknown settings method');
    }
    changed();
    return null;
  }

  Future<void> _saveOrTestProxy(Json args, {required bool test}) async {
    final settings = ref.read(settingsProvider);
    final ai = switch (args['target']) {
      'ai' => true,
      'ssh' => false,
      _ => throw ArgumentError('Unknown proxy'),
    };
    final existing = ai ? settings.aiProxy : settings.sshProxy;
    final mode = ProxyMode.values.byName(args['mode'] as String);
    var next = existing.copyWith(mode: mode);
    if (mode == ProxyMode.custom) {
      final host = (args['host'] as String).trim();
      final port = int.tryParse('${args['port']}') ?? 0;
      if (host.isEmpty) throw ArgumentError(currentL10n.proxyHostRequired);
      if (port < 1 || port > 65535) {
        throw ArgumentError(currentL10n.proxyPortInvalid);
      }
      next = ProxySettings(
        mode: mode,
        host: host,
        port: port,
        scheme: ProxyScheme.values.byName(args['scheme'] as String),
        username: (args['username'] as String).trim(),
      );
      final key = ai ? aiProxyPasswordKey : sshProxyPasswordKey;
      final vault = ref.read(vaultProvider);
      final typed = args['password'] as String? ?? '';
      // Never forward a saved password when the endpoint or user changes.
      final keep =
          existing.copyWith(mode: mode) == next &&
          args['clearPassword'] != true;
      final password = typed.isNotEmpty
          ? typed
          : (keep ? vault.read(key) : null);
      if (test) {
        await testProxyReachability(proxy: next, password: password);
        return;
      }
      await vault.write(key, password);
    } else if (test) {
      throw ArgumentError('Custom proxy required');
    }
    ref
        .read(settingsProvider.notifier)
        .update(
          (s) => ai ? s.copyWith(aiProxy: next) : s.copyWith(sshProxy: next),
        );
  }

  Future<bool?> _checkUpdate({required bool manual}) async {
    if (_updates.cancelToken != null) return null;
    if (!manual &&
        (_updates.autoChecked ||
            !ref.read(settingsProvider).autoCheckUpdates)) {
      return null;
    }
    _updates.autoChecked = true;
    // Share the network request, but a manual check must still report an
    // ignored release or an error if it joins the automatic startup check.
    final request = _updates.checking ??= _fetchRelease();
    try {
      final (current, latest) = await request;
      if (_disposed) return null;
      if (compareVersions(latest.version, current) <= 0) return false;
      if (!manual &&
          ref.read(settingsProvider).ignoredUpdateVersion == latest.version) {
        return null;
      }
      _updates.current = current;
      _updates.release = latest;
      _updates.error = null;
      changed();
      return true;
    } catch (e) {
      log.warn('update', 'Update check failed: $e');
      if (manual) throw StateError(currentL10n.updateCheckFailed);
      return null;
    } finally {
      if (identical(_updates.checking, request)) _updates.checking = null;
    }
  }

  Future<(String, ReleaseInfo)> _fetchRelease() async {
    final api = ref.read(updateApiProvider);
    final current = await ref.read(appVersionProvider.future);
    return (current, await api.latest());
  }

  Future<void> _installUpdate(ReleaseInfo release) async {
    final token = UpdateCancelToken();
    _updates.cancelToken = token;
    _updates.error = null;
    _updates.progress = const UpdateProgress(phase: UpdatePhase.resolving);
    changed();
    try {
      await ref
          .read(appUpdaterProvider)
          .downloadAndInstall(
            release,
            cancelToken: token,
            onProgress: (progress) {
              _updates.progress = progress;
              changed();
            },
          );
      _updates.release = null;
    } on UpdateCancelledException {
      // Return to the update details so the user can retry.
    } catch (e) {
      log.warn('update', 'In-place update failed: $e');
      _updates.error = e.toString();
    } finally {
      _updates.cancelToken = null;
      _updates.progress = null;
      changed();
    }
  }
}
