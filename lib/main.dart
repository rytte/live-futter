import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Flutter Live2D Demo',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
      ),
      home: const Live2dHomePage(),
    );
  }
}

class Live2dHomePage extends StatefulWidget {
  const Live2dHomePage({super.key});

  @override
  State<Live2dHomePage> createState() => _Live2dHomePageState();
}

class _Live2dHomePageState extends State<Live2dHomePage> {
  final _assetServer = _LocalAssetServer(root: 'assets/live2d');

  WebViewController? _webViewController;
  String? _errorMessage;
  bool _pageLoaded = false;
  bool _modelReady = false;

  bool get _isWebViewSupported {
    return !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS);
  }

  @override
  void initState() {
    super.initState();
    if (_isWebViewSupported) {
      _initWebView();
    } else {
      _errorMessage = '当前平台不支持 WebView Live2D 示例，请在 Android/iOS/macOS 运行。';
    }
  }

  Future<void> _initWebView() async {
    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..addJavaScriptChannel('Live2DLog', onMessageReceived: _handleJsMessage)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (!mounted) {
              return;
            }
            setState(() {
              _pageLoaded = true;
            });
          },
          onWebResourceError: (error) {
            if (!mounted) {
              return;
            }
            setState(() {
              _errorMessage = 'WebView 资源加载失败：${error.description}';
            });
          },
        ),
      );

    try {
      final platformController = controller.platform;
      if (platformController is AndroidWebViewController) {
        await platformController.setAllowFileAccess(true);
      }

      final url = await _assetServer.start();
      await controller.loadRequest(url);
      if (!mounted) {
        return;
      }
      setState(() {
        _webViewController = controller;
      });
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage = '加载 Live2D 页面失败：$e';
      });
    }
  }

  void _handleJsMessage(JavaScriptMessage message) {
    final rawMessage = message.message;
    debugPrint('Live2DLog: $rawMessage');

    if (!mounted) {
      return;
    }

    if (rawMessage == 'READY') {
      setState(() {
        _modelReady = true;
        _errorMessage = null;
      });
      return;
    }

    if (rawMessage.startsWith('ERROR:')) {
      setState(() {
        _errorMessage = rawMessage.replaceFirst('ERROR:', '').trim();
      });
    }
  }

  Future<void> _runJs(String script) async {
    final controller = _webViewController;
    if (controller == null) {
      return;
    }

    try {
      await controller.runJavaScript(script);
    } catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage = '交互执行失败：$e';
      });
    }
  }

  @override
  void dispose() {
    unawaited(_assetServer.stop());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final modelLoading = _pageLoaded && !_modelReady && _errorMessage == null;
    final hasWebView = _webViewController != null;

    return Scaffold(
      appBar: AppBar(title: const Text('Live2D 交互示例')),
      body: Column(
        children: [
          Expanded(
            child: Container(
              color: const Color(0xFFF3FCFA),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (hasWebView)
                    WebViewWidget(controller: _webViewController!),
                  if (!hasWebView && _errorMessage == null)
                    const Center(child: CircularProgressIndicator()),
                  if (modelLoading)
                    const Align(
                      alignment: Alignment.topCenter,
                      child: Padding(
                        padding: EdgeInsets.only(top: 20),
                        child: Chip(label: Text('模型加载中...')),
                      ),
                    ),
                  if (_errorMessage != null)
                    Center(
                      child: Container(
                        margin: const EdgeInsets.all(20),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.red.shade200),
                        ),
                        child: Text(
                          _errorMessage!,
                          style: const TextStyle(color: Colors.black87),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: _modelReady
                          ? () => _runJs(
                              'window.live2dPlayMotion && window.live2dPlayMotion();',
                            )
                          : null,
                      child: const Text('动作'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: _modelReady
                          ? () => _runJs(
                              'window.live2dRandomExpression && window.live2dRandomExpression();',
                            )
                          : null,
                      child: const Text('表情'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _modelReady
                          ? () => _runJs(
                              'window.live2dResetView && window.live2dResetView();',
                            )
                          : null,
                      child: const Text('重置'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LocalAssetServer {
  _LocalAssetServer({required this.root});

  final String root;
  HttpServer? _server;

  Future<Uri> start() async {
    if (_server != null) {
      return Uri.parse(
        'http://${_server!.address.address}:${_server!.port}/index.html',
      );
    }

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    unawaited(
      server.forEach((request) async {
        await _handleRequest(request);
      }),
    );

    return Uri.parse(
      'http://${server.address.address}:${server.port}/index.html',
    );
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    if (server != null) {
      await server.close(force: true);
    }
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final normalizedPath = request.uri.path == '/'
        ? '/index.html'
        : request.uri.path;
    if (normalizedPath.contains('..')) {
      request.response.statusCode = HttpStatus.forbidden;
      await request.response.close();
      return;
    }

    final assetPath = '$root$normalizedPath';
    try {
      final byteData = await rootBundle.load(assetPath);
      final bytes = byteData.buffer.asUint8List(
        byteData.offsetInBytes,
        byteData.lengthInBytes,
      );

      request.response.headers.contentType = _contentType(normalizedPath);
      request.response.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
      request.response.add(bytes);
      await request.response.close();
    } catch (_) {
      request.response.statusCode = HttpStatus.notFound;
      request.response.write('Not Found: $assetPath');
      await request.response.close();
    }
  }

  ContentType _contentType(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.html')) {
      return ContentType('text', 'html', charset: 'utf-8');
    }
    if (lower.endsWith('.js')) {
      return ContentType('application', 'javascript', charset: 'utf-8');
    }
    if (lower.endsWith('.json')) {
      return ContentType('application', 'json', charset: 'utf-8');
    }
    if (lower.endsWith('.png')) {
      return ContentType('image', 'png');
    }
    if (lower.endsWith('.moc3')) {
      return ContentType('application', 'octet-stream');
    }
    if (lower.endsWith('.motion3.json') || lower.endsWith('.exp3.json')) {
      return ContentType('application', 'json', charset: 'utf-8');
    }
    return ContentType('application', 'octet-stream');
  }
}
