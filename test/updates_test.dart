import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uessh/material/app.dart';
import 'package:uessh/features/settings/app_settings.dart';
import 'package:uessh/features/settings/app_updater.dart';
import 'package:uessh/material/features/settings/updates.dart';

import 'test_helpers.dart';

class _RealHttpOverrides extends HttpOverrides {}

void main() {
  test('compareVersions', () {
    expect(compareVersions('0.1.10', '0.1.9'), 1);
    expect(compareVersions('v0.2', '0.1.99'), 1);
    expect(compareVersions('0.1.5', 'v0.1.5'), 0);
    expect(compareVersions('0.1.5+6', '0.1.5'), 0);
    expect(compareVersions('0.1.4', '0.1.5'), -1);
    expect(compareVersions('1.0.0-beta', '1.0.0'), 0);
  });

  test('the release page redirect gives the tag', () {
    expect(
      GitHubUpdateApi.tagFromUrl(
        'https://github.com/ueeedev/uessh/releases/tag/v0.1.4',
      ),
      'v0.1.4',
    );
    expect(
      GitHubUpdateApi.tagFromUrl('https://github.com/ueeedev/uessh/releases'),
      isNull,
    );
    expect(
      GitHubUpdateApi.tagFromUrl('https://evil.example/x/releases/tag/v9'),
      isNull,
    );
  });

  group('self-update target resolution', () {
    test(
      'macOS resolves packaged .app bundles and rejects DMG/translocation',
      () {
        final installed = resolveMacOsTarget(
          '/Applications/uessh.app/Contents/MacOS/uessh',
        );
        expect(installed.isSupported, isTrue);
        expect(installed.installPath, '/Applications/uessh.app');
        expect(installed.executableName, 'uessh');

        final custom = resolveMacOsTarget(
          '/Users/alice/My Apps/uessh-beta.app/Contents/MacOS/uessh',
        );
        expect(custom.isSupported, isTrue);
        expect(custom.installPath, '/Users/alice/My Apps/uessh-beta.app');

        expect(
          resolveMacOsTarget('/Volumes/uessh/uessh.app/Contents/MacOS/uessh')
              .availability,
          SelfUpdateAvailability.readOnlyVolume,
        );
        expect(
          resolveMacOsTarget(
            '/private/var/folders/xx/AppTranslocation/ABC/d/uessh.app/Contents/MacOS/uessh',
          ).availability,
          SelfUpdateAvailability.readOnlyVolume,
        );
        expect(
          resolveMacOsTarget('/usr/local/bin/flutter_tester').availability,
          SelfUpdateAvailability.notPackagedApp,
        );
      },
    );

    test('Windows resolves uessh.exe install dir and rejects test runner', () {
      final perUser = resolveWindowsTarget(
        r'C:\Users\Alice\AppData\Local\Programs\uessh\uessh.exe',
      );
      expect(perUser.isSupported, isTrue);
      expect(
        perUser.installPath,
        r'C:\Users\Alice\AppData\Local\Programs\uessh',
      );
      expect(perUser.executableName, 'uessh.exe');

      final allUsers = resolveWindowsTarget(
        r'C:\Program Files\uessh\uessh.exe',
      );
      expect(allUsers.isSupported, isTrue);
      expect(allUsers.installPath, r'C:\Program Files\uessh');

      expect(
        resolveWindowsTarget(r'C:\flutter\bin\flutter_tester.exe').availability,
        SelfUpdateAvailability.notPackagedApp,
      );
    });

    test('unsupported platform reports unsupportedPlatform', () {
      final t = resolveSelfUpdateTarget(
        operatingSystem: 'linux',
        executablePath: '/usr/bin/uessh',
      );
      expect(t.availability, SelfUpdateAvailability.unsupportedPlatform);
      expect(t.isSupported, isFalse);
    });
  });

  group('security, checksums, and formatting helpers', () {
    test('isTrustedDownloadUrl enforces GitHub HTTPS origins', () {
      expect(
        isTrustedDownloadUrl(
          Uri.parse(
            'https://github.com/ueeedev/uessh/releases/download/v0.2.1/uessh-0.2.1-macos.dmg',
          ),
        ),
        isTrue,
      );
      expect(
        isTrustedDownloadUrl(
          Uri.parse(
            'https://api.github.com/repos/ueeedev/uessh/releases/tags/v0.2.1',
          ),
        ),
        isTrue,
      );
      expect(
        isTrustedDownloadUrl(
          Uri.parse(
            'https://objects.githubusercontent.com/github-production-release-asset/123',
          ),
        ),
        isTrue,
      );
      expect(
        isTrustedDownloadUrl(
          Uri.parse(
            'http://github.com/ueeedev/uessh/releases/download/v0.2.1/a.dmg',
          ),
        ),
        isFalse,
      );
      expect(
        isTrustedDownloadUrl(
          Uri.parse('https://github.com/other/repo/releases/download/v1/a.dmg'),
        ),
        isFalse,
      );
      expect(
        isTrustedDownloadUrl(Uri.parse('https://evil.example/a.dmg')),
        isFalse,
      );
      expect(
        isTrustedDownloadUrl(
          Uri.parse('https://evilgithubusercontent.com/a.dmg'),
        ),
        isFalse,
      );
      expect(
        isTrustedDownloadUrl(
          Uri.parse('https://user:pass@github.com/ueeedev/uessh/a.dmg'),
        ),
        isFalse,
      );
    });

    test('parseSha256Sums and parseGitHubDigest parse digests accurately', () {
      const hashMac =
          'a948904f2f0f479b8f8197694b30184b0d2ed1c1cd2a1ec0fb85d299a192a447';
      const hashWin =
          '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
      const sums =
          '''
$hashMac  uessh-0.2.2-macos.dmg
$hashWin *dist/uessh-0.2.2-windows-x64-portable.zip
''';
      expect(parseSha256Sums(sums, 'uessh-0.2.2-macos.dmg'), hashMac);
      expect(
        parseSha256Sums(sums, 'uessh-0.2.2-windows-x64-portable.zip'),
        hashWin,
      );
      expect(parseSha256Sums(sums, 'missing.dmg'), isNull);

      expect(parseGitHubDigest('sha256:${hashMac.toUpperCase()}'), hashMac);
      expect(parseGitHubDigest('md5:deadbeef'), isNull);
      expect(parseGitHubDigest(null), isNull);
    });

    test('parseReleaseAssetsJson picks platform asset and SHA256SUMS.txt', () {
      const digest =
          'a948904f2f0f479b8f8197694b30184b0d2ed1c1cd2a1ec0fb85d299a192a447';
      final json = <String, Object?>{
        'tag_name': 'v0.2.2',
        'assets': [
          {
            'name': 'uessh-0.2.2-macos.dmg',
            'size': 25000000,
            'digest': 'sha256:$digest',
            'browser_download_url': 'https://github.com/ueeedev/uessh/releases/download/v0.2.2/uessh-0.2.2-macos.dmg',
          },
          {
            'name': 'uessh-0.2.2-windows-x64-portable.zip',
            'size': 18000000,
            'browser_download_url': 'https://github.com/ueeedev/uessh/releases/download/v0.2.2/uessh-0.2.2-windows-x64-portable.zip',
          },
          {
            'name': 'SHA256SUMS.txt',
            'browser_download_url': 'https://github.com/ueeedev/uessh/releases/download/v0.2.2/SHA256SUMS.txt',
          },
        ],
      };

      final mac = parseReleaseAssetsJson(
        json,
        version: '0.2.2',
        operatingSystem: 'macos',
      );
      expect(mac.asset?.name, 'uessh-0.2.2-macos.dmg');
      expect(mac.asset?.size, 25000000);
      expect(mac.asset?.sha256, digest);
      expect(mac.checksumsUrl?.path, endsWith('/SHA256SUMS.txt'));

      final win = parseReleaseAssetsJson(
        json,
        version: '0.2.2',
        operatingSystem: 'windows',
      );
      expect(win.asset?.name, 'uessh-0.2.2-windows-x64-portable.zip');
      expect(win.asset?.sha256, isNull);
    });

    test('computeFileSha256 streams file hash', () async {
      final dir = Directory.systemTemp.createTempSync('uessh_sha_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final f = File('${dir.path}/sample.txt')
        ..writeAsStringSync('hello world\n');
      expect(
        await computeFileSha256(f),
        'a948904f2f0f479b8f8197694b30184b0d2ed1c1cd2a1ec0fb85d299a192a447',
      );
    });

    test('formatDownloadBytes formats MB, KB, and unknown totals', () {
      expect(
        formatDownloadBytes(5 * 1024 * 1024, 20 * 1024 * 1024),
        '5.0 / 20.0 MB (25%)',
      );
      expect(formatDownloadBytes(256 * 1024, 512 * 1024), '256 / 512 KB (50%)');
      expect(formatDownloadBytes(3 * 1024 * 1024, null), '3.0 MB');
      expect(formatDownloadBytes(64 * 1024, null), '64 KB');
    });
  });

  group('replacement script generation & quoting', () {
    test(
      'shSingleQuote and psSingleQuote handle special characters safely',
      () {
        const tricky = "/Users/O'Reilly/My \$App `1`/中文";
        expect(shSingleQuote(tricky), "'/Users/O'\\''Reilly/My \$App `1`/中文'");
        expect(psSingleQuote(tricky), "'/Users/O''Reilly/My \$App `1`/中文'");
      },
    );

    test('macOS scripts include admin elevation only when requested', () {
      final swap = buildMacOsSwapScript(
        pid: 4242,
        stagedAppPath: '/tmp/work/staged/uessh.app',
        targetAppPath: '/Applications/uessh.app',
      );
      expect(swap, contains('.uessh.app.backup.4242'));
      expect(swap, contains('xattr -dr com.apple.quarantine'));
      expect(swap, contains('Contents/MacOS'));

      final normal = buildMacOsLauncherScript(
        pid: 4242,
        swapScriptPath: '/tmp/work/swap.sh',
        targetAppPath: '/Applications/uessh.app',
        workDir: '/tmp/work',
        useAdmin: false,
      );
      expect(normal, isNot(contains('osascript')));
      expect(normal, contains('/bin/sh "\$SWAP"'));

      final elevated = buildMacOsLauncherScript(
        pid: 4242,
        swapScriptPath: '/tmp/work/swap.sh',
        targetAppPath: '/Applications/uessh.app',
        workDir: '/tmp/work',
        useAdmin: true,
      );
      expect(elevated, contains('osascript'));
      expect(elevated, contains('with administrator privileges'));
    });

    test(
      'Windows scripts preserve Inno uninstaller and write UTF-8 BOM',
      () async {
        final swap = buildWindowsSwapScript(
          extractedDir: r'C:\Temp\extracted',
          targetDir: r'C:\Users\张三\AppData\Local\Programs\uessh',
          backupDir: r'C:\Temp\backup',
        );
        expect(swap, contains('Is-InnoUninstaller'));
        expect(swap, contains(r'unins\d+\.(exe|dat)'));
        expect(swap, contains(r'$copyStarted'));

        final launcher = buildWindowsLauncherScript(
          pid: 9001,
          swapScriptPath: r'C:\Temp\swap.ps1',
          targetDir: r'C:\Program Files\uessh',
          exeName: 'uessh.exe',
          workDir: r'C:\Temp',
          useAdmin: true,
        );
        expect(launcher, contains('-Verb RunAs'));
        expect(launcher, contains('Start-Process -FilePath \$exePath'));

        final dir = Directory.systemTemp.createTempSync('uessh_bom_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final psFile = File('${dir.path}/test.ps1');
        await writeUtf8BomFile(psFile, swap);
        final bytes = psFile.readAsBytesSync();
        expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
        expect(utf8.decode(bytes.sublist(3)), swap);
      },
    );
  });

  group(
    'DefaultAppUpdater real HTTP download, verification & cancellation',
    () {
      test(
        'downloads through redirect, validates SHA-256, and resolves API',
        () async {
          await HttpOverrides.runWithHttpOverrides(() async {
            final payload = List<int>.generate(150 * 1024, (i) => i & 0xFF);
            final tmp = Directory.systemTemp.createTempSync('uessh_http_');
            addTearDown(() => tmp.deleteSync(recursive: true));
            final payloadFile = File('${tmp.path}/expected.bin')
              ..writeAsBytesSync(payload);
            final expectedSha = await computeFileSha256(payloadFile);

            final server = await HttpServer.bind(
              InternetAddress.loopbackIPv4,
              0,
            );
            addTearDown(() => server.close(force: true));
            final base = 'http://127.0.0.1:${server.port}';

            server.listen((req) async {
              switch (req.uri.path) {
                case '/releases/tags/v0.3.0':
                  req.response.headers.contentType = ContentType.json;
                  req.response.write(
                    jsonEncode({
                      'tag_name': 'v0.3.0',
                      'assets': [
                        {
                          'name': 'uessh-0.3.0-macos.dmg',
                          'size': payload.length,
                          'browser_download_url':
                              '$base/download/uessh-0.3.0-macos.dmg',
                        },
                        {
                          'name': 'SHA256SUMS.txt',
                          'browser_download_url':
                              '$base/download/SHA256SUMS.txt',
                        },
                      ],
                    }),
                  );
                  await req.response.close();
                case '/download/SHA256SUMS.txt':
                  req.response.write('$expectedSha  uessh-0.3.0-macos.dmg\n');
                  await req.response.close();
                case '/download/uessh-0.3.0-macos.dmg':
                  req.response.statusCode = HttpStatus.found;
                  req.response.headers.set(
                    HttpHeaders.locationHeader,
                    '$base/cdn/uessh-0.3.0-macos.dmg',
                  );
                  await req.response.close();
                case '/cdn/uessh-0.3.0-macos.dmg':
                  req.response.contentLength = payload.length;
                  req.response.add(payload);
                  await req.response.close();
                case '/evil-redirect':
                  req.response.statusCode = HttpStatus.found;
                  req.response.headers.set(
                    HttpHeaders.locationHeader,
                    'https://evil.example/malware.dmg',
                  );
                  await req.response.close();
                default:
                  req.response.statusCode = HttpStatus.notFound;
                  await req.response.close();
              }
            });

            final updater = DefaultAppUpdater(
              operatingSystem: 'macos',
              executablePath: '/Applications/uessh.app/Contents/MacOS/uessh',
              urlValidator: (u) => u.host == '127.0.0.1',
              releaseApiBase: Uri.parse('$base/releases'),
              tempRoot: tmp,
            );

            final cancelToken = UpdateCancelToken();
            final resolved = await updater.resolveAsset(
              const ReleaseInfo(
                version: '0.3.0',
                url: 'https://github.com/ueeedev/uessh/releases/tag/v0.3.0',
              ),
              cancelToken: cancelToken,
            );
            expect(resolved.name, 'uessh-0.3.0-macos.dmg');
            expect(resolved.sha256, expectedSha);

            final dest = File('${tmp.path}/downloaded.dmg');
            final events = <UpdateProgress>[];
            await updater.downloadAsset(
              resolved,
              destination: dest,
              onProgress: events.add,
              cancelToken: cancelToken,
            );
            expect(dest.readAsBytesSync(), payload);
            expect(await computeFileSha256(dest), expectedSha);
            expect(events.last.receivedBytes, payload.length);
            expect(events.last.fraction, 1.0);

            // Redirect to untrusted host must be blocked.
            await expectLater(
              updater.downloadAsset(
                UpdateAsset(
                  name: 'bad.dmg',
                  downloadUrl: '$base/evil-redirect',
                ),
                destination: File('${tmp.path}/bad.dmg'),
                onProgress: (_) {},
                cancelToken: UpdateCancelToken(),
              ),
              throwsA(
                isA<AppUpdateException>().having(
                  (e) => e.message,
                  'message',
                  contains('untrusted host'),
                ),
              ),
            );
          }, _RealHttpOverrides());
        },
      );

      test(
        'rejects SHA-256 mismatch and deletes temporary directory',
        () async {
          await HttpOverrides.runWithHttpOverrides(() async {
            final tmp = Directory.systemTemp.createTempSync('uessh_badsha_');
            addTearDown(() => tmp.deleteSync(recursive: true));

            final server = await HttpServer.bind(
              InternetAddress.loopbackIPv4,
              0,
            );
            addTearDown(() => server.close(force: true));
            server.listen((req) async {
              final bytes = utf8.encode('corrupted-dmg-bytes');
              req.response.contentLength = bytes.length;
              req.response.add(bytes);
              await req.response.close();
            });

            var quitCalled = false;
            final updater = DefaultAppUpdater(
              operatingSystem: 'macos',
              executablePath: '/Applications/uessh.app/Contents/MacOS/uessh',
              urlValidator: (u) => u.host == '127.0.0.1',
              tempRoot: tmp,
              quitApp: () async => quitCalled = true,
            );

            await expectLater(
              updater.downloadAndInstall(
                ReleaseInfo(
                  version: '0.3.0',
                  url: 'https://github.com/ueeedev/uessh/releases/tag/v0.3.0',
                  asset: UpdateAsset(
                    name: 'uessh-0.3.0-macos.dmg',
                    downloadUrl: 'http://127.0.0.1:${server.port}/pkg.dmg',
                    sha256: '0' * 64,
                  ),
                ),
                onProgress: (_) {},
                cancelToken: UpdateCancelToken(),
              ),
              throwsA(
                isA<AppUpdateException>().having(
                  (e) => e.message,
                  'message',
                  contains('checksum mismatch'),
                ),
              ),
            );
            expect(quitCalled, isFalse);
            expect(tmp.listSync(), isEmpty);
          }, _RealHttpOverrides());
        },
      );

      test(
        'cancelling mid-download throws UpdateCancelledException and cleans up',
        () async {
          await HttpOverrides.runWithHttpOverrides(() async {
            final tmp = Directory.systemTemp.createTempSync('uessh_cancel_');
            addTearDown(() => tmp.deleteSync(recursive: true));

            final server = await HttpServer.bind(
              InternetAddress.loopbackIPv4,
              0,
            );
            addTearDown(() => server.close(force: true));
            final firstChunkSent = Completer<void>();

            server.listen((req) async {
              req.response.contentLength = 10 * 1024 * 1024;
              req.response.add(List<int>.filled(64 * 1024, 1));
              await req.response.flush();
              if (!firstChunkSent.isCompleted) firstChunkSent.complete();
              // Hold stream open until client aborts.
              await Future<void>.delayed(const Duration(seconds: 5));
              try {
                await req.response.close();
              } catch (_) {}
            });

            final updater = DefaultAppUpdater(
              operatingSystem: 'macos',
              executablePath: '/Applications/uessh.app/Contents/MacOS/uessh',
              urlValidator: (u) => u.host == '127.0.0.1',
              tempRoot: tmp,
            );
            final token = UpdateCancelToken();
            final dest = File('${tmp.path}/cancelled.dmg');
            final future = updater.downloadAsset(
              UpdateAsset(
                name: 'uessh-0.3.0-macos.dmg',
                downloadUrl: 'http://127.0.0.1:${server.port}/slow.dmg',
              ),
              destination: dest,
              onProgress: (_) {},
              cancelToken: token,
            );

            await firstChunkSent.future;
            token.cancel();

            await expectLater(future, throwsA(isA<UpdateCancelledException>()));
            expect(dest.existsSync(), isFalse);
            expect(File('${dest.path}.part').existsSync(), isFalse);
          }, _RealHttpOverrides());
        },
      );
    },
  );

  group('macOS end-to-end replacement script', () {
    test(
      'waits for PID, swaps .app atomically, relaunches, and cleans workDir',
      () async {
        final root = Directory.systemTemp.createTempSync('uessh_e2e_swap_');
        addTearDown(() {
          if (root.existsSync()) root.deleteSync(recursive: true);
        });

        final targetApp = Directory('${root.path}/Apps With Space/uessh.app');
        Directory('${targetApp.path}/Contents/MacOS')
            .createSync(recursive: true);
        File('${targetApp.path}/Contents/MacOS/uessh')
            .writeAsStringSync('old-bin');
        File('${targetApp.path}/Contents/Info.plist')
            .writeAsStringSync('old-0.2.1');

        final workDir = Directory('${root.path}/work')..createSync();
        final stagedApp = Directory('${workDir.path}/staged/uessh.app');
        Directory('${stagedApp.path}/Contents/MacOS')
            .createSync(recursive: true);
        File('${stagedApp.path}/Contents/MacOS/uessh')
            .writeAsStringSync('new-bin');
        File('${stagedApp.path}/Contents/Info.plist')
            .writeAsStringSync('new-0.2.2');

        final marker = File('${root.path}/launched.txt');
        final fakeOpen = File('${root.path}/fake_open.sh')
          ..writeAsStringSync(
            '#!/bin/sh\nprintf "%s" "\$1" > ${shSingleQuote(marker.path)}\n',
          );
        Process.runSync('chmod', ['+x', fakeOpen.path]);

        // Spawn a real short-lived process standing in for the running app PID.
        final dummyApp = await Process.start('/bin/sleep', ['0.4']);

        final swapFile = File('${workDir.path}/swap.sh')
          ..writeAsStringSync(
            buildMacOsSwapScript(
              pid: dummyApp.pid,
              stagedAppPath: stagedApp.path,
              targetAppPath: targetApp.path,
            ),
          );
        final launcherFile = File('${workDir.path}/launch.sh')
          ..writeAsStringSync(
            buildMacOsLauncherScript(
              pid: dummyApp.pid,
              swapScriptPath: swapFile.path,
              targetAppPath: targetApp.path,
              workDir: workDir.path,
              useAdmin: false,
              openCommand: fakeOpen.path,
            ),
          );
        Process.runSync('chmod', ['+x', swapFile.path, launcherFile.path]);

        final result = await Process.run('/bin/sh', [launcherFile.path]);
        expect(result.exitCode, 0, reason: result.stderr.toString());

        expect(
          File('${targetApp.path}/Contents/Info.plist').readAsStringSync(),
          'new-0.2.2',
        );
        expect(
          File('${targetApp.path}/Contents/MacOS/uessh').readAsStringSync(),
          'new-bin',
        );
        expect(marker.existsSync(), isTrue);
        expect(marker.readAsStringSync(), targetApp.path);
        expect(workDir.existsSync(), isFalse);
        // Sibling hidden backup must be removed after swap.
        final siblings = targetApp.parent.listSync();
        expect(siblings.map((e) => e.path), [targetApp.path]);
      },
      skip: !Platform.isMacOS,
    );

    test(
      'rolls back original .app intact if staged bundle is invalid',
      () async {
        final root = Directory.systemTemp.createTempSync('uessh_e2e_rollback_');
        addTearDown(() {
          if (root.existsSync()) root.deleteSync(recursive: true);
        });

        final targetApp = Directory('${root.path}/uessh.app');
        Directory('${targetApp.path}/Contents/MacOS')
            .createSync(recursive: true);
        File('${targetApp.path}/Contents/Info.plist')
            .writeAsStringSync('old-0.2.1');

        // Broken staged bundle: missing Contents/MacOS.
        final brokenStaged = Directory('${root.path}/broken/uessh.app')
          ..createSync(recursive: true);
        File('${brokenStaged.path}/corrupt.txt').writeAsStringSync('bad');

        final swapFile = File('${root.path}/swap.sh')
          ..writeAsStringSync(
            buildMacOsSwapScript(
              pid: 99999,
              stagedAppPath: brokenStaged.path,
              targetAppPath: targetApp.path,
            ),
          );
        Process.runSync('chmod', ['+x', swapFile.path]);

        final result = await Process.run('/bin/sh', [swapFile.path]);
        expect(result.exitCode, isNonZero);
        expect(
          File('${targetApp.path}/Contents/Info.plist').readAsStringSync(),
          'old-0.2.1',
        );
        expect(
          Directory('${targetApp.path}/Contents/MacOS').existsSync(),
          isTrue,
        );
      },
      skip: !Platform.isMacOS,
    );
  });

  // The test app reports version 0.1.1 (see test_helpers).
  late TestEnv env;
  setUp(() => env = TestEnv());
  tearDown(() => env.dispose());

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(overrides: env.overrides, child: const UesshApp()),
    );
    await settleIo(tester);
  }

  Future<void> openSettings(WidgetTester tester) async {
    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    await selectSettingsCategory(tester, SettingsCategory.about);
  }

  Future<AppSettings> saved(WidgetTester tester) async => (await tester
      .runAsync(() => SettingsStore(dataDir: env.dataDir).load()))!;

  final dialog = find.byKey(const ValueKey('update-dialog'));

  group('check for updates link', () {
    setUp(() => env.settings = env.settings.copyWith(autoCheckUpdates: false));

    testWidgets('sits under the version; new version offers in-place update', (
      tester,
    ) async {
      env.updates.version = '0.2.0';
      await pumpApp(tester);
      await openSettings(tester);
      final version = tester.getRect(find.byKey(const ValueKey('app-version')));
      final link = tester.getRect(find.byKey(const ValueKey('check-updates')));
      expect(link.top, greaterThanOrEqualTo(version.bottom));
      expect(find.text('检查更新'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('check-updates')));
      await settleIo(tester);
      expect(dialog, findsOneWidget);
      expect(find.text('发现新版本 v0.2.0'), findsOneWidget);
      expect(find.textContaining('当前版本 v0.1.1'), findsOneWidget);
      expect(find.text('下次再说～'), findsOneWidget);
      expect(find.text('立即更新'), findsOneWidget);
      expect(find.text('前往下载页'), findsOneWidget);
      expect(find.text('忽略此版本'), findsOneWidget);

      await tester.tap(find.text('下次再说～'));
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect((await saved(tester)).ignoredUpdateVersion, isNull);
    });

    testWidgets('in-place update displays progress phases and completes', (
      tester,
    ) async {
      env.updates.version = '0.2.0';
      final step1 = Completer<void>();
      final step2 = Completer<void>();
      final finish = Completer<void>();
      env.updater.handler = (release, onProgress, cancelToken) async {
        onProgress(
          const UpdateProgress(
            phase: UpdatePhase.downloading,
            receivedBytes: 10 * 1024 * 1024,
            totalBytes: 20 * 1024 * 1024,
          ),
        );
        await step1.future;
        onProgress(const UpdateProgress(phase: UpdatePhase.verifying));
        await step2.future;
        onProgress(const UpdateProgress(phase: UpdatePhase.installing));
        await finish.future;
      };

      await pumpApp(tester);
      await openSettings(tester);
      await tester.tap(find.byKey(const ValueKey('check-updates')));
      await settleIo(tester);

      await tester.tap(find.byKey(const ValueKey('update-install')));
      await tester.pump();
      expect(find.text('正在下载更新… 10.0 / 20.0 MB (50%)'), findsOneWidget);
      final bar = tester.widget<LinearProgressIndicator>(
        find.byKey(const ValueKey('update-progress-bar')),
      );
      expect(bar.value, closeTo(0.5, 0.001));
      expect(
        tester
            .widget<TextButton>(find.byKey(const ValueKey('update-cancel')))
            .onPressed,
        isNotNull,
      );

      step1.complete();
      await tester.pump();
      expect(find.text('正在校验安装包完整性…'), findsOneWidget);

      step2.complete();
      await tester.pump();
      expect(find.text('正在替换应用并重启…'), findsOneWidget);
      // Cancel is disabled once installing starts.
      expect(
        tester
            .widget<TextButton>(find.byKey(const ValueKey('update-cancel')))
            .onPressed,
        isNull,
      );

      finish.complete();
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(env.updater.installed.map((r) => r.version), ['0.2.0']);
    });

    testWidgets('cancelling in-place update returns to idle state', (
      tester,
    ) async {
      env.updates.version = '0.2.0';
      env.updater.handler = (release, onProgress, cancelToken) async {
        final gate = Completer<void>();
        cancelToken.onCancel(() {
          if (!gate.isCompleted) gate.complete();
        });
        onProgress(
          const UpdateProgress(
            phase: UpdatePhase.downloading,
            receivedBytes: 2 * 1024 * 1024,
            totalBytes: 10 * 1024 * 1024,
          ),
        );
        await gate.future;
        throw const UpdateCancelledException();
      };

      await pumpApp(tester);
      await openSettings(tester);
      await tester.tap(find.byKey(const ValueKey('check-updates')));
      await settleIo(tester);

      await tester.tap(find.byKey(const ValueKey('update-install')));
      await tester.pump();
      expect(find.byKey(const ValueKey('update-progress-bar')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('update-cancel')));
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
      expect(find.byKey(const ValueKey('update-install')), findsOneWidget);

      await tester.tap(find.text('下次再说～'));
      await tester.pumpAndSettle();
    });

    testWidgets('error shows retry and manual download fallback', (
      tester,
    ) async {
      env.updates.version = '0.2.0';
      var attempts = 0;
      env.updater.handler = (release, onProgress, cancelToken) async {
        attempts++;
        if (attempts == 1) {
          throw const AppUpdateException('checksum mismatch');
        }
      };

      await pumpApp(tester);
      await openSettings(tester);
      await tester.tap(find.byKey(const ValueKey('check-updates')));
      await settleIo(tester);

      await tester.tap(find.byKey(const ValueKey('update-install')));
      await tester.pumpAndSettle();
      expect(find.text('更新失败：checksum mismatch'), findsOneWidget);
      expect(find.byKey(const ValueKey('update-go')), findsOneWidget);
      expect(find.byKey(const ValueKey('update-retry')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('update-retry')));
      await tester.pumpAndSettle();
      expect(attempts, 2);
      expect(dialog, findsNothing);
    });

    testWidgets('read-only DMG mount explains moving to Applications', (
      tester,
    ) async {
      env.updates.version = '0.2.0';
      env.updater.target = const SelfUpdateTarget.unavailable(
        SelfUpdateAvailability.readOnlyVolume,
      );

      await pumpApp(tester);
      await openSettings(tester);
      await tester.tap(find.byKey(const ValueKey('check-updates')));
      await settleIo(tester);

      expect(find.byKey(const ValueKey('update-install')), findsNothing);
      expect(find.byKey(const ValueKey('update-go')), findsOneWidget);
      expect(find.textContaining('只读磁盘映像'), findsOneWidget);

      await tester.tap(find.text('下次再说～'));
      await tester.pumpAndSettle();
    });

    testWidgets('ignore: remembered; the link still shows it', (tester) async {
      env.updates.version = '0.2.0';
      await pumpApp(tester);
      await openSettings(tester);
      await tester.tap(find.byKey(const ValueKey('check-updates')));
      await settleIo(tester);
      await tester.tap(find.byKey(const ValueKey('update-ignore')));
      await settleIo(tester);
      expect((await saved(tester)).ignoredUpdateVersion, '0.2.0');

      // Asked by hand: shown anyway.
      await tester.tap(find.byKey(const ValueKey('check-updates')));
      await settleIo(tester);
      expect(dialog, findsOneWidget);
      await tester.tap(find.text('下次再说～'));
      await tester.pumpAndSettle();
    });

    testWidgets('up to date / offline: says so', (tester) async {
      env.updates.version = '0.1.1';
      await pumpApp(tester);
      await openSettings(tester);
      await tester.tap(find.byKey(const ValueKey('check-updates')));
      await settleIo(tester);
      expect(dialog, findsNothing);
      expect(find.text('已是最新版本（0.1.1）'), findsOneWidget);

      env.updates.fail = true;
      await tester.pump(const Duration(seconds: 5)); // snack bar gone
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('check-updates')));
      await settleIo(tester);
      expect(find.text('检查更新失败，请稍后再试'), findsOneWidget);
    });

    testWidgets('the auto-check switch is saved', (tester) async {
      await pumpApp(tester);
      await tester.tap(find.text('设置').last);
      await tester.pumpAndSettle();
      final toggle = find.byKey(const ValueKey('auto-check-updates'));
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      await tester.tap(toggle);
      await settleIo(tester);
      expect((await saved(tester)).autoCheckUpdates, isTrue);
    });
  });

  group('at startup', () {
    testWidgets('on: a new version pops up by itself', (tester) async {
      env.updates.version = '0.1.2';
      await pumpApp(tester);
      expect(dialog, findsNothing);
      await tester.pump(const Duration(seconds: 3));
      await settleIo(tester);
      expect(dialog, findsOneWidget);
      expect(env.updates.checks, 1);
      await tester.tap(find.text('下次再说～'));
      await tester.pumpAndSettle();
    });

    testWidgets('on, nothing new: silent', (tester) async {
      env.updates.version = '0.1.1';
      await pumpApp(tester);
      await tester.pump(const Duration(seconds: 3));
      await settleIo(tester);
      expect(env.updates.checks, 1);
      expect(dialog, findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('ignored version: silent; a newer one shows again', (
      tester,
    ) async {
      env.settings = env.settings.copyWith(ignoredUpdateVersion: '0.2.0');
      env.updates.version = '0.2.0';
      await pumpApp(tester);
      await tester.pump(const Duration(seconds: 3));
      await settleIo(tester);
      expect(env.updates.checks, 1);
      expect(dialog, findsNothing);
    });

    testWidgets('ignored, then a newer release: shown', (tester) async {
      env.settings = env.settings.copyWith(ignoredUpdateVersion: '0.2.0');
      env.updates.version = '0.2.1';
      await pumpApp(tester);
      await tester.pump(const Duration(seconds: 3));
      await settleIo(tester);
      expect(dialog, findsOneWidget);
      expect(find.text('发现新版本 v0.2.1'), findsOneWidget);
      await tester.tap(find.text('下次再说～'));
      await tester.pumpAndSettle();
    });

    testWidgets('off: no check at all', (tester) async {
      env.settings = env.settings.copyWith(autoCheckUpdates: false);
      env.updates.version = '9.9.9';
      await pumpApp(tester);
      await tester.pump(const Duration(seconds: 5));
      await settleIo(tester);
      expect(env.updates.checks, 0);
      expect(dialog, findsNothing);
    });
  });

  test('settings: update fields round-trip', () {
    final s = const AppSettings().copyWith(
      autoCheckUpdates: false,
      ignoredUpdateVersion: '0.3.0',
    );
    final back = AppSettings.fromJson(s.toJson());
    expect(back.autoCheckUpdates, isFalse);
    expect(back.ignoredUpdateVersion, '0.3.0');
    expect(const AppSettings().autoCheckUpdates, isTrue);
  });
}
