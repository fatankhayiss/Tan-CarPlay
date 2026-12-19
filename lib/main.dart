import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'state/carplay_controller.dart';
import 'theme/carplay_theme.dart';
import 'views/apps_settings_view.dart';
import 'views/dashboard_view.dart';
import 'views/media_view.dart';
import 'views/phone_view.dart';
import 'views/whatsapp_view.dart';
import 'views/youtube_view.dart';
import 'widgets/agnes_floating_ai.dart';
import 'widgets/carplay_dock.dart';
import 'widgets/carplay_map_widget.dart';
import 'widgets/liquid_glass.dart';
import 'widgets/video_splash_overlay.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const TanCarPlayApp());
}

class TanCarPlayApp extends StatefulWidget {
  const TanCarPlayApp({super.key});

  @override
  State<TanCarPlayApp> createState() => _TanCarPlayAppState();
}

class _TanCarPlayAppState extends State<TanCarPlayApp>
    with WidgetsBindingObserver {
  static const Duration _reSplashAfterAway = Duration(minutes: 5);

  final CarPlayController _controller = CarPlayController();
  bool _showSplash = true;
  int _splashRunId = 0;
  DateTime? _backgroundedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.init();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _backgroundedAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      _controller.refreshAndroidMediaPermission();

      final leftAt = _backgroundedAt;
      _backgroundedAt = null;
      if (leftAt != null &&
          DateTime.now().difference(leftAt) >= _reSplashAfterAway) {
        setState(() {
          _splashRunId++;
          _showSplash = true;
        });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TanCarPlay — Liquid Glass',
      debugShowCheckedModeBanner: false,
      theme: buildCarPlayTheme(),
      home: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return Stack(
            fit: StackFit.expand,
            children: [
              // Keep _CarPlayShell permanently mounted (zero refresh!) while
              // hiding it offstage during splash so Android SurfaceView never bleeds through.
              Offstage(
                offstage: _showSplash,
                child: _CarPlayShell(
                  key: const ValueKey('carplay-shell'),
                  controller: _controller,
                ),
              ),
              if (_showSplash)
                VideoSplashOverlay(
                  key: ValueKey('video-splash-$_splashRunId'),
                  onFinished: () {
                    if (mounted) setState(() => _showSplash = false);
                  },
                ),
            ],
          );
        },
      ),
    );
  }
}

class _CarPlayShell extends StatelessWidget {
  const _CarPlayShell({super.key, required this.controller});

  final CarPlayController controller;

