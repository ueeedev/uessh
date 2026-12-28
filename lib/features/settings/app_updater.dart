import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/app_log.dart';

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

/// Whether the current installation can be replaced in place.
enum SelfUpdateAvailability {
  /// Packaged macOS `.app` or Windows install ready for in-place replacement.
  supported,

  /// Running directly from a read-only mounted DMG or macOS App Translocation.
  readOnlyVolume,

  /// Running as a debug/test runner or unrecognized executable layout.
  notPackagedApp,

  /// Platform without in-place replacement support (e.g. Linux/mobile).
  unsupportedPlatform,
}

/// Resolved on-disk location of the running uessh installation.
class SelfUpdateTarget {
  const SelfUpdateTarget._({
    required this.availability,
    this.installPath,
    this.executableName,
  });

  const SelfUpdateTarget.supported({
    required String installPath,
    required String executableName,
  }) : this._(
         availability: SelfUpdateAvailability.supported,
         installPath: installPath,
         executableName: executableName,
       );

  const SelfUpdateTarget.unavailable(SelfUpdateAvailability availability)
    : this._(availability: availability);

  final SelfUpdateAvailability availability;

  /// On macOS: the `.app` bundle directory (e.g. `/Applications/uessh.app`).
  /// On Windows: the installation directory containing `uessh.exe`.
  final String? installPath;

  /// Executable filename (e.g. `uessh` or `uessh.exe`).
  final String? executableName;

  bool get isSupported => availability == SelfUpdateAvailability.supported;
}

/// High-level stage of an in-app update.
enum UpdatePhase { resolving, downloading, verifying, extracting, installing }

/// Live progress reported while applying an in-app update.
class UpdateProgress {
  const UpdateProgress({
    required this.phase,
    this.receivedBytes = 0,
    this.totalBytes,
  });

  final UpdatePhase phase;
  final int receivedBytes;
  final int? totalBytes;

  /// Fractional progress (0..1) while downloading with a known total size;
  /// `null` for indeterminate phases.
  double? get fraction {
    if (phase != UpdatePhase.downloading) return null;
    final total = totalBytes;
    if (total == null || total <= 0) return null;
    return (receivedBytes / total).clamp(0.0, 1.0);
  }
}

/// Cooperative cancellation signal for an in-flight update.
class UpdateCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final snapshot = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in snapshot) {
      try {
        listener();
      } catch (_) {}
    }
  }

  void onCancel(void Function() listener) {
    if (_cancelled) {
      listener();
    } else {
      _listeners.add(listener);
    }
  }

  void throwIfCancelled() {
    if (_cancelled) throw const UpdateCancelledException();
  }
}

class UpdateCancelledException implements Exception {
  const UpdateCancelledException();

  @override
  String toString() => 'Update cancelled';
}

class AppUpdateException implements Exception {
  const AppUpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Downloads, verifies, extracts, and replaces the running app in place.
/// Replaceable in tests via [appUpdaterProvider].
abstract class AppUpdater {
  SelfUpdateTarget get target;

  bool get canSelfUpdate => target.isSupported;

