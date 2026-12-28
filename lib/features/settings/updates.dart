import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_log.dart';
import '../../core/open_url.dart';
import '../../l10n/l10n.dart';
import '../../widgets/toasts.dart';
import 'app_updater.dart';
import 'settings_page.dart' show appVersionProvider;
import 'settings_providers.dart';

export 'app_updater.dart'
    show
        AppUpdateException,
        AppUpdater,
        DefaultAppUpdater,
        SelfUpdateAvailability,
        SelfUpdateTarget,
        UpdateCancelToken,
        UpdateCancelledException,
        UpdatePhase,
        UpdateProgress,
        appUpdaterProvider;

/// Where releases are published.
const releasesUrl = 'https://github.com/ueeedev/uessh/releases/latest';

/// A downloadable release package for the current platform.
class UpdateAsset {
  const UpdateAsset({
    required this.name,
    required this.downloadUrl,
    this.size,
    this.sha256,
  });

  final String name;
  final String downloadUrl;
  final int? size;

  /// Lowercase hex SHA-256 checksum when published by the release.
  final String? sha256;
}

/// The newest published release.
class ReleaseInfo {
  const ReleaseInfo({required this.version, required this.url, this.asset});

  /// Without the leading "v", e.g. "0.1.6".
  final String version;

  /// The release's page on GitHub.
  final String url;

  /// Direct platform package for in-app replacement, if already resolved.
  final UpdateAsset? asset;
}

/// Asks where the newest version is. Replaceable in tests.
abstract class UpdateApi {
  /// The latest release; throws when it can't be read.
  Future<ReleaseInfo> latest();
}

/// GitHub's latest release (drafts and pre-releases don't count).
///
/// First from the redirect of the releases/latest page, which has no
/// rate limit; the REST API (60 requests an hour per IP without login) is
/// the fallback.
class GitHubUpdateApi implements UpdateApi {
  static final _page = Uri.parse(releasesUrl);
  static final _api = Uri.parse(
    'https://api.github.com/repos/ueeedev/uessh/releases/latest',
  );

  /// "/ueeedev/uessh/releases/tag/v0.1.5" -> "v0.1.5".
  static String? tagFromUrl(String url) {
    final m = RegExp(r'/ueeedev/uessh/releases/tag/([^/?#]+)').firstMatch(url);
    return m == null ? null : Uri.decodeComponent(m.group(1)!);
  }

  static ReleaseInfo _info(String tag, String? url, {UpdateAsset? asset}) =>
      ReleaseInfo(
        version: tag.startsWith('v') ? tag.substring(1) : tag,
        // Only GitHub pages are opened from here.
        url: url != null && url.startsWith('https://github.com/')
            ? url
            : releasesUrl,
        asset: asset,
      );

  @override
  Future<ReleaseInfo> latest() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..userAgent = 'uessh';
    try {
      try {
        return await _fromRedirect(client);
      } catch (e) {
        log.info('update', 'Release page check failed ($e); trying the API');
      }
      return await _fromApi(client);
    } finally {
      client.close(force: true);
    }
  }

  Future<ReleaseInfo> _fromRedirect(HttpClient client) async {
    final req = await client.headUrl(_page);
    req.followRedirects = false;
    final res = await req.close().timeout(const Duration(seconds: 15));
    await res.drain<void>();
    final location = res.headers.value(HttpHeaders.locationHeader);
    final tag = location == null ? null : tagFromUrl(location);
    if (!res.isRedirect || tag == null) {
      throw HttpException('no redirect to a release (${res.statusCode})');
    }
    return _info(tag, location);
  }

  Future<ReleaseInfo> _fromApi(HttpClient client) async {
    final req = await client.getUrl(_api);
    req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
    final res = await req.close().timeout(const Duration(seconds: 15));
    final body = await res
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw HttpException('GitHub answered ${res.statusCode}');
    }
    final data = jsonDecode(body);
    final tag = data is Map ? data['tag_name'] : null;
    if (tag is! String || tag.isEmpty) {
      throw const FormatException('no tag_name');
    }
    final version = tag.startsWith('v') ? tag.substring(1) : tag;
    final parsed = data is Map<String, Object?>
        ? parseReleaseAssetsJson(
            data,
            version: version,
            operatingSystem: Platform.operatingSystem,
          )
        : (asset: null, checksumsUrl: null);
    final url = data['html_url'];
    return _info(tag, url is String ? url : null, asset: parsed.asset);
  }
}

final updateApiProvider = Provider<UpdateApi>((ref) => GitHubUpdateApi());

/// Compares "0.1.10" and "v0.2" by number (missing parts are 0; anything
/// after "-" or "+" is ignored). Negative when [a] is older.
int compareVersions(String a, String b) {
  List<int> parts(String v) => v
      .replaceFirst(RegExp('^v'), '')
      .split(RegExp('[-+]'))
      .first
      .split('.')
      .map((p) => int.tryParse(p) ?? 0)
      .toList();
  final x = parts(a), y = parts(b);
  for (var i = 0; i < x.length || i < y.length; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d.sign;
  }
  return 0;
}