  @override
  Widget build(BuildContext context) {
    final media = controller.nowPlaying;
    final viewPadding = MediaQuery.viewPaddingOf(context);

    return Scaffold(
      backgroundColor: CarPlayColors.bgBase,
      resizeToAvoidBottomInset: false,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. TRUE EDGE-TO-EDGE Ambient Liquid Mesh Wallpaper (bleeds behind notch & bars!)
          Positioned.fill(
            child: AmbientCarPlayWallpaper(
              primaryAccent: media.primaryColor,
              secondaryAccent: media.secondaryColor,
              preset: controller.wallpaperPreset,
              animate: controller.glassQuality == GlassQuality.liquid,
            ),
          ),

          // 2. Full Edge-to-Edge CarPlay Stage with minimal notch-aware breathing room
          LayoutBuilder(
            builder: (context, constraints) {
              final isLandscape = constraints.maxWidth > constraints.maxHeight;

              // Automatic device-aware camera/notch cutout clearance:
              // Wallpaper bleeds 100% edge-to-edge behind the cutout, while UI clears
              // the exact physical camera notch on any Android phone (Portrait & both Landscape sides).
              final padLeft = isLandscape
                  ? math.max(12.0, viewPadding.left + 6.0)
                  : math.max(10.0, viewPadding.left + 2.0);
              final padRight = isLandscape
                  ? math.max(12.0, viewPadding.right + 6.0)
                  : math.max(10.0, viewPadding.right + 2.0);
              final padTop = isLandscape
                  ? math.max(10.0, viewPadding.top + 4.0)
                  : math.max(14.0, viewPadding.top + 8.0);
              final padBottom = isLandscape
                  ? math.max(10.0, viewPadding.bottom + 4.0)
                  : math.max(10.0, viewPadding.bottom + 4.0);

              final fluidStage = _FluidCarPlayStage(
                controller: controller,
                isLandscape: isLandscape,
              );

              if (isLandscape) {
                return Padding(
                  padding: EdgeInsets.fromLTRB(
                    padLeft,
                    padTop,
                    padRight,
                    padBottom,
                  ),
                  child: Row(
                    children: [
                      RepaintBoundary(
                        child: CarPlayLandscapeDock(controller: controller),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: fluidStage),
                    ],
                  ),
                );
              }

              return Padding(
                padding: EdgeInsets.fromLTRB(
                  padLeft,
                  padTop,
                  padRight,
                  padBottom,
                ),
                child: Column(
                  children: [
                    RepaintBoundary(
                      child: CarPlayPortraitTopBar(controller: controller),
                    ),
                    const SizedBox(height: 10),
                    Expanded(child: fluidStage),
                    const SizedBox(height: 10),
                    RepaintBoundary(
                      child: CarPlayPortraitBottomDock(controller: controller),
                    ),
                  ],
                ),
              );
            },
          ),

          // 3. Live Incoming WhatsApp Apple CarPlay Notification Banner
          if (controller.incomingWhatsAppBanner != null)
            Positioned(
              top: math.max(14.0, viewPadding.top + 8),
              left: 16,
              right: 16,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: _IncomingWhatsAppBanner(
                    controller: controller,
                    item: controller.incomingWhatsAppBanner!,
                  ),
                ),
              ),
            ),

          // 4. Magnetic Edge-Snapping Floating Agnes AI Co-Pilot Orb & Voice
          Positioned.fill(
            child: AgnesFloatingOverlay(controller: controller),
          ),

