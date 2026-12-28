import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_log.dart';
import 'app_updater.dart';

/// Where releases are published.
const releasesUrl = 'https://github.com/ueeedev/uessh/releases/latest';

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