  /// Performs the full in-place update for [release] and terminates the
  /// running app once the detached replacement helper is launched.
  Future<void> downloadAndInstall(
    ReleaseInfo release, {
    required void Function(UpdateProgress progress) onProgress,
    required UpdateCancelToken cancelToken,
  });
}

final appUpdaterProvider = Provider<AppUpdater>((ref) => DefaultAppUpdater());

/// GitHub repository owning uessh releases.
const _githubRepoPath = '/ueeedev/uessh/';
const _githubApiRepoPath = '/repos/ueeedev/uessh/';

/// Only allow HTTPS downloads from uessh's GitHub repository and GitHub's
/// release CDN hosts (including every redirect hop).
bool isTrustedDownloadUrl(Uri uri) {
  if (uri.scheme != 'https') return false;
  if (uri.userInfo.isNotEmpty) return false;
  final host = uri.host.toLowerCase();
  if (host == 'github.com') {
    return uri.path.startsWith(_githubRepoPath);
  }
  if (host == 'api.github.com') {
    return uri.path.startsWith(_githubApiRepoPath);
  }
  if (host.endsWith('.githubusercontent.com') &&
      host.length > '.githubusercontent.com'.length) {
    return true;
  }
  return false;
}

/// Expected release artifact name published by `.github/workflows/release.yml`.
String? expectedAssetNameForPlatform(
  String version, {
  required String operatingSystem,
}) {
  final clean = version.startsWith('v') ? version.substring(1) : version;
  return switch (operatingSystem) {
    'macos' => 'uessh-$clean-macos.dmg',
    'windows' => 'uessh-$clean-windows-x64-portable.zip',
    _ => null,
  };
}

/// Resolves the macOS `.app` bundle path from [executablePath].
///
/// Rejects read-only mounted DMG paths (`/Volumes/...`), macOS Gatekeeper App
/// Translocation mounts (`/AppTranslocation/...`), and non-bundle runners
/// such as `flutter_tester`.
SelfUpdateTarget resolveMacOsTarget(String executablePath) {
  final normalized = executablePath.replaceAll('\\', '/');
  if (normalized.startsWith('/Volumes/') ||
      normalized.contains('/AppTranslocation/')) {
    return const SelfUpdateTarget.unavailable(
      SelfUpdateAvailability.readOnlyVolume,
    );
  }
  final parts = normalized.split('/').where((p) => p.isNotEmpty).toList();
  // Expect .../<AppName>.app/Contents/MacOS/<binary>
  if (parts.length < 4) {
    return const SelfUpdateTarget.unavailable(
      SelfUpdateAvailability.notPackagedApp,
    );
  }
  final binary = parts.last;
  final macOsDir = parts[parts.length - 2];
  final contentsDir = parts[parts.length - 3];
  final bundleName = parts[parts.length - 4];
  if (macOsDir != 'MacOS' ||
      contentsDir != 'Contents' ||
      !bundleName.endsWith('.app')) {
    return const SelfUpdateTarget.unavailable(
      SelfUpdateAvailability.notPackagedApp,
    );
  }
  final bundlePath = '/${parts.sublist(0, parts.length - 3).join('/')}';
  return SelfUpdateTarget.supported(
    installPath: bundlePath,
    executableName: binary,
  );
}

/// Resolves the Windows installation directory from [executablePath].
SelfUpdateTarget resolveWindowsTarget(String executablePath) {
  final normalized = executablePath.replaceAll('/', '\\');
  final sep = normalized.lastIndexOf('\\');
  if (sep <= 0 || sep == normalized.length - 1) {
    return const SelfUpdateTarget.unavailable(
      SelfUpdateAvailability.notPackagedApp,
    );
  }
  final dir = normalized.substring(0, sep);
  final exe = normalized.substring(sep + 1);
  if (exe.toLowerCase() != 'uessh.exe') {
    return const SelfUpdateTarget.unavailable(
      SelfUpdateAvailability.notPackagedApp,
    );
  }
  return SelfUpdateTarget.supported(installPath: dir, executableName: exe);
}

/// Resolves the self-update target for the given OS and executable path.
SelfUpdateTarget resolveSelfUpdateTarget({
  required String operatingSystem,
  required String executablePath,
}) {
  return switch (operatingSystem) {
    'macos' => resolveMacOsTarget(executablePath),
    'windows' => resolveWindowsTarget(executablePath),
    _ => const SelfUpdateTarget.unavailable(
      SelfUpdateAvailability.unsupportedPlatform,
    ),
  };
}

/// Parses standard `shasum -a 256` / `sha256sum` output (`<hex>  <filename>`)
/// and returns the lowercase 64-char hex digest for [assetName], if present.
String? parseSha256Sums(String content, String assetName) {
  final targetLower = assetName.toLowerCase();
  final lineRe = RegExp(r'^\s*([0-9a-fA-F]{64})\s+\*?(.+?)\s*$');
  for (final rawLine in const LineSplitter().convert(content)) {
    final m = lineRe.firstMatch(rawLine);
    if (m == null) continue;
    final digest = m.group(1)!.toLowerCase();
    var name = m.group(2)!.trim();
    // Strip optional path prefix such as `./` or `dist/`.
    final slash = name.lastIndexOf(RegExp(r'[/\\]'));
    if (slash >= 0) name = name.substring(slash + 1);
    if (name.toLowerCase() == targetLower) return digest;
  }
  return null;
}

/// Extracts a lowercase 64-char SHA-256 hex digest from GitHub API's
/// `asset.digest` field (`"sha256:<hex>"`).
String? parseGitHubDigest(Object? digest) {
  if (digest is! String) return null;
  final trimmed = digest.trim().toLowerCase();
  final hex = trimmed.startsWith('sha256:') ? trimmed.substring(7) : trimmed;
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(hex)) return null;
  return hex;
}

/// Picks the best platform [UpdateAsset] from a GitHub Release JSON payload.
({UpdateAsset? asset, Uri? checksumsUrl}) parseReleaseAssetsJson(
  Map<String, Object?> json, {
  required String version,
  required String operatingSystem,
}) {
  final rawAssets = json['assets'];
  if (rawAssets is! List) return (asset: null, checksumsUrl: null);

  final expectedName = expectedAssetNameForPlatform(
    version,
    operatingSystem: operatingSystem,
  );
  final suffix = switch (operatingSystem) {
    'macos' => '-macos.dmg',
    'windows' => '-windows-x64-portable.zip',
    _ => null,
  };

  UpdateAsset? exactMatch;
  UpdateAsset? suffixMatch;
  Uri? checksumsUrl;

  for (final item in rawAssets) {
    if (item is! Map) continue;
    final name = item['name'];
    final rawUrl = item['browser_download_url'];
    if (name is! String || rawUrl is! String) continue;
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) continue;

    if (name.toLowerCase() == 'sha256sums.txt') {
      checksumsUrl = uri;
      continue;
    }

    final size = item['size'] is int ? item['size'] as int : null;
    final sha = parseGitHubDigest(item['digest']);
    final candidate = UpdateAsset(
      name: name,
      downloadUrl: rawUrl,
      size: size,
      sha256: sha,
    );

    if (expectedName != null &&
        name.toLowerCase() == expectedName.toLowerCase()) {
      exactMatch = candidate;
    } else if (suffix != null &&
        name.toLowerCase().endsWith(suffix) &&
        suffixMatch == null) {
      suffixMatch = candidate;
    }
  }

  return (asset: exactMatch ?? suffixMatch, checksumsUrl: checksumsUrl);
}