/// What a check found.
enum UpdateResult { available, upToDate, ignored, failed }

/// Looks for a newer version and, if there is one, asks the user what to
/// do. [manual]: from the "check for updates" link (also shows a version
/// the user ignored, and says when there's nothing new or it failed);
/// otherwise the check at startup, which stays quiet unless there's a new
/// version that wasn't ignored.
Future<UpdateResult> checkForUpdates(
  BuildContext context,
  WidgetRef ref, {
  required bool manual,
}) async {
  final l = context.l10n;

  final ReleaseInfo latest;
  final String current;
  try {
    current = await ref.read(appVersionProvider.future);
    latest = await ref.read(updateApiProvider).latest();
  } catch (e) {
    log.warn('update', 'Update check failed: $e');
    if (manual) showToast(l.updateCheckFailed, kind: ToastKind.error);
    return UpdateResult.failed;
  }
  if (compareVersions(latest.version, current) <= 0) {
    log.info('update', 'Up to date ($current)');
    if (manual) showToast(l.updateUpToDate(current), kind: ToastKind.success);
    return UpdateResult.upToDate;
  }
  final ignored = ref.read(settingsProvider).ignoredUpdateVersion;
  if (!manual && ignored == latest.version) {
    log.info('update', 'v${latest.version} is out; ignored by the user');
    return UpdateResult.ignored;
  }
  log.info('update', 'v${latest.version} is out (running $current)');
  if (!context.mounted) return UpdateResult.available;
  final choice = await showDialog<_UpdateChoice>(
    context: context,
    barrierDismissible: false,
    builder: (_) => UpdateDialog(current: current, latest: latest),
  );
  switch (choice) {
    case _UpdateChoice.go:
      await openInBrowser(latest.url);
    case _UpdateChoice.ignore:
      ref
          .read(settingsProvider.notifier)
          .update((s) => s.copyWith(ignoredUpdateVersion: latest.version));
    case _UpdateChoice.installed || _UpdateChoice.later || null:
      break;
  }
  return UpdateResult.available;
}

enum _UpdateChoice { later, go, ignore, installed }

class UpdateDialog extends ConsumerStatefulWidget {
  const UpdateDialog({super.key, required this.current, required this.latest});

  final String current;
  final ReleaseInfo latest;

