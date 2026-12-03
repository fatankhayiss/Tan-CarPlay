import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../state/carplay_controller.dart';
import '../theme/carplay_theme.dart';
import '../widgets/liquid_glass.dart';

class YouTubeView extends StatefulWidget {
  const YouTubeView({super.key, required this.controller});

  final CarPlayController controller;

  @override
  State<YouTubeView> createState() => _YouTubeViewState();
}

class _YouTubeViewState extends State<YouTubeView> {
  static const String _homeUrl = 'https://m.youtube.com';

  WebViewController? _webController;
  bool _isLoading = true;

  bool get _supportsWebView {
    if (kIsWeb) return false;
    final inTest =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (inTest) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  @override
  void initState() {
    super.initState();
    if (_supportsWebView) {
      _initWebView();
    }
  }

  void _initWebView() {
    final ctrl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0A0B10))
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) setState(() => _isLoading = true);
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _isLoading = false);
          },
        ),
      )
      ..loadRequest(Uri.parse(_homeUrl));

    if (ctrl.platform is AndroidWebViewController) {
      final androidCtrl = ctrl.platform as AndroidWebViewController;
      androidCtrl.setMediaPlaybackRequiresUserGesture(false);
    }

    _webController = ctrl;
  }

  void _loadUrl(String url) {
    _webController?.loadRequest(Uri.parse(url));
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;

    return LiquidGlassSurface(
      quality: c.glassQuality,
      avoidLiveBlur: true,
      borderRadius: 28,
      opacity: 0.72,
      accentGlow: const Color(0xFFFF0033),
      padding: const EdgeInsets.all(10),
      child: Column(
        children: [
          // Slim Liquid Glass YouTube Control Strip
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(11),
                  color: const Color(0xFFFF0033).withValues(alpha: 0.22),
                  border: Border.all(
                    color: const Color(0xFFFF0033).withValues(alpha: 0.55),
                  ),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      CupertinoIcons.play_rectangle_fill,
                      size: 15,
                      color: Color(0xFFFF2D55),
                    ),
                    SizedBox(width: 5),
                    Text(
                      'YouTube',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _YtChip(
                        label: 'Beranda',
                        onTap: () => _loadUrl(_homeUrl),
                      ),
                      _YtChip(
                        label: 'Musik',
                        onTap: () => _loadUrl(
                          'https://m.youtube.com/results?search_query=lagu+nyetir+terbaru',
                        ),
                      ),
                      _YtChip(
                        label: 'Podcast',
                        onTap: () => _loadUrl(
                          'https://m.youtube.com/results?search_query=podcast+indonesia',
                        ),
                      ),
                      _YtChip(
                        label: 'Berita',
                        onTap: () => _loadUrl(
                          'https://m.youtube.com/results?search_query=berita+live+indonesia',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              _YtIconBtn(
                icon: CupertinoIcons.chevron_back,
                onTap: () async {
                  if (await _webController?.canGoBack() ?? false) {
                    _webController?.goBack();
                  }
                },
              ),
              const SizedBox(width: 5),
              _YtIconBtn(
                icon: CupertinoIcons.refresh,
                onTap: () => _webController?.reload(),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Embedded YouTube WebView Stage
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (_webController != null)
                    WebViewWidget(controller: _webController!)
                  else
                    Container(
                      color: const Color(0xFF0D0F16),
                      child: const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              CupertinoIcons.play_rectangle_fill,
                              size: 46,
                              color: Color(0xFFFF2D55),
                            ),
                            SizedBox(height: 10),
                            Text(
                              'YouTube Embedded Player',
                              style: CarPlayText.title,
                            ),
                            SizedBox(height: 4),
                            Text(
                              'Aktif otomatis saat dijalankan di HP Android.',
                              style: CarPlayText.subhead,
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (_isLoading && _webController != null)
                    const Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: LinearProgressIndicator(
                        minHeight: 2.5,
                        color: Color(0xFFFF2D55),
                        backgroundColor: Colors.transparent,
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

class _YtChip extends StatelessWidget {
  const _YtChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GlassMotionButton(
        onTap: onTap,
        borderRadius: 10,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: Colors.white.withValues(alpha: 0.09),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: Text(
            label,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }
}

class _YtIconBtn extends StatelessWidget {
  const _YtIconBtn({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassMotionButton(
      onTap: onTap,
      borderRadius: 10,
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: Colors.white.withValues(alpha: 0.10),
        ),
        child: Icon(icon, size: 15, color: Colors.white),
      ),
    );
  }
}