/// Computes the lowercase hex SHA-256 hash of [file] in streaming chunks.
Future<String> computeFileSha256(
  File file, {
  UpdateCancelToken? cancelToken,
}) async {
  final sink = Sha256().newHashSink();
  await for (final chunk in file.openRead()) {
    cancelToken?.throwIfCancelled();
    sink.add(chunk);
  }
  sink.close();
  final hash = await sink.hash();
  final buf = StringBuffer();
  for (final b in hash.bytes) {
    buf.write(b.toRadixString(16).padLeft(2, '0'));
  }
  return buf.toString();
}

/// Escapes [value] for POSIX `/bin/sh` single-quoted literals.
String shSingleQuote(String value) => "'${value.replaceAll("'", "'\\''")}'";

/// Escapes [value] for PowerShell single-quoted literals.
String psSingleQuote(String value) => "'${value.replaceAll("'", "''")}'";

/// Generates the macOS swap script body that atomically replaces [targetAppPath]
/// with [stagedAppPath], rolling back to a hidden sibling backup on error.
String buildMacOsSwapScript({
  required int pid,
  required String stagedAppPath,
  required String targetAppPath,
}) {
  final cleanTarget = targetAppPath.endsWith('/') && targetAppPath.length > 1
      ? targetAppPath.substring(0, targetAppPath.length - 1)
      : targetAppPath;
  final parent = Directory(cleanTarget).parent.path;
  final base = cleanTarget.split('/').last;
  final backupPath = '$parent/.$base.backup.$pid';
  final qStaged = shSingleQuote(stagedAppPath);
  final qTarget = shSingleQuote(cleanTarget);
  final qBackup = shSingleQuote(backupPath);

  return '''#!/bin/sh
set -eu

STAGED=$qStaged
TARGET=$qTarget
BACKUP=$qBackup

rm -rf "\$BACKUP"
if [ -d "\$TARGET" ]; then
  mv "\$TARGET" "\$BACKUP"
fi

if ! mv "\$STAGED" "\$TARGET" 2>/dev/null; then
  rm -rf "\$TARGET"
  if ! ditto "\$STAGED" "\$TARGET"; then
    rm -rf "\$TARGET"
    if [ -d "\$BACKUP" ]; then
      mv "\$BACKUP" "\$TARGET"
    fi
    exit 1
  fi
fi

if [ ! -d "\$TARGET/Contents/MacOS" ]; then
  rm -rf "\$TARGET"
  if [ -d "\$BACKUP" ]; then
    mv "\$BACKUP" "\$TARGET"
  fi
  exit 1
fi

# Strip quarantine attribute so Gatekeeper does not re-block an already-allowed app.
xattr -dr com.apple.quarantine "\$TARGET" 2>/dev/null || true
# Refresh bundle mtime so Finder/Dock pick up the updated metadata.
touch "\$TARGET" 2>/dev/null || true
rm -rf "\$BACKUP"
''';
}

/// Generates the detached macOS launcher script that waits for [pid] to exit,
/// runs [swapScriptPath] (elevating via AppleScript only when [useAdmin] is
/// true), relaunches [targetAppPath] as the logged-in user, and removes
/// [workDir].
String buildMacOsLauncherScript({
  required int pid,
  required String swapScriptPath,
  required String targetAppPath,
  required String workDir,
  required bool useAdmin,
  String openCommand = 'open',
}) {
  final qSwap = shSingleQuote(swapScriptPath);
  final qTarget = shSingleQuote(targetAppPath);
  final qWork = shSingleQuote(workDir);
  final qOpen = shSingleQuote(openCommand);

  final swapStep = useAdmin
      ? '''osascript - "\$SWAP" <<'APPLESCRIPT' || true
on run argv
  do shell script "/bin/sh " & quoted form of (item 1 of argv) with administrator privileges
end run
APPLESCRIPT'''
      : '/bin/sh "\$SWAP" || true';

  return '''#!/bin/sh
set -u

APP_PID=$pid
SWAP=$qSwap
TARGET=$qTarget
WORK=$qWork
OPEN_CMD=$qOpen

# Wait up to 30 seconds for the running app process to terminate.
i=0
while kill -0 "\$APP_PID" 2>/dev/null; do
  i=\$((i + 1))
  if [ "\$i" -ge 150 ]; then
    break
  fi
  sleep 0.2
done
sleep 0.3

$swapStep

# Always relaunch TARGET (new version if swap succeeded, or previous version if
# the user cancelled the admin prompt / rollback kept it intact).
if [ -d "\$TARGET" ]; then
  "\$OPEN_CMD" "\$TARGET" >/dev/null 2>&1 || true
fi

rm -rf "\$WORK" >/dev/null 2>&1 || true
''';
}

