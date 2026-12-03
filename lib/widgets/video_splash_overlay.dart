import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

/// Seamless edge-to-edge Video Splash Overlay playing `assets/media/splash_intro.mp4`.
/// - Uses `mixWithOthers: true` so background music (Spotify / YT Music / MP3)
///   is NEVER paused when launching TanCarPlay!
/// - CarPlay Dashboard & 3D Map pre-warm underneath so when the video finishes
///   (or user taps to skip), it cross-fades cleanly straight into the live dashboard.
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
  static const String _videoAsset = 'assets/media/splash_intro.mp4';

  VideoPlayerController? _videoController;
  bool _isReady = false;
  bool _fadingOut = false;
  Timer? _safetyTimer;

  bool get _skipInEnvironment {
    final inTest =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (inTest) return true;
    // video_player has native implementations on Android, iOS, macOS, and Web
    if (kIsWeb) return false;
    return defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS &&
        defaultTargetPlatform != TargetPlatform.macOS;
  }

  @override
  void initState() {
    super.initState();
    if (_skipInEnvironment) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onFinished();
      });
      return;
    }
    _initVideo();
  }

  Future<void> _initVideo() async {
    // Hard safety fallback in case a codec takes too long on an old device
    _safetyTimer = Timer(const Duration(seconds: 10), _beginFadeOut);

    try {
      final ctrl = VideoPlayerController.asset(
        _videoAsset,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      _videoController = ctrl;
      await ctrl.initialize();
      if (!mounted) return;

      await ctrl.setLooping(false);
      await ctrl.setVolume(1.0);
      ctrl.addListener(_onVideoTick);

      setState(() => _isReady = true);
      await ctrl.play();
    } catch (_) {
      _beginFadeOut();
    }
  }

  void _onVideoTick() {
    final ctrl = _videoController;
    if (ctrl == null || _fadingOut) return;
    final val = ctrl.value;
    if (!val.isInitialized) return;

    final dur = val.duration;
    if (dur > Duration.zero &&
        val.position >= dur - const Duration(milliseconds: 120)) {
      _beginFadeOut();
    }
  }

  void _beginFadeOut() {
    if (_fadingOut || !mounted) return;
    _safetyTimer?.cancel();
    setState(() => _fadingOut = true);
    Future.delayed(const Duration(milliseconds: 520), () {
      if (mounted) widget.onFinished();
    });
  }

  @override
  void dispose() {
    _safetyTimer?.cancel();
    _videoController?.removeListener(_onVideoTick);
    _videoController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_skipInEnvironment) return const SizedBox.shrink();

    final ctrl = _videoController;
    final aspectRatio =
        (ctrl != null && ctrl.value.isInitialized && ctrl.value.aspectRatio > 0)
            ? ctrl.value.aspectRatio
            : 16 / 9;

    return IgnorePointer(
      ignoring: _fadingOut,
      child: AnimatedOpacity(
        opacity: _fadingOut ? 0.0 : 1.0,
        duration: const Duration(milliseconds: 480),
        curve: Curves.easeOutCubic,
        child: AnimatedScale(
          scale: _fadingOut ? 1.04 : 1.0,
          duration: const Duration(milliseconds: 480),
          curve: Curves.easeOutCubic,
          child: ColoredBox(
            color: const Color(0xFF000000),
            child: _isReady && ctrl != null
                ? Center(
                    child: AspectRatio(
                      aspectRatio: aspectRatio,
                      child: VideoPlayer(ctrl),
                    ),
                  )
                : const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}