          // 5. Floating Apple Liquid Glass Toast Pill
          Positioned(
            top: math.max(16.0, viewPadding.top + 6),
            left: 24,
            right: 24,
            child: IgnorePointer(
              child: Center(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 280),
                  switchInCurve: Curves.easeOutBack,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, anim) {
                    return FadeTransition(
                      opacity: anim,
                      child: ScaleTransition(
                        scale: Tween<double>(begin: 0.90, end: 1.0).animate(anim),
                        child: child,
                      ),
                    );
                  },
                  child: controller.toastMessage == null
                      ? const SizedBox.shrink(key: ValueKey('no-toast'))
                      : LiquidGlassSurface(
                          key: ValueKey(controller.toastMessage),
                          quality: controller.glassQuality,
                          avoidLiveBlur: true,
                          borderRadius: 999,
                          opacity: 0.86,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 10,
                          ),
                          child: Text(
                            controller.toastMessage!,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Authentic Apple CarPlay Fluid Morph Stage (Zero-Reload SurfaceView Architecture):
/// - Keeps ONE single persistent MapLibre 3D Vector Map at a FIXED full-stage size
///   so Android's fast OpenGL [SurfaceView] NEVER reallocates or reloads on tab switch!
/// - In Dashboard mode, the side/bottom telemetry & media tray rests cleanly over the
///   right 43% (landscape) or bottom 49% (portrait). Entering Fullscreen Maps smoothly
///   glides that tray out of frame (`440ms easeOutExpo`), uncovering the live 100% map
///   with ZERO flicker and full 60fps panning speed on Galaxy A30!
/// - Media / Phone / Apps glide cleanly over the stage with Apple spring transitions.
class _FluidCarPlayStage extends StatelessWidget {
  const _FluidCarPlayStage({
    required this.controller,
    required this.isLandscape,
  });

  final CarPlayController controller;
  final bool isLandscape;

  static const Duration _morphDuration = Duration(milliseconds: 440);
  static const Curve _morphCurve = Curves.easeOutExpo;

  Widget? _buildOverlayTab() {
    switch (controller.currentTab) {
      case CarPlayTab.media:
        return MediaView(
          key: const ValueKey('overlay-media'),
          controller: controller,
          isLandscape: isLandscape,
        );
      case CarPlayTab.phone:
        return PhoneView(
          key: const ValueKey('overlay-phone'),
          controller: controller,
          isLandscape: isLandscape,
        );
      case CarPlayTab.whatsapp:
        return WhatsAppView(
          key: const ValueKey('overlay-whatsapp'),
          controller: controller,
          isLandscape: isLandscape,
        );
      case CarPlayTab.youtube:
        return YouTubeView(
          key: const ValueKey('overlay-youtube'),
          controller: controller,
        );
      case CarPlayTab.apps:
        return AppsSettingsView(
          key: const ValueKey('overlay-apps'),
          controller: controller,
          isLandscape: isLandscape,
        );
      case CarPlayTab.dashboard:
      case CarPlayTab.maps:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tab = controller.currentTab;
    final isMapsFullscreen = tab == CarPlayTab.maps;
    final isDashboard = tab == CarPlayTab.dashboard;
    final overlayTab = _buildOverlayTab();

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        const gap = 10.0;

        // Visible map portion when in Dashboard split-screen
        final double visibleMapW = isLandscape ? (w - gap) * 0.57 : w;
        final double visibleMapH = isLandscape ? h : (h - gap) * 0.51;

        final double sideWidth = isLandscape ? (w - visibleMapW) : w;
        final double sideHeight = isLandscape ? h : (h - visibleMapH);

        final double sideLeft =
            isLandscape ? (isDashboard ? visibleMapW : w + 28) : 0;
        final double sideTop =
            isLandscape ? 0 : (isDashboard ? visibleMapH : h + 28);

        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            // 1. FIXED-SIZE PERSISTENT 3D MAPLIBRE SURFACEVIEW (NEVER RESIZES / NEVER RELOADS!)
            Positioned.fill(
              child: RepaintBoundary(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: CarPlayMapWidget(
                    controller: controller,
                    isExpanded: isMapsFullscreen,
                    isLandscape: isLandscape,
                    stageWidth: w,
                    stageHeight: h,
                    dashboardVisibleWidth: visibleMapW,
                    dashboardVisibleHeight: visibleMapH,
                  ),
                ),
              ),
            ),

            // 2. SLIDING DASHBOARD TRAY (Speedometer + Weather + Media)
            // Smoothly glides off-screen when switching Dashboard -> Maps!
            AnimatedPositioned(
              duration: _morphDuration,
              curve: _morphCurve,
              left: sideLeft,
              top: sideTop,
              width: sideWidth,
              height: sideHeight,
              child: RepaintBoundary(
                child: TickerMode(
                  enabled: isDashboard,
                  child: IgnorePointer(
                    ignoring: !isDashboard,
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOutCubic,
                      opacity: isDashboard ? 1.0 : 0.0,
                      child: Container(
                        padding: EdgeInsets.only(
                          left: isLandscape ? gap : 0,
                          top: isLandscape ? 0 : gap,
                        ),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: isLandscape
                                ? Alignment.centerLeft
                                : Alignment.topCenter,
                            end: isLandscape
                                ? Alignment.centerRight
                                : Alignment.bottomCenter,
                            colors: const [
                              Color(0xF5070A12),
                              Color(0xFF06080F),
                            ],
                          ),
                        ),
                        child: _HorizontalTabSwipeArea(
                          controller: controller,
                          child: DashboardSidePane(
                            controller: controller,
                            isLandscape: isLandscape,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

            // 3. OVERLAY LAYER: Media / Phone / WhatsApp / YouTube / Apps
            // Supports horizontal swipe between adjacent menus (never interferes with Maps!)
            Positioned.fill(
              child: IgnorePointer(
                ignoring: overlayTab == null,
                child: _HorizontalTabSwipeArea(
                  controller: controller,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 340),
                    reverseDuration: const Duration(milliseconds: 240),
                    switchInCurve: _morphCurve,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, animation) {
                      final dir = controller.tabSlideDirection;
                      final isIncoming =
                          child.key == ValueKey('overlay-bg-${tab.name}');
                      final Offset beginOffset;
                      if (dir != 0) {
                        beginOffset = Offset(
                          isIncoming ? dir * 0.16 : -dir * 0.12,
                          0,
                        );
                      } else {
                        beginOffset = const Offset(0, 0.035);
                      }
                      final scale = Tween<double>(
                        begin: dir != 0 ? 0.98 : 0.94,
                        end: 1.0,
                      ).animate(animation);
                      final slide = Tween<Offset>(
                        begin: beginOffset,
                        end: Offset.zero,
                      ).animate(animation);
                      return FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: slide,
                          child: ScaleTransition(scale: scale, child: child),
                        ),
                      );
                    },
                    child: overlayTab == null
                        ? const SizedBox.shrink(key: ValueKey('overlay-none'))
                        : DecoratedBox(
                            key: ValueKey('overlay-bg-${tab.name}'),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(28),
                              color: const Color(0xF206080F),
                            ),
                            child: overlayTab,
                          ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _HorizontalTabSwipeArea extends StatefulWidget {
  const _HorizontalTabSwipeArea({
    required this.controller,
    required this.child,
  });

  final CarPlayController controller;
  final Widget child;

  @override
  State<_HorizontalTabSwipeArea> createState() =>
      _HorizontalTabSwipeAreaState();
}

class _HorizontalTabSwipeAreaState extends State<_HorizontalTabSwipeArea> {
  double _dragDx = 0;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (_) => _dragDx = 0,
      onHorizontalDragUpdate: (details) {
        _dragDx += details.delta.dx;
      },
      onHorizontalDragCancel: () => _dragDx = 0,
      onHorizontalDragEnd: (details) {
        final vx = details.primaryVelocity ?? 0;
        final dx = _dragDx;
        _dragDx = 0;

        // Require a clear horizontal swipe so vertical scrolls/taps never mis-trigger
        bool switched = false;
        if (vx <= -320 || dx <= -56) {
          switched = widget.controller.swipeToAdjacentTab(toNext: true);
        } else if (vx >= 320 || dx >= 56) {
          switched = widget.controller.swipeToAdjacentTab(toNext: false);
        }
        if (switched) {
          HapticFeedback.selectionClick();
        }
      },
      child: widget.child,
    );
  }
}

class _IncomingWhatsAppBanner extends StatelessWidget {
  const _IncomingWhatsAppBanner({
    required this.controller,
    required this.item,
  });

  final CarPlayController controller;
  final WhatsAppMessageItem item;

  @override
  Widget build(BuildContext context) {
    return LiquidGlassSurface(
      quality: controller.glassQuality,
      avoidLiveBlur: true,
      borderRadius: 22,
      opacity: 0.90,
      accentGlow: const Color(0xFF25D366),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(11),
              gradient: const LinearGradient(
                colors: [Color(0xFF25D366), Color(0xFF128C7E)],
              ),
            ),
            child: const Icon(
              CupertinoIcons.chat_bubble_2_fill,
              size: 18,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: GestureDetector(
              onTap: () {
                controller.dismissWhatsAppBanner();
                controller.switchTab(CarPlayTab.whatsapp);
              },
              behavior: HitTestBehavior.opaque,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    item.sender,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    item.message,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: CarPlayText.subhead,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          GlassMotionButton(
            onTap: () => controller.speakWhatsAppMessage(item),
            borderRadius: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: const Color(0xFF25D366),
              ),
              child: const Icon(
                CupertinoIcons.volume_up,
                size: 15,
                color: Colors.black,
              ),
            ),
          ),
          const SizedBox(width: 6),
          GlassMotionButton(
            onTap: controller.dismissWhatsAppBanner,
            borderRadius: 10,
            child: Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: Colors.white.withValues(alpha: 0.12),
              ),
              child: const Icon(CupertinoIcons.xmark, size: 13),
            ),
          ),
        ],
      ),
    );
  }
}