/// Generates the Windows PowerShell script that replaces files in [targetDir]
/// with [extractedDir] while preserving Inno Setup uninstaller files
/// (`unins*.exe` / `unins*.dat`) and rolling back cleanly on failure.
String buildWindowsSwapScript({
  required String extractedDir,
  required String targetDir,
  required String backupDir,
}) {
  final qExtracted = psSingleQuote(extractedDir);
  final qTarget = psSingleQuote(targetDir);
  final qBackup = psSingleQuote(backupDir);

  return '''\$ErrorActionPreference = 'Stop'
\$extracted = $qExtracted
\$target = $qTarget
\$backup = $qBackup
\$copyStarted = \$false

function Is-InnoUninstaller([string]\$name) {
  return \$name -match '^unins\\d+\\.(exe|dat)\$'
}

if (Test-Path -LiteralPath \$backup) {
  Remove-Item -LiteralPath \$backup -Recurse -Force
}
New-Item -ItemType Directory -Path \$backup -Force | Out-Null

try {
  # Move existing install files into backup, retrying briefly while Windows /
  # Defender releases file locks after uessh.exe exits.
  \$existing = Get-ChildItem -LiteralPath \$target -Force
  foreach (\$item in \$existing) {
    if (Is-InnoUninstaller \$item.Name) { continue }
    \$moved = \$false
    for (\$attempt = 0; \$attempt -lt 15; \$attempt++) {
      try {
        Move-Item -LiteralPath \$item.FullName -Destination (Join-Path \$backup \$item.Name) -Force
        \$moved = \$true
        break
      } catch {
        Start-Sleep -Milliseconds 400
      }
    }
    if (-not \$moved) {
      throw "Failed to back up \$(\$item.Name)"
    }
  }

  \$copyStarted = \$true
  \$incoming = Get-ChildItem -LiteralPath \$extracted -Force
  foreach (\$item in \$incoming) {
    if (Is-InnoUninstaller \$item.Name) { continue }
    Copy-Item -LiteralPath \$item.FullName -Destination (Join-Path \$target \$item.Name) -Recurse -Force
  }
} catch {
  # Roll back any partially copied files and restore every backed-up item.
  if (\$copyStarted) {
    \$partial = Get-ChildItem -LiteralPath \$target -Force -ErrorAction SilentlyContinue
    foreach (\$item in \$partial) {
      if (Is-InnoUninstaller \$item.Name) { continue }
      Remove-Item -LiteralPath \$item.FullName -Recurse -Force -ErrorAction SilentlyContinue
    }
  }
  \$backedUp = Get-ChildItem -LiteralPath \$backup -Force -ErrorAction SilentlyContinue
  foreach (\$item in \$backedUp) {
    Move-Item -LiteralPath \$item.FullName -Destination (Join-Path \$target \$item.Name) -Force -ErrorAction SilentlyContinue
  }
  throw
}
''';
}

/// Generates the detached Windows PowerShell launcher script that waits for
/// [pid] to exit, invokes [swapScriptPath] (via UAC `-Verb RunAs` only when
/// [useAdmin] is true), relaunches `<targetDir>\<exeName>` as the normal user,
/// and removes [workDir].
String buildWindowsLauncherScript({
  required int pid,
  required String swapScriptPath,
  required String targetDir,
  required String exeName,
  required String workDir,
  required bool useAdmin,
}) {
  final qSwap = psSingleQuote(swapScriptPath);
  final qTarget = psSingleQuote(targetDir);
  final qExe = psSingleQuote(exeName);
  final qWork = psSingleQuote(workDir);

  final swapInvocation = useAdmin
      ? '''try {
  \$p = Start-Process -FilePath 'powershell.exe' -Verb RunAs -WindowStyle Hidden -PassThru -Wait -ArgumentList @(
    '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', \$swap
  )
} catch {
  # User cancelled UAC or elevation failed; fall through to relaunch existing app.
}'''
      : '''try {
  & \$swap
} catch {
  # Swap rolled back cleanly; fall through to relaunch existing app.
}''';

  return '''\$ErrorActionPreference = 'SilentlyContinue'
\$appPid = $pid
\$swap = $qSwap
\$target = $qTarget
\$exePath = Join-Path \$target $qExe
\$work = $qWork

# Wait up to 30 seconds for the running app process to exit.
for (\$i = 0; \$i -lt 150; \$i++) {
  if (-not (Get-Process -Id \$appPid -ErrorAction SilentlyContinue)) { break }
  Start-Sleep -Milliseconds 200
}
Start-Sleep -Milliseconds 500

$swapInvocation

if (Test-Path -LiteralPath \$exePath) {
  Start-Process -FilePath \$exePath -WorkingDirectory \$target
}

Start-Sleep -Seconds 1
Remove-Item -LiteralPath \$work -Recurse -Force -ErrorAction SilentlyContinue
''';
}