  @override
  ConsumerState<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends ConsumerState<UpdateDialog> {
  UpdateProgress? _progress;
  UpdateCancelToken? _cancelToken;
  String? _error;

  bool get _busy => _progress != null;

  @override
  void dispose() {
    _cancelToken?.cancel();
    super.dispose();
  }

  Future<void> _startUpdate() async {
    final token = UpdateCancelToken();
    setState(() {
      _cancelToken = token;
      _error = null;
      _progress = const UpdateProgress(phase: UpdatePhase.resolving);
    });
    try {
      await ref
          .read(appUpdaterProvider)
          .downloadAndInstall(
            widget.latest,
            onProgress: (progress) {
              if (!mounted) return;
              setState(() => _progress = progress);
            },
            cancelToken: token,
          );
      // Production installs terminate via quitAppForUpdate before returning;
      // close cleanly when a fake updater completes in tests.
      if (mounted) Navigator.pop(context, _UpdateChoice.installed);
    } on UpdateCancelledException {
      if (!mounted) return;
      setState(() {
        _progress = null;
        _cancelToken = null;
      });
    } catch (e, st) {
      log.error('update', 'In-place update failed', e, st);
      if (!mounted) return;
      setState(() {
        _progress = null;
        _cancelToken = null;
        _error = e.toString();
      });
    }
  }

  String _phaseLabel(AppLocalizations l, UpdateProgress progress) {
    return switch (progress.phase) {
      UpdatePhase.resolving => l.updatePhaseResolving,
      UpdatePhase.downloading => l.updatePhaseDownloading(
        formatDownloadBytes(progress.receivedBytes, progress.totalBytes),
      ),
      UpdatePhase.verifying => l.updatePhaseVerifying,
      UpdatePhase.extracting => l.updatePhaseExtracting,
      UpdatePhase.installing => l.updatePhaseInstalling,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final updater = ref.watch(appUpdaterProvider);
    final target = updater.target;
    final canSelfUpdate = target.isSupported;

    final Widget content;
    final List<Widget> actions;

    if (_progress case final progress?) {
      final canCancel = progress.phase != UpdatePhase.installing;
      content = ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 340),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _phaseLabel(l, progress),
              key: const ValueKey('update-progress-label'),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                key: const ValueKey('update-progress-bar'),
                value: progress.fraction,
                minHeight: 6,
              ),
            ),
          ],
        ),
      );
      actions = [
        TextButton(
          key: const ValueKey('update-cancel'),
          onPressed: canCancel ? () => _cancelToken?.cancel() : null,
          child: Text(l.cancel),
        ),
      ];
    } else if (_error case final error?) {
      content = ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: SelectableText(
                l.updateFailed(error),
                key: const ValueKey('update-error-text'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onErrorContainer,
                ),
              ),
            ),
          ],
        ),
      );
      actions = [
        TextButton(
          key: const ValueKey('update-later'),
          onPressed: () => Navigator.pop(context, _UpdateChoice.later),
          child: Text(l.updateLater),
        ),
        TextButton(
          key: const ValueKey('update-go'),
          onPressed: () => Navigator.pop(context, _UpdateChoice.go),
          child: Text(l.updateGo),
        ),
        if (canSelfUpdate)
          FilledButton(
            key: const ValueKey('update-retry'),
            onPressed: _startUpdate,
            child: Text(l.updateRetry),
          ),
      ];
    } else {
      final bodyText = switch (target.availability) {
        SelfUpdateAvailability.supported => l.updateAvailableInPlaceBody(
          widget.current,
        ),
        SelfUpdateAvailability.readOnlyVolume => l.updateAvailableReadOnlyBody(
          widget.current,
        ),
        SelfUpdateAvailability.notPackagedApp ||
        SelfUpdateAvailability.unsupportedPlatform => l.updateAvailableBody(
          widget.current,
        ),
      };
      content = ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(bodyText),
            if (canSelfUpdate) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('update-go'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    textStyle: theme.textTheme.bodySmall,
                  ),
                  onPressed: () => Navigator.pop(context, _UpdateChoice.go),
                  icon: const Icon(Icons.open_in_new, size: 14),
                  label: Text(l.updateGo),
                ),
              ),
            ],
          ],
        ),
      );
      actions = [
        TextButton(
          key: const ValueKey('update-ignore'),
          onPressed: () => Navigator.pop(context, _UpdateChoice.ignore),
          child: Text(l.updateIgnore),
        ),
        TextButton(
          key: const ValueKey('update-later'),
          onPressed: () => Navigator.pop(context, _UpdateChoice.later),
          child: Text(l.updateLater),
        ),
        if (canSelfUpdate)
          FilledButton(
            key: const ValueKey('update-install'),
            onPressed: _startUpdate,
            child: Text(l.updateNow),
          )
        else
          FilledButton(
            key: const ValueKey('update-go'),
            onPressed: () => Navigator.pop(context, _UpdateChoice.go),
            child: Text(l.updateGo),
          ),
      ];
    }

    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        key: const ValueKey('update-dialog'),
        icon: const Icon(Icons.system_update_alt),
        title: Text(l.updateAvailableTitle(widget.latest.version)),
        content: content,
        actions: actions,
      ),
    );
  }
}

/// Formats byte progress for the download indicator, e.g. `12.4 / 45.2 MB (27%)`.
String formatDownloadBytes(int receivedBytes, int? totalBytes) {
  const mb = 1024 * 1024;
  const kb = 1024;
  if (totalBytes != null && totalBytes > 0) {
    final pct = ((receivedBytes / totalBytes) * 100).clamp(0, 100).round();
    if (totalBytes >= mb) {
      final r = (receivedBytes / mb).toStringAsFixed(1);
      final t = (totalBytes / mb).toStringAsFixed(1);
      return '$r / $t MB ($pct%)';
    }
    final r = (receivedBytes / kb).toStringAsFixed(0);
    final t = (totalBytes / kb).toStringAsFixed(0);
    return '$r / $t KB ($pct%)';
  }
  if (receivedBytes >= mb) {
    return '${(receivedBytes / mb).toStringAsFixed(1)} MB';
  }
  return '${(receivedBytes / kb).toStringAsFixed(0)} KB';
}

/// The "check for updates" link under the version in Settings.
class CheckUpdatesLink extends ConsumerStatefulWidget {
  const CheckUpdatesLink({super.key});

  @override
  ConsumerState<CheckUpdatesLink> createState() => _CheckUpdatesLinkState();
}

class _CheckUpdatesLinkState extends ConsumerState<CheckUpdatesLink> {
  bool _checking = false;

  Future<void> _check() async {
    setState(() => _checking = true);
    try {
      await checkForUpdates(context, ref, manual: true);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return TextButton(
      key: const ValueKey('check-updates'),
      onPressed: _checking ? null : _check,
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        textStyle: theme.textTheme.bodySmall,
      ),
      child: Text(
        _checking ? context.l10n.updateChecking : context.l10n.updateCheck,
      ),
    );
  }
}

/// Checks once, a moment after start, when the setting is on.
class StartupUpdateCheck extends ConsumerStatefulWidget {
  const StartupUpdateCheck({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<StartupUpdateCheck> createState() => _StartupUpdateCheckState();
}

class _StartupUpdateCheckState extends ConsumerState<StartupUpdateCheck> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (ref.read(settingsProvider).autoCheckUpdates) {
      // Not while the window is still appearing.
      _timer = Timer(const Duration(seconds: 3), () {
        if (mounted) checkForUpdates(context, ref, manual: false);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
