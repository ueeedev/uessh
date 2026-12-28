import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';

import '../core/app_log.dart';
import '../core/open_url.dart';
import '../features/files/uploads.dart' show UploadSource;
import '../widgets/window_drag_area.dart';
import 'bridge.dart';

/// The only document with access to the desktop bridge is the bundled UI.
/// No HTTP server, network login, or browser extension is involved.
class ArcDesktop extends StatefulWidget {
  const ArcDesktop({super.key, required this.bridge});

  final ArcBridge bridge;

  @override
  State<ArcDesktop> createState() => _ArcDesktopState();
}

enum _LoadFailure { runtime, document }

class _ArcDesktopState extends State<ArcDesktop> {
  static const _asset = 'assets/arc/index.html';
  static const _runtimePage =
      'https://developer.microsoft.com/microsoft-edge/webview2/';
  static final _validMethod = RegExp(r'^[a-zA-Z][a-zA-Z0-9_.-]{0,95}$');
  final _random = Random.secure();

  WebViewEnvironment? _environment;
  InAppWebViewController? _controller;
  Widget? _view;
  bool _hoverPending = false;
  Timer? _watchdog;
  _LoadFailure? _failure;
  Uri? _document;
  String? _canonicalDocument;
  String? _handler;
  bool _attached = false;
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    // In debug the plugin otherwise logs all handler arguments, including
    // text from the password fields.
    PlatformInAppWebViewController.debugLoggingSettings.enabled = false;
    unawaited(_prepare());
  }

  @override
  void didUpdateWidget(ArcDesktop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_attached && oldWidget.bridge != widget.bridge) {
      oldWidget.bridge.detach();
      widget.bridge.attach(_send);
    }
  }

  @override
  void dispose() {
    _attempt++;
    _watchdog?.cancel();
    _disconnect();
    _controller = null;
    unawaited(_environment?.dispose());
    super.dispose();
  }

  void _disconnect() {
    if (_attached) widget.bridge.detach();
    _attached = false;
    final name = _handler;
    _handler = null;
    if (name != null) _controller?.removeJavaScriptHandler(handlerName: name);
  }

  Future<void> _prepare() async {
    final attempt = ++_attempt;
    _watchdog?.cancel();
    _watchdog = Timer(const Duration(seconds: 20), () {
      if (attempt == _attempt) _fail(_LoadFailure.document, 'timeout');
    });
    try {
      if (Platform.isWindows && _environment == null) {
        final available = await WebViewEnvironment.getAvailableVersion();
        if (!mounted || attempt != _attempt) return;
        if (available == null || available.isEmpty) {
          _fail(_LoadFailure.runtime, 'runtime unavailable');
          return;
        }
        // The installation directory may be read-only (Program Files).
        final dir = await getApplicationCacheDirectory();
        final environment = await WebViewEnvironment.create(
          settings: WebViewEnvironmentSettings(
            userDataFolder: '${dir.path}\\WebView2',
          ),
        );
        if (!mounted || attempt != _attempt) {
          await environment.dispose();
          return;
        }
        _environment = environment;
      }

      final bin = File(Platform.resolvedExecutable).parent;
      final document = Platform.isMacOS
          ? bin.parent.uri.resolve(
              'Frameworks/App.framework/Resources/flutter_assets/$_asset',
            )
          : bin.uri.resolve('data/flutter_assets/$_asset');
      final canonical = await File.fromUri(document).resolveSymbolicLinks();
      if (!mounted || attempt != _attempt) return;
      _canonicalDocument = canonical;
      setState(() => _document = document);
    } catch (error) {
      if (!mounted || attempt != _attempt) return;
      _fail(_LoadFailure.document, 'setup (${error.runtimeType})');
    }
  }

  void _fail(_LoadFailure failure, String reason) {
    if (!mounted || _failure != null) return;
    log.warn('desktop', 'WebView failed at $reason');
    _attempt++;
    _watchdog?.cancel();
    _disconnect();
    _controller = null;
    setState(() {
      _view = null;
      _document = null;
      _failure = failure;
    });
  }

  bool _isLocal(Uri? url) {
    if (url == null ||
        url.scheme != 'file' ||
        url.hasQuery ||
        url.hasFragment ||
        url.host.isNotEmpty) {
      return false;
    }
    final expected = _document;
    if (expected == null) return false;
    try {
      final path = url.normalizePath().toFilePath();
      if (Platform.isWindows) {
        return path.toLowerCase() == expected.toFilePath().toLowerCase();
      }
      // WKWebView may resolve the app framework's Resources symlink.
      return path == expected.toFilePath() || path == _canonicalDocument;
    } on UnsupportedError {
      return false;
    }
  }

  // The plugin creates separate controller wrappers for onWebViewCreated
  // and navigation callbacks, both pointing to the same native view.
  bool _current(InAppWebViewController controller) =>
      mounted && identical(controller.platform, _controller?.platform);

  Future<void> _connect(InAppWebViewController controller, WebUri? url) async {
    if (!_current(controller)) return;
    if (!_isLocal(url)) {
      _fail(_LoadFailure.document, 'document validation');
      return;
    }
    if (_handler != null) return;
    // A fresh capability for every document. The 6.1 plugin exposes its
    // low-level dispatcher in subframes, so never use a public handler name.
    final name =
        'uessh_${base64Url.encode(List.generate(24, (_) => _random.nextInt(256)))}';
    _handler = name;
    controller.addJavaScriptHandler(
      handlerName: name,
      callback: (args) async {
        if (name != _handler ||
            !_attached ||
            args.length != 2 ||
            args.first is! String ||
            args.last is! Map ||
            !_validMethod.hasMatch(args.first as String)) {
          return {'error': 'Invalid desktop request'};
        }
        try {
          final value = await widget.bridge.handle(
            args.first as String,
            Map<String, dynamic>.from(args.last as Map),
          );
          if (name != _handler) return null;
          return {'value': value};
        } catch (error) {
          // Handled errors are data. Do not send stack traces, log arguments
          // or let native callbacks interpolate raw error text into scripts.
          final description = switch (error) {
            ArgumentError e => e.message ?? 'Invalid request',
            StateError e => e.message,
            FormatException e => e.message,
            Error _ => 'Desktop request failed',
            _ => error.toString(),
          };
          return {'error': description.toString()};
        }
      },
    );
    try {
      // WKWebView can report didFinish while the inline ES module is still
      // pending. Wait for the document's load event, bounded by _watchdog.
      final result = await controller.callAsyncJavaScript(
        arguments: {'expectedUrl': url.toString(), 'handlerName': name},
        functionBody: r'''
          if (document.readyState !== 'complete') {
            await new Promise(resolve => window.addEventListener('load', resolve, {once: true}));
          }
          if (window !== window.top || location.href !== new URL(expectedUrl).href) return 'document';
          if (typeof window.uesshReceive !== 'function') return 'receiver';
          if (typeof window.flutter_inappwebview?.callHandler !== 'function') return 'dispatcher';
          const call = window.flutter_inappwebview.callHandler;
          Object.defineProperty(window, 'uesshCall', {
            value: async (method, args = {}) => {
              const result = await call(handlerName, method, args);
              if (!result || result.error) throw new Error(result?.error || 'Disconnected');
              return result.value;
            }
          });
          return 'ready';
        ''',
      );
      if (!mounted || name != _handler) return;
      if (result?.value != 'ready') {
        // Never log raw JavaScript errors or values from the page.
        final reason = switch (result?.value) {
          'document' => 'document validation',
          'receiver' => 'UI initialization',
          'dispatcher' => 'native dispatcher',
          _ => 'bridge initialization',
        };
        _fail(_LoadFailure.document, reason);
        return;
      }
      _attached = true;
      widget.bridge.attach(_send);
      await controller.evaluateJavascript(
        source: "window.dispatchEvent(new Event('uessh-ready'))",
      );
      if (name == _handler) {
        _watchdog?.cancel();
        log.info('desktop', 'UI bridge ready');
      }
    } catch (error) {
      if (name == _handler) {
        _fail(_LoadFailure.document, 'bridge setup (${error.runtimeType})');
      }
    }
  }

  void _send(Map<String, dynamic> message) {
    final controller = _controller;
    if (!_attached || controller == null) return;
    // JSON.parse keeps untrusted terminal and file content strictly data.
    final payload = jsonEncode(jsonEncode(message));
    unawaited(
      controller
          .evaluateJavascript(
            source:
                "if (location.protocol === 'file:' && window.uesshCall) "
                "{window.uesshReceive(JSON.parse($payload));} void 0;",
          )
          .then<void>(
            (_) {},
            onError: (Object error) {
              if (_current(controller)) {
                _fail(_LoadFailure.document, 'state delivery');
              }
            },
          ),
    );
  }

  // WebView2 is a Flutter texture, so Explorer drops arrive on the Flutter
  // surface. Finder can likewise be intercepted by the native drop overlay.
  // Send only normalized coordinates across the bridge, never the sources.
  Future<void> _drag(
    String phase,
    Offset point, [
    List<DropItem>? files,
  ]) async {
    final controller = _controller;
    final handler = _handler;
    final bridge = widget.bridge;
    if (!_attached || controller == null || handler == null) return;
    if (phase != 'leave' && !bridge.acceptsFileDrop) return;
    final size = context.size;
    if (size == null || size.isEmpty) return;
    final x = point.dx / size.width;
    final y = point.dy / size.height;
    if (!x.isFinite || !y.isFinite) return;
    final moving = phase == 'move';
    if (moving && _hoverPending) return;
    if (moving) _hoverPending = true;
    try {
      final hit = await controller.evaluateJavascript(
        source: "window.uesshDropTarget?.('$phase', $x, $y)",
      );
      if (files == null ||
          files.isEmpty ||
          hit is! Map ||
          hit['id'] is! String ||
          hit['terminal'] is! bool ||
          !_current(controller) ||
          handler != _handler ||
          bridge != widget.bridge) {
        return;
      }
      await bridge.nativeFileDrop(
        hit['id'] as String,
        [
          for (final file in files)
            if (file.path.isNotEmpty)
              UploadSource(file.path, bookmark: file.extraAppleBookmark),
        ],
        terminal: hit['terminal'] as bool,
        folder: hit['path'] as String?,
      );
    } catch (error) {
      if (files != null && _current(controller) && handler == _handler) {
        log.warn('desktop', 'File drop failed (${error.runtimeType})');
        _send({'type': 'drop-error'});
      }
    } finally {
      if (moving) _hoverPending = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final document = _document;
    if (document == null) {
      return WindowCaptionOverlay(
        child: WindowDragArea(
          child: _failure != null
              ? _recovery(context)
              : const Center(child: CircularProgressIndicator.adaptive()),
        ),
      );
    }
    final attempt = _attempt;
    // Preserve the platform widget across theme and language changes.
    return _view ??= DropTarget(
      onDragEntered: (e) => unawaited(_drag('move', e.localPosition)),
      onDragUpdated: (e) => unawaited(_drag('move', e.localPosition)),
      onDragExited: (e) => unawaited(_drag('leave', e.localPosition)),
      onDragDone: (e) {
        if (e.files.isNotEmpty) {
          unawaited(_drag('drop', e.localPosition, e.files));
        }
      },
      child: _webView(document, attempt),
    );
  }

  InAppWebView _webView(Uri document, int attempt) {
    return InAppWebView(
      key: ValueKey(attempt),
      webViewEnvironment: _environment,
      // A file URI avoids WebView2's 2 MB string limit. On macOS the plugin
      // only passes allowingReadAccessTo to WKWebView with an explicit URL.
      initialUrlRequest: URLRequest(url: WebUri.uri(document)),
      initialSettings: InAppWebViewSettings(
        allowingReadAccessTo: Platform.isMacOS ? WebUri.uri(document) : null,
        useShouldOverrideUrlLoading: true,
        javaScriptCanOpenWindowsAutomatically: false,
        allowFileAccessFromFileURLs: false,
        allowUniversalAccessFromFileURLs: false,
        allowsBackForwardNavigationGestures: false,
        allowsLinkPreview: false,
        isInspectable: false,
        incognito: true,
        disableDefaultErrorPage: true,
        supportZoom: false,
        cacheEnabled: false,
      ),
      shouldOverrideUrlLoading: (controller, action) async =>
          attempt == _attempt &&
              action.isForMainFrame &&
              _isLocal(action.request.url)
          ? NavigationActionPolicy.ALLOW
          : NavigationActionPolicy.CANCEL,
      onPermissionRequest: (_, request) async => PermissionResponse(
        resources: request.resources,
        action: PermissionResponseAction.DENY,
      ),
      onCreateWindow: (_, _) async => false,
      onWebViewCreated: (controller) {
        if (mounted && attempt == _attempt) _controller = controller;
      },
      onLoadStart: (controller, url) {
        if (_current(controller)) _disconnect();
      },
      onLoadStop: _connect,
      onReceivedError: (controller, request, error) {
        if (_current(controller) && request.isForMainFrame == true) {
          _fail(_LoadFailure.document, 'navigation (${error.type})');
        }
      },
      onWebContentProcessDidTerminate: (controller) {
        if (_current(controller)) {
          _fail(_LoadFailure.document, 'web content process terminated');
        }
      },
    );
  }

  Widget _recovery(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final missing = _failure == _LoadFailure.runtime;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset('assets/branding/app_icon.png', width: 64, height: 64),
          const SizedBox(height: 20),
          Text(
            missing
                ? (zh
                      ? '请安装 Microsoft Edge WebView2 运行时'
                      : 'Microsoft Edge WebView2 Runtime is required')
                : (zh ? '无法载入 UESSH 界面' : 'Could not load the UESSH interface'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            children: [
              if (missing)
                OutlinedButton(
                  onPressed: () => openInBrowser(_runtimePage),
                  child: Text(zh ? '前往微软下载' : 'Download from Microsoft'),
                ),
              FilledButton(
                onPressed: () {
                  setState(() => _failure = null);
                  unawaited(_prepare());
                },
                child: Text(zh ? '重试' : 'Retry'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