/// Writes UTF-8 text with a leading BOM so Windows PowerShell 5.1 parses
/// non-ASCII paths (such as CJK usernames) without mojibake.
Future<void> writeUtf8BomFile(File file, String content) async {
  final encoded = utf8.encode(content);
  final bytes = <int>[0xEF, 0xBB, 0xBF, ...encoded];
  await file.writeAsBytes(bytes, flush: true);
}

/// Terminates uessh cleanly even when background/tray mode is enabled so the
/// detached replacement helper can overwrite the app immediately.
Future<void> quitAppForUpdate() async {
  log.info('update', 'Exiting uessh to finish in-place update');
  try {
    await windowManager.setPreventClose(false);
  } catch (_) {}
  try {
    await trayManager.destroy();
  } catch (_) {}
  try {
    await windowManager.destroy();
  } catch (_) {}
  exit(0);
}

/// Production [AppUpdater] supporting macOS `.dmg` and Windows portable `.zip`
/// in-place replacement.
class DefaultAppUpdater implements AppUpdater {
  DefaultAppUpdater({
    String? operatingSystem,
    String? executablePath,
    bool Function(Uri uri)? urlValidator,
    Future<void> Function()? quitApp,
    this.tempRoot,
    Uri? releaseApiBase,
  }) : _os = operatingSystem ?? Platform.operatingSystem,
       _executablePath = executablePath ?? Platform.resolvedExecutable,
       _urlValidator = urlValidator ?? isTrustedDownloadUrl,
       _quitApp = quitApp ?? quitAppForUpdate,
       _releaseApiBase =
           releaseApiBase ??
           Uri.parse('https://api.github.com/repos/ueeedev/uessh/releases');

  final String _os;
  final String _executablePath;
  final bool Function(Uri uri) _urlValidator;
  final Future<void> Function() _quitApp;
  final Directory? tempRoot;
  final Uri _releaseApiBase;

  @override
  SelfUpdateTarget get target => resolveSelfUpdateTarget(
    operatingSystem: _os,
    executablePath: _executablePath,
  );

  @override
  bool get canSelfUpdate => target.isSupported;

  @override
  Future<void> downloadAndInstall(
    ReleaseInfo release, {
    required void Function(UpdateProgress progress) onProgress,
    required UpdateCancelToken cancelToken,
  }) async {
    final resolvedTarget = target;
    if (!resolvedTarget.isSupported) {
      throw AppUpdateException(
        'In-place update is unavailable (${resolvedTarget.availability.name})',
      );
    }

    onProgress(const UpdateProgress(phase: UpdatePhase.resolving));
    cancelToken.throwIfCancelled();

    final asset = await resolveAsset(release, cancelToken: cancelToken);
    cancelToken.throwIfCancelled();

    final baseTemp = tempRoot ?? Directory.systemTemp;
    final workDir = await baseTemp.createTemp('uessh_update_');
    var helperLaunched = false;

    try {
      final packageFile = File(
        '${workDir.path}${Platform.pathSeparator}${asset.name}',
      );
      await downloadAsset(
        asset,
        destination: packageFile,
        onProgress: onProgress,
        cancelToken: cancelToken,
      );

      final expectedSha = asset.sha256;
      if (expectedSha != null && expectedSha.isNotEmpty) {
        onProgress(const UpdateProgress(phase: UpdatePhase.verifying));
        cancelToken.throwIfCancelled();
        final actualSha = await computeFileSha256(
          packageFile,
          cancelToken: cancelToken,
        );
        if (actualSha.toLowerCase() != expectedSha.toLowerCase()) {
          throw const AppUpdateException(
            'Downloaded package checksum mismatch (SHA-256 verification failed)',
          );
        }
        log.info('update', 'Verified SHA-256 for ${asset.name}');
      } else {
        log.info(
          'update',
          'No SHA-256 published for ${asset.name}; skipping checksum check',
        );
      }

      onProgress(const UpdateProgress(phase: UpdatePhase.extracting));
      cancelToken.throwIfCancelled();

      if (_os == 'macos') {
        final stagedApp = await _extractMacOsDmg(
          packageFile,
          workDir,
          cancelToken: cancelToken,
        );
        cancelToken.throwIfCancelled();
        onProgress(const UpdateProgress(phase: UpdatePhase.installing));
        await _launchMacOsReplacement(
          stagedApp: stagedApp,
          targetAppPath: resolvedTarget.installPath!,
          workDir: workDir,
        );
      } else if (_os == 'windows') {
        final extractedDir = await _extractWindowsZip(
          packageFile,
          workDir,
          cancelToken: cancelToken,
        );
        cancelToken.throwIfCancelled();
        onProgress(const UpdateProgress(phase: UpdatePhase.installing));
        await _launchWindowsReplacement(
          extractedDir: extractedDir,
          targetDir: resolvedTarget.installPath!,
          exeName: resolvedTarget.executableName!,
          workDir: workDir,
        );
      } else {
        throw AppUpdateException('Unsupported platform: $_os');
      }

      helperLaunched = true;
      await _quitApp();
    } finally {
      if (!helperLaunched) {
        try {
          if (workDir.existsSync()) {
            await workDir.delete(recursive: true);
          }
        } catch (_) {}
      }
    }
  }

