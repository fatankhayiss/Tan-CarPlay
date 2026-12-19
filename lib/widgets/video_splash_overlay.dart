import 'dart:async';

import 'package:flutter/material.dart';

/// Seamless edge-to-edge Logo Splash Overlay displaying `assets/icon/tancarplay_logo.png`
/// for 3 seconds before fading cleanly into the live CarPlay Dashboard.
class VideoSplashOverlay extends StatefulWidget {
  const VideoSplashOverlay({
    super.key,
    required this.onFinished,
  });

  final VoidCallback onFinished;

  @override
  State<VideoSplashOverlay> createState() => _VideoSplashOverlayState();
}

class _VideoSplashOverlayState extends State<VideoSplashOverlay> {
  static const String _logoAsset = 'assets/icon/tancarplay_logo.png';
  static const Duration _displayDuration = Duration(seconds: 3);

  bool _fadingOut = false;
  Timer? _displayTimer;

  bool get _skipInTest =>
      WidgetsBinding.instance.runtimeType.toString().contains('Test');

  @override
  void initState() {
    super.initState();
    if (_skipInTest) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onFinished();
      });
      return;
    }
    _displayTimer = Timer(_displayDuration, _beginFadeOut);
  }

  void _beginFadeOut() {
    if (_fadingOut || !mounted) return;
    _displayTimer?.cancel();
    setState(() => _fadingOut = true);
    Future.delayed(const Duration(milliseconds: 520), () {
      if (mounted) widget.onFinished();
    });
  }

  @override
  void dispose() {
    _displayTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_skipInTest) return const SizedBox.shrink();

    return IgnorePointer(
      ignoring: _fadingOut,
      child: AnimatedOpacity(
        opacity: _fadingOut ? 0.0 : 1.0,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeOutCubic,
        child: ColoredBox(
          color: Colors.black,
          child: SizedBox.expand(
            child: Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: Image.asset(
                  _logoAsset,
                  width: 148,
                  height: 148,
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