  /// Resolves the platform [UpdateAsset] (and SHA-256 if published) for
  /// [release], preferring pre-resolved metadata, then GitHub's tag API, then
  /// deterministic release download URLs.
  Future<UpdateAsset> resolveAsset(
    ReleaseInfo release, {
    required UpdateCancelToken cancelToken,
  }) async {
    if (release.asset != null) return release.asset!;

    final version = release.version.startsWith('v')
        ? release.version.substring(1)
        : release.version;
    final expectedName = expectedAssetNameForPlatform(
      version,
      operatingSystem: _os,
    );
    if (expectedName == null) {
      throw AppUpdateException('No release package defined for $_os');
    }

    UpdateAsset? apiAsset;
    Uri? checksumsUrl;
    try {
      final tagUri = Uri.parse('${_releaseApiBase.toString()}/tags/v$version');
      final body = await _getSmallText(
        tagUri,
        accept: 'application/vnd.github+json',
        cancelToken: cancelToken,
      );
      final decoded = jsonDecode(body);
      if (decoded is Map<String, Object?>) {
        final parsed = parseReleaseAssetsJson(
          decoded,
          version: version,
          operatingSystem: _os,
        );
        apiAsset = parsed.asset;
        checksumsUrl = parsed.checksumsUrl;
      }
    } on UpdateCancelledException {
      rethrow;
    } catch (e) {
      log.info(
        'update',
        'Release tag API lookup failed ($e); using deterministic asset URL',
      );
    }

    final asset =
        apiAsset ??
        UpdateAsset(
          name: expectedName,
          downloadUrl:
              'https://github.com/ueeedev/uessh/releases/download/v$version/$expectedName',
        );

    if (asset.sha256 != null) return asset;

    final sumsUri =
        checksumsUrl ??
        Uri.parse(
          'https://github.com/ueeedev/uessh/releases/download/v$version/SHA256SUMS.txt',
        );
    try {
      final sumsText = await _getSmallText(sumsUri, cancelToken: cancelToken);
      final sha = parseSha256Sums(sumsText, asset.name);
      if (sha != null) {
        return UpdateAsset(
          name: asset.name,
          downloadUrl: asset.downloadUrl,
          size: asset.size,
          sha256: sha,
        );
      }
    } on UpdateCancelledException {
      rethrow;
    } catch (_) {
      // Older releases may not publish SHA256SUMS.txt; proceed cleanly.
    }
    return asset;
  }

  /// Downloads [asset] to [destination], validating every redirect hop against
  /// [_urlValidator] and reporting live byte progress.
  Future<void> downloadAsset(
    UpdateAsset asset, {
    required File destination,
    required void Function(UpdateProgress progress) onProgress,
    required UpdateCancelToken cancelToken,
  }) async {
    final startUri = Uri.tryParse(asset.downloadUrl);
    if (startUri == null || !_urlValidator(startUri)) {
      throw AppUpdateException(
        'Untrusted update download URL: ${asset.downloadUrl}',
      );
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..userAgent = 'uessh';
    cancelToken.onCancel(() => client.close(force: true));

    final partFile = File('${destination.path}.part');
    IOSink? sink;
    try {
      final response = await _openWithTrustedRedirects(
        client,
        startUri,
        cancelToken: cancelToken,
      );
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw AppUpdateException(
          'Download failed (HTTP ${response.statusCode})',
        );
      }

      final contentLength = response.contentLength;
      final totalBytes = contentLength > 0 ? contentLength : asset.size;
      var received = 0;
      var lastReported = 0;
      const reportStep = 64 * 1024;

      onProgress(
        UpdateProgress(
          phase: UpdatePhase.downloading,
          receivedBytes: 0,
          totalBytes: totalBytes,
        ),
      );

      sink = partFile.openWrite();
      await for (final chunk in response) {
        cancelToken.throwIfCancelled();
        sink.add(chunk);
        received += chunk.length;
        if (received - lastReported >= reportStep ||
            (totalBytes != null && received >= totalBytes)) {
          lastReported = received;
          onProgress(
            UpdateProgress(
              phase: UpdatePhase.downloading,
              receivedBytes: received,
              totalBytes: totalBytes,
            ),
          );
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;

      cancelToken.throwIfCancelled();
      if (received == 0) {
        throw const AppUpdateException('Downloaded update package is empty');
      }
      if (contentLength > 0 && received != contentLength) {
        throw AppUpdateException(
          'Incomplete download ($received of $contentLength bytes)',
        );
      }

      onProgress(
        UpdateProgress(
          phase: UpdatePhase.downloading,
          receivedBytes: received,
          totalBytes: totalBytes ?? received,
        ),
      );

      if (destination.existsSync()) await destination.delete();
      await partFile.rename(destination.path);
    } catch (e) {
      if (sink != null) {
        try {
          await sink.close();
        } catch (_) {}
      }
      try {
        if (partFile.existsSync()) await partFile.delete();
      } catch (_) {}
      if (cancelToken.isCancelled) throw const UpdateCancelledException();
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  Future<HttpClientResponse> _openWithTrustedRedirects(
    HttpClient client,
    Uri initialUri, {
    String? accept,
    required UpdateCancelToken cancelToken,
  }) async {
    var current = initialUri;
    for (var hop = 0; hop <= 5; hop++) {
      cancelToken.throwIfCancelled();
      if (!_urlValidator(current)) {
        throw AppUpdateException(
          'Blocked redirect to untrusted host: $current',
        );
      }
      final req = await client.getUrl(current);
      req.followRedirects = false;
      if (accept != null) {
        req.headers.set(HttpHeaders.acceptHeader, accept);
      }
      final res = await req.close().timeout(const Duration(seconds: 30));
      if (res.isRedirect) {
        final location = res.headers.value(HttpHeaders.locationHeader);
        await res.drain<void>();
        if (location == null || location.isEmpty) {
          throw const AppUpdateException('Redirect missing Location header');
        }
        current = current.resolve(location);
        continue;
      }
      return res;
    }
    throw const AppUpdateException(
      'Too many redirects while downloading update',
    );
  }

  Future<String> _getSmallText(
    Uri uri, {
    String? accept,
    required UpdateCancelToken cancelToken,
  }) async {
    if (!_urlValidator(uri)) {
      throw AppUpdateException('Untrusted URL: $uri');
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10)
      ..userAgent = 'uessh';
    cancelToken.onCancel(() => client.close(force: true));
    try {
      final res = await _openWithTrustedRedirects(
        client,
        uri,
        accept: accept,
        cancelToken: cancelToken,
      );
      final body = await res
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${res.statusCode}', uri: uri);
      }
      return body;
    } catch (_) {
      if (cancelToken.isCancelled) throw const UpdateCancelledException();
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  Future<Directory> _extractMacOsDmg(
    File dmgFile,
    Directory workDir, {
    required UpdateCancelToken cancelToken,
  }) async {
    final mountDir = Directory('${workDir.path}/mnt');
    final stagedDir = Directory('${workDir.path}/staged');
    await mountDir.create(recursive: true);
    await stagedDir.create(recursive: true);

    var mounted = false;
    try {
      final attach = await Process.run('hdiutil', [
        'attach',
        '-nobrowse',
        '-readonly',
        '-noverify',
        '-noautoopen',
        '-mountpoint',
        mountDir.path,
        dmgFile.path,
      ]);
      if (attach.exitCode != 0) {
        throw AppUpdateException(
          'Failed to mount DMG: ${attach.stderr.toString().trim()}',
        );
      }
      mounted = true;
      cancelToken.throwIfCancelled();

      Directory? sourceApp = Directory('${mountDir.path}/uessh.app');
      if (!sourceApp.existsSync()) {
        sourceApp = null;
        await for (final entity in mountDir.list()) {
          if (entity is Directory && entity.path.endsWith('.app')) {
            sourceApp = entity;
            break;
          }
        }
      }
      if (sourceApp == null) {
        throw const AppUpdateException('No .app bundle found inside DMG');
      }

      final stagedApp = Directory('${stagedDir.path}/uessh.app');
      final copy = await Process.run('ditto', [sourceApp.path, stagedApp.path]);
      if (copy.exitCode != 0) {
        throw AppUpdateException(
          'Failed to extract app bundle: ${copy.stderr.toString().trim()}',
        );
      }
      cancelToken.throwIfCancelled();

      final binary = File('${stagedApp.path}/Contents/MacOS/uessh');
      final plist = File('${stagedApp.path}/Contents/Info.plist');
      if (!binary.existsSync() || !plist.existsSync()) {
        throw const AppUpdateException(
          'Extracted macOS app bundle is missing required Contents files',
        );
      }
      return stagedApp;
    } finally {
      if (mounted) {
        final detach = await Process.run('hdiutil', [
          'detach',
          mountDir.path,
          '-quiet',
        ]);
        if (detach.exitCode != 0) {
          await Process.run('hdiutil', [
            'detach',
            mountDir.path,
            '-force',
            '-quiet',
          ]);
        }
      }
    }
  }

  Future<Directory> _extractWindowsZip(
    File zipFile,
    Directory workDir, {
    required UpdateCancelToken cancelToken,
  }) async {
    final extracted = Directory('${workDir.path}\\extracted');
    await extracted.create(recursive: true);

    var ok = false;
    try {
      final tar = await Process.run('tar.exe', [
        '-xf',
        zipFile.path,
        '-C',
        extracted.path,
      ]);
      ok = tar.exitCode == 0;
    } catch (_) {
      ok = false;
    }

    if (!ok) {
      cancelToken.throwIfCancelled();
      final ps = await Process.run('powershell.exe', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        'Expand-Archive -LiteralPath ${psSingleQuote(zipFile.path)} '
            '-DestinationPath ${psSingleQuote(extracted.path)} -Force',
      ]);
      if (ps.exitCode != 0) {
        throw AppUpdateException(
          'Failed to extract ZIP: ${ps.stderr.toString().trim()}',
        );
      }
    }
    cancelToken.throwIfCancelled();

    // Support both flat portable zips (uessh.exe at root) and zips wrapped in
    // a single top-level folder.
    if (File('${extracted.path}\\uessh.exe').existsSync()) {
      return extracted;
    }
    final entries = extracted.listSync();
    if (entries.length == 1 && entries.first is Directory) {
      final nested = entries.first as Directory;
      if (File('${nested.path}\\uessh.exe').existsSync()) {
        return nested;
      }
    }
    throw const AppUpdateException(
      'Extracted Windows package does not contain uessh.exe',
    );
  }

  Future<void> _launchMacOsReplacement({
    required Directory stagedApp,
    required String targetAppPath,
    required Directory workDir,
  }) async {
    final targetDir = Directory(targetAppPath);
    final writable =
        await _isDirectoryWritable(targetDir.parent) &&
        await _isDirectoryWritable(Directory('${targetDir.path}/Contents'));

    final swapFile = File('${workDir.path}/swap.sh');
    final launcherFile = File('${workDir.path}/launch.sh');

    await swapFile.writeAsString(
      buildMacOsSwapScript(
        pid: pid,
        stagedAppPath: stagedApp.path,
        targetAppPath: targetAppPath,
      ),
      flush: true,
    );
    await launcherFile.writeAsString(
      buildMacOsLauncherScript(
        pid: pid,
        swapScriptPath: swapFile.path,
        targetAppPath: targetAppPath,
        workDir: workDir.path,
        useAdmin: !writable,
      ),
      flush: true,
    );
    await Process.run('chmod', ['+x', swapFile.path, launcherFile.path]);

    log.info(
      'update',
      'Spawning detached macOS updater (admin=${!writable}) for $targetAppPath',
    );
    await Process.start('/bin/sh', [
      launcherFile.path,
    ], mode: ProcessStartMode.detached);
  }

  Future<void> _launchWindowsReplacement({
    required Directory extractedDir,
    required String targetDir,
    required String exeName,
    required Directory workDir,
  }) async {
    final writable = await _isDirectoryWritable(Directory(targetDir));
    final swapFile = File('${workDir.path}\\swap.ps1');
    final launcherFile = File('${workDir.path}\\launch.ps1');
    final backupDir = '${workDir.path}\\backup';

    await writeUtf8BomFile(
      swapFile,
      buildWindowsSwapScript(
        extractedDir: extractedDir.path,
        targetDir: targetDir,
        backupDir: backupDir,
      ),
    );
    await writeUtf8BomFile(
      launcherFile,
      buildWindowsLauncherScript(
        pid: pid,
        swapScriptPath: swapFile.path,
        targetDir: targetDir,
        exeName: exeName,
        workDir: workDir.path,
        useAdmin: !writable,
      ),
    );

    log.info(
      'update',
      'Spawning detached Windows updater (admin=${!writable}) for $targetDir',
    );
    await Process.start('powershell.exe', [
      '-NoProfile',
      '-NonInteractive',
      '-WindowStyle',
      'Hidden',
      '-ExecutionPolicy',
      'Bypass',
      '-File',
      launcherFile.path,
    ], mode: ProcessStartMode.detached);
  }

  Future<bool> _isDirectoryWritable(Directory dir) async {
    if (!dir.existsSync()) return false;
    final probe = File(
      '${dir.path}${Platform.pathSeparator}.uessh_write_probe_$pid',
    );
    try {
      await probe.writeAsString('ok', flush: true);
      await probe.delete();
      return true;
    } catch (_) {
      try {
        if (probe.existsSync()) await probe.delete();
      } catch (_) {}
      return false;
    }
  }
}
