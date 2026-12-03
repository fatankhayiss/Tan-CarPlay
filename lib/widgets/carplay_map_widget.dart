import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' as fm;
import 'package:maplibre_gl/maplibre_gl.dart' as ml;

import '../state/carplay_controller.dart';
import '../theme/carplay_theme.dart';
import 'liquid_glass.dart';

/// Persistent, hardware-accelerated MapLibre 3D Vector Map backed by OpenFreeMap
/// (100% free, zero API key, upright vector street labels during rotation,
/// 3D tilt driving view, and 3D buildings).
///
/// Automatically morphs between compact Dashboard HUD and Fullscreen Navigation HUD
/// without destroying or reloading the underlying map surface.
class CarPlayMapWidget extends StatefulWidget {
  const CarPlayMapWidget({
    super.key,
    required this.controller,
    required this.isExpanded,
    required this.isLandscape,
    required this.stageWidth,
    required this.stageHeight,
    required this.dashboardVisibleWidth,
    required this.dashboardVisibleHeight,
  });

  final CarPlayController controller;
  final bool isExpanded;
  final bool isLandscape;
  final double stageWidth;
  final double stageHeight;
  final double dashboardVisibleWidth;
  final double dashboardVisibleHeight;

  @override
  State<CarPlayMapWidget> createState() => _CarPlayMapWidgetState();
}

class _CarPlayMapWidgetState extends State<CarPlayMapWidget> {
  static const String _darkVectorStyle =
      'https://tiles.openfreemap.org/styles/fiord';
  static const String _dayVectorStyle =
      'https://tiles.openfreemap.org/styles/liberty';

  final TextEditingController _searchController = TextEditingController();
  ml.MapLibreMapController? _mlController;
  bool _styleLoaded = false;
  bool _lastDarkMap = true;
  NavigationRouteInfo? _lastRenderedRoute;
  ml.LatLng? _lastPuckPos;
  double _lastHeading = -999;
  bool _lastTilt3D = true;
  bool _lastHeadingUp = true;
  ml.Circle? _puckGlowCircle;
  ml.Circle? _puckCoreCircle;
  EdgeInsets? _lastAppliedInsets;
  DateTime _lastCameraAnim = DateTime.fromMillisecondsSinceEpoch(0);

  bool get _supportsNativeMapLibre {
    // Use MapLibre native OpenGL vector engine on Android, iOS, and Web.
    // On desktop or headless widget tests, gracefully use FlutterMap fallback.
    if (kIsWeb) return true;
    final inWidgetTest =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (inWidgetTest) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  @override
  void initState() {
    super.initState();
    _lastDarkMap = widget.controller.darkMap;
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant CarPlayMapWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final layoutChanged = oldWidget.isExpanded != widget.isExpanded ||
        oldWidget.isLandscape != widget.isLandscape ||
        (oldWidget.stageWidth - widget.stageWidth).abs() > 2 ||
        (oldWidget.stageHeight - widget.stageHeight).abs() > 2;
    if (layoutChanged && _styleLoaded) {
      _syncInsetsAndRecenter();
    }
  }

  Future<void> _syncInsetsAndRecenter() async {
    // Apply new viewport insets FIRST so MapLibre registers the new vanishing point,
    // then animateCamera glides smoothly to the exact center of the visible area!
    await _applyContentInsets(animated: false);
    if (!mounted) return;
    if (widget.controller.autoFollowGps) {
      await _animateCameraToPosition(force: true);
    }
  }

  EdgeInsets _computeCameraInsets() {
    if (widget.isExpanded) {
      // Fullscreen Maps: center cleanly between top search/POI chips and bottom banner
      return const EdgeInsets.only(top: 82, bottom: 76);
    }
    if (widget.isLandscape) {
      // Landscape Dashboard: shift map vanishing point to dead-center of visible left 57% card
      final coveredRight =
          (widget.stageWidth - widget.dashboardVisibleWidth).clamp(0.0, 2000.0);
      return EdgeInsets.only(top: 52, right: coveredRight);
    }
    // Portrait Dashboard: shift map vanishing point to dead-center of visible top 51% card
    final coveredBottom =
        (widget.stageHeight - widget.dashboardVisibleHeight).clamp(0.0, 2000.0);
    return EdgeInsets.only(top: 52, bottom: coveredBottom);
  }

  Future<void> _applyContentInsets({required bool animated}) async {
    final map = _mlController;
    if (map == null || !_styleLoaded) return;
    final insets = _computeCameraInsets();
    if (_lastAppliedInsets == insets) return;
    _lastAppliedInsets = insets;
    try {
      await map.updateContentInsets(insets, animated);
    } catch (_) {}
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _searchController.dispose();
    super.dispose();
  }

  ml.LatLng get _mlPos => ml.LatLng(
        widget.controller.currentPosition.latitude,
        widget.controller.currentPosition.longitude,
      );

  void _onControllerChanged() {
    final map = _mlController;
    if (map == null || !_styleLoaded) return;

    final c = widget.controller;

    // 1. Switch vector style seamlessly on Day/Night toggle
    if (_lastDarkMap != c.darkMap) {
      _lastDarkMap = c.darkMap;
      _styleLoaded = false;
      _puckGlowCircle = null;
      _puckCoreCircle = null;
      _lastPuckPos = null;
      _lastRenderedRoute = null;
      map.setStyle(c.darkMap ? _darkVectorStyle : _dayVectorStyle);
      return;
    }

    // 2. Sync OSRM driving route polyline & destination pin only when changed
    if (_lastRenderedRoute != c.activeRoute) {
      _syncRouteAnnotations();
    }

    // 3. Only push native platform-channel map updates when GPS/heading/mode actually changed
    final pos = _mlPos;
    final posChanged = _lastPuckPos == null ||
        (_lastPuckPos!.latitude - pos.latitude).abs() > 0.00001 ||
        (_lastPuckPos!.longitude - pos.longitude).abs() > 0.00001;
    final cameraModeChanged =
        _lastTilt3D != c.tilt3D || _lastHeadingUp != c.headingUp;
    final headingChanged = (_lastHeading - c.headingDeg).abs() > 2.0;

    if (posChanged) {
      _lastPuckPos = pos;
      _updatePuckPosition();
    }

    // 4. Smoothly follow vehicle ONLY when autoFollow is active & something changed
    if (c.autoFollowGps && (posChanged || headingChanged || cameraModeChanged)) {
      _lastHeading = c.headingDeg;
      _lastTilt3D = c.tilt3D;
      _lastHeadingUp = c.headingUp;
      _animateCameraToPosition(force: cameraModeChanged);
    }
  }

  Future<void> _onStyleLoaded() async {
    _styleLoaded = true;
    _puckGlowCircle = null;
    _puckCoreCircle = null;
    _lastRenderedRoute = null;
    _lastAppliedInsets = null;
    await _applyContentInsets(animated: false);
    await _syncRouteAnnotations();
    await _updatePuckPosition();
    await _animateCameraToPosition(force: true);
  }

  Future<void> _updatePuckPosition() async {
    final map = _mlController;
    if (map == null || !_styleLoaded) return;
    final pos = _mlPos;
    try {
      if (_puckGlowCircle == null || _puckCoreCircle == null) {
        _puckGlowCircle = await map.addCircle(
          ml.CircleOptions(
            geometry: pos,
            circleRadius: 18,
            circleColor: '#0A84FF',
            circleOpacity: 0.24,
            circleStrokeWidth: 1.5,
            circleStrokeColor: '#64D2FF',
            circleStrokeOpacity: 0.55,
          ),
        );
        _puckCoreCircle = await map.addCircle(
          ml.CircleOptions(
            geometry: pos,
            circleRadius: 8.5,
            circleColor: '#0A84FF',
            circleOpacity: 1.0,
            circleStrokeWidth: 3.2,
            circleStrokeColor: '#FFFFFF',
            circleStrokeOpacity: 1.0,
          ),
        );
      } else {
        await map.updateCircle(
          _puckGlowCircle!,
          ml.CircleOptions(geometry: pos),
        );
        await map.updateCircle(
          _puckCoreCircle!,
          ml.CircleOptions(geometry: pos),
        );
      }
    } catch (_) {}
  }

  Future<void> _syncRouteAnnotations() async {
    final map = _mlController;
    if (map == null || !_styleLoaded) return;

    final route = widget.controller.activeRoute;
    _lastRenderedRoute = route;

    try {
      await map.clearLines();
      if (route == null) return;

      final mlPoints = route.polyline
          .map((p) => ml.LatLng(p.latitude, p.longitude))
          .toList();

      // Soft Apple Maps outer route glow
      await map.addLine(
        ml.LineOptions(
          geometry: mlPoints,
          lineColor: '#0A84FF',
          lineWidth: 13.0,
          lineOpacity: 0.32,
          lineJoin: 'round',
        ),
      );

      // Crisp inner vector route line
      await map.addLine(
        ml.LineOptions(
          geometry: mlPoints,
          lineColor: '#38BDF8',
          lineWidth: 6.0,
          lineOpacity: 0.96,
          lineJoin: 'round',
        ),
      );

      // Destination pin marker
      await map.addCircle(
        ml.CircleOptions(
          geometry: ml.LatLng(
            route.destinationPoint.latitude,
            route.destinationPoint.longitude,
          ),
          circleRadius: 10.0,
          circleColor: '#FF453A',
          circleStrokeWidth: 3.0,
          circleStrokeColor: '#FFFFFF',
        ),
      );
    } catch (_) {}
  }

  Future<void> _animateCameraToPosition({bool force = false}) async {
    final map = _mlController;
    if (map == null || !_styleLoaded) return;

    final now = DateTime.now();
    if (!force && now.difference(_lastCameraAnim).inMilliseconds < 500) {
      return;
    }
    _lastCameraAnim = now;

    final c = widget.controller;
    final targetZoom = widget.isExpanded
        ? (c.tilt3D ? 16.6 : 16.0)
        : (c.tilt3D ? 16.0 : 15.4);
    final targetTilt = c.tilt3D ? 50.0 : 0.0;
    final targetBearing = c.headingUp ? c.headingDeg : 0.0;

    try {
      await map.animateCamera(
        ml.CameraUpdate.newCameraPosition(
          ml.CameraPosition(
            target: _mlPos,
            zoom: targetZoom,
            tilt: targetTilt,
            bearing: targetBearing,
          ),
        ),
        duration: Duration(milliseconds: force ? 520 : 850),
      );
    } catch (_) {}
  }

  void _recenterNow() {
    widget.controller.setAutoFollow(true);
    _animateCameraToPosition(force: true);
  }

  void _submitSearch([String? preset]) {
    final query = (preset ?? _searchController.text).trim();
    if (query.isEmpty) return;
    _searchController.text = query;
    FocusScope.of(context).unfocus();
    widget.controller.searchAndRoute(query);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final route = c.activeRoute;
    final expanded = widget.isExpanded;

    return Stack(
      children: [
        // 1. Hardware-Accelerated 3D Vector MapLibre Canvas (persistent across morph!)
        Positioned.fill(
          child: RepaintBoundary(
            child: _supportsNativeMapLibre
                ? ml.MapLibreMap(
                    styleString: c.darkMap ? _darkVectorStyle : _dayVectorStyle,
                    initialCameraPosition: ml.CameraPosition(
                      target: _mlPos,
                      zoom: 16.0,
                      tilt: c.tilt3D ? 50.0 : 0.0,
                      bearing: c.headingUp ? c.headingDeg : 0.0,
                    ),
                    // SurfaceView is the fastest direct hardware OpenGL path on Android 11
                    // Mali-G71 GPUs (avoids slow TextureView ImageReader copies while panning!)
                    androidView: const ml.AndroidMapView(
                      surface: ml.AndroidMapSurface.surfaceView,
                      composition: ml.AndroidComposition.flutter,
                    ),
                    foregroundLoadColor: c.darkMap
                        ? const Color(0xFF141B29)
                        : const Color(0xFFE7EEF6),
                    compassEnabled: false,
                    attributionEnabled: false,
                    logoEnabled: false,
                    rotateGesturesEnabled: true,
                    tiltGesturesEnabled: true,
                    onMapCreated: (ctrl) {
                      _mlController = ctrl;
                    },
                    onStyleLoadedCallback: _onStyleLoaded,
                    onCameraMoveStarted: (reason) {
                      if (reason == ml.CameraMoveReason.gesture &&
                          c.autoFollowGps) {
                        c.setAutoFollow(false, silent: true);
                      }
                    },
                  )
                : _FallbackRasterMap(controller: c),
          ),
        ),

        // Subtle top vignette for crisp glass HUD legibility
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 68,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: c.darkMap ? 0.50 : 0.24),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
        ),

        // 2. COMPACT DASHBOARD HUD (positioned cleanly inside the visible map slice!)
        Positioned(
          top: 12,
          left: 12,
          width: (widget.dashboardVisibleWidth - 24).clamp(120.0, 2000.0),
          child: IgnorePointer(
            ignoring: expanded,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              opacity: expanded ? 0.0 : 1.0,
              child: AnimatedSlide(
                duration: const Duration(milliseconds: 340),
                curve: Curves.easeOutCubic,
                offset: expanded ? const Offset(0, -0.25) : Offset.zero,
                child: GlassMotionButton(
                  onTap: () => c.switchTab(CarPlayTab.maps),
                  borderRadius: 18,
                  child: LiquidGlassSurface(
                    quality: c.glassQuality,
                    avoidLiveBlur: true,
                    borderRadius: 18,
                    opacity: 0.72,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            color: route != null
                                ? CarPlayColors.systemGreen
                                : CarPlayColors.systemBlue,
                          ),
                          child: Icon(
                            route != null
                                ? CupertinoIcons.arrow_turn_up_right
                                : CupertinoIcons.search,
                            size: 16,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                route != null
                                    ? route.nextInstruction
                                    : 'Cari tujuan navigasi...',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                              Text(
                                route != null
                                    ? '${route.durationMin} mnt • ${route.distanceKm.toStringAsFixed(1)} km • ${route.destinationName}'
                                    : 'Vector 3D • Arah ${c.compassLabel} • Ketuk perbesar',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: route != null
                                      ? CarPlayColors.systemMint
                                      : Colors.white70,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          CupertinoIcons.arrow_up_left_arrow_down_right,
                          size: 14,
                          color: Colors.white60,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),

        // Compact Dashboard Bottom-Right Quick Controls (aligned to visible map slice!)
        Positioned(
          top: (widget.dashboardVisibleHeight - 54).clamp(64.0, 2000.0),
          left: (widget.dashboardVisibleWidth - 156).clamp(12.0, 2000.0),
          child: IgnorePointer(
            ignoring: expanded,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 240),
              opacity: expanded ? 0.0 : 1.0,
              child: Row(
                children: [
                  _FloatingGlassIcon(
                    icon: c.autoFollowGps
                        ? CupertinoIcons.location_fill
                        : CupertinoIcons.location,
                    active: c.autoFollowGps,
                    quality: c.glassQuality,
                    onTap: _recenterNow,
                  ),
                  const SizedBox(width: 8),
                  _FloatingGlassText(
                    label: c.tilt3D ? '3D' : '2D',
                    active: c.tilt3D,
                    quality: c.glassQuality,
                    onTap: () {
                      c.toggleTilt3D();
                      _animateCameraToPosition(force: true);
                    },
                  ),
                  const SizedBox(width: 8),
                  _FloatingGlassIcon(
                    icon: c.darkMap
                        ? CupertinoIcons.moon_stars_fill
                        : CupertinoIcons.sun_max_fill,
                    active: false,
                    iconColor: c.darkMap
                        ? CarPlayColors.systemCyan
                        : CarPlayColors.systemYellow,
                    quality: c.glassQuality,
                    onTap: c.toggleDarkMap,
                  ),
                ],
              ),
            ),
          ),
        ),

        // 3. EXPANDED FULLSCREEN NAVIGATION HUD (glides smoothly into place!)
        Positioned(
          top: 14,
          left: 14,
          right: 14,
          child: IgnorePointer(
            ignoring: !expanded,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutCubic,
              opacity: expanded ? 1.0 : 0.0,
              child: AnimatedSlide(
                duration: const Duration(milliseconds: 380),
                curve: Curves.easeOutExpo,
                offset: expanded ? Offset.zero : const Offset(0, -0.22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: LiquidGlassSurface(
                        quality: c.glassQuality,
                        avoidLiveBlur: true,
                        borderRadius: 18,
                        opacity: 0.80,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        child: Row(
                          children: [
                            GlassMotionButton(
                              onTap: () => c.switchTab(CarPlayTab.dashboard),
                              borderRadius: 10,
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  color: Colors.white.withValues(alpha: 0.12),
                                ),
                                child: const Icon(
                                  CupertinoIcons.chevron_back,
                                  size: 16,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: _searchController,
                                onSubmitted: (_) => _submitSearch(),
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                                decoration: const InputDecoration(
                                  hintText: 'Cari tujuan, alamat, atau tempat...',
                                  hintStyle: TextStyle(color: Colors.white54),
                                  border: InputBorder.none,
                                  isDense: true,
                                ),
                              ),
                            ),
                            if (c.isSearchingRoute)
                              const SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            else
                              GlassMotionButton(
                                onTap: _submitSearch,
                                borderRadius: 12,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(12),
                                    color: CarPlayColors.systemBlue,
                                  ),
                                  child: const Text(
                                    'Rute',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 36,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          _PoiChip(
                            icon: Icons.local_gas_station_rounded,
                            color: CarPlayColors.systemRed,
                            label: 'SPBU',
                            onTap: () => _submitSearch('SPBU terdekat'),
                          ),
                          _PoiChip(
                            icon: Icons.mosque_rounded,
                            color: CarPlayColors.systemMint,
                            label: 'Masjid',
                            onTap: () => _submitSearch('Masjid terdekat'),
                          ),
                          _PoiChip(
                            icon: Icons.local_cafe_rounded,
                            color: CarPlayColors.systemOrange,
                            label: 'Kopi',
                            onTap: () => _submitSearch('Cafe terdekat'),
                          ),
                          _PoiChip(
                            icon: Icons.shopping_basket_rounded,
                            color: CarPlayColors.systemCyan,
                            label: 'Minimarket',
                            onTap: () => _submitSearch('Minimarket terdekat'),
                          ),
                          _PoiChip(
                            icon: Icons.build_rounded,
                            color: CarPlayColors.systemPurple,
                            label: 'Bengkel',
                            onTap: () => _submitSearch('Bengkel mobil terdekat'),
                          ),
                          for (final recent in c.recentDestinations.take(2))
                            _PoiChip(
                              icon: CupertinoIcons.clock_fill,
                              color: Colors.white70,
                              label: recent,
                              onTap: () => _submitSearch(recent),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),

        // Expanded Right-Side Floating Controls (GPS, 3D/2D, Heading-Up, Night/Day)
        Positioned(
          right: 14,
          bottom: 98,
          child: IgnorePointer(
            ignoring: !expanded,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 280),
              opacity: expanded ? 1.0 : 0.0,
              child: AnimatedSlide(
                duration: const Duration(milliseconds: 380),
                curve: Curves.easeOutExpo,
                offset: expanded ? Offset.zero : const Offset(0.4, 0),
                child: Column(
                  children: [
                    _FloatingGlassIcon(
                      icon: c.autoFollowGps
                          ? CupertinoIcons.location_fill
                          : CupertinoIcons.location,
                      active: c.autoFollowGps,
                      quality: c.glassQuality,
                      onTap: _recenterNow,
                    ),
                    const SizedBox(height: 8),
                    _FloatingGlassText(
                      label: c.tilt3D ? '3D' : '2D',
                      active: c.tilt3D,
                      quality: c.glassQuality,
                      onTap: () {
                        c.toggleTilt3D();
                        _animateCameraToPosition(force: true);
                      },
                    ),
                    const SizedBox(height: 8),
                    _FloatingGlassIcon(
                      icon: c.headingUp
                          ? CupertinoIcons.compass_fill
                          : CupertinoIcons.compass,
                      active: c.headingUp,
                      quality: c.glassQuality,
                      onTap: () {
                        c.toggleHeadingUp();
                        _animateCameraToPosition(force: true);
                      },
                    ),
                    const SizedBox(height: 8),
                    _FloatingGlassIcon(
                      icon: c.darkMap
                          ? CupertinoIcons.moon_stars_fill
                          : CupertinoIcons.sun_max_fill,
                      active: false,
                      iconColor: c.darkMap
                          ? CarPlayColors.systemCyan
                          : CarPlayColors.systemYellow,
                      quality: c.glassQuality,
                      onTap: c.toggleDarkMap,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),

        // Expanded Bottom Turn-by-Turn & Voice Launch Banner
        Positioned(
          left: 14,
          right: 14,
          bottom: 14,
          child: IgnorePointer(
            ignoring: !expanded,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 300),
              opacity: expanded ? 1.0 : 0.0,
              child: AnimatedSlide(
                duration: const Duration(milliseconds: 380),
                curve: Curves.easeOutExpo,
                offset: expanded ? Offset.zero : const Offset(0, 0.35),
                child: LiquidGlassSurface(
                  quality: c.glassQuality,
                  avoidLiveBlur: true,
                  borderRadius: 22,
                  opacity: 0.84,
                  accentGlow: route != null
                      ? CarPlayColors.systemGreen
                      : CarPlayColors.systemBlue,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          color: (route != null
                                  ? CarPlayColors.systemGreen
                                  : CarPlayColors.systemBlue)
                              .withValues(alpha: 0.22),
                          border: Border.all(
                            color: (route != null
                                    ? CarPlayColors.systemGreen
                                    : CarPlayColors.systemBlue)
                                .withValues(alpha: 0.55),
                          ),
                        ),
                        child: Icon(
                          route != null
                              ? CupertinoIcons.arrow_turn_up_right
                              : CupertinoIcons.car_detailed,
                          color: route != null
                              ? CarPlayColors.systemGreen
                              : CarPlayColors.systemCyan,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              route != null
                                  ? route.nextInstruction
                                  : (c.simActive
                                      ? 'Simulasi 3D • ${c.speedKmh.round()} km/h'
                                      : 'Peta Vector 3D • Arah ${c.compassLabel}'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              route != null
                                  ? '${route.durationMin} menit • ${route.distanceKm.toStringAsFixed(1)} km ke ${route.destinationName}'
                                  : '${c.currentPosition.latitude.toStringAsFixed(5)}, ${c.currentPosition.longitude.toStringAsFixed(5)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: CarPlayText.subhead.copyWith(
                                color: route != null
                                    ? CarPlayColors.systemMint
                                    : Colors.white70,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (route != null) ...[
                        GlassMotionButton(
                          onTap: c.clearRoute,
                          borderRadius: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              color:
                                  CarPlayColors.systemRed.withValues(alpha: 0.24),
                            ),
                            child: const Icon(
                              CupertinoIcons.xmark,
                              size: 16,
                              color: CarPlayColors.systemRed,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      GlassMotionButton(
                        onTap: c.toggleSimulation,
                        borderRadius: 12,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            color: c.simActive
                                ? CarPlayColors.systemRed
                                : Colors.white.withValues(alpha: 0.14),
                          ),
                          child: Text(
                            c.simActive ? 'Stop Sim' : 'Simulasi',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      GlassMotionButton(
                        onTap: c.launchExternalGoogleMaps,
                        borderRadius: 12,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            color: CarPlayColors.systemGreen,
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                CupertinoIcons.volume_up,
                                size: 15,
                                color: Colors.black,
                              ),
                              SizedBox(width: 5),
                              Text(
                                'Suara',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.black,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FloatingGlassIcon extends StatelessWidget {
  const _FloatingGlassIcon({
    required this.icon,
    required this.active,
    required this.quality,
    required this.onTap,
    this.iconColor = Colors.white,
  });

  final IconData icon;
  final bool active;
  final GlassQuality quality;
  final VoidCallback onTap;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    return GlassMotionButton(
      onTap: onTap,
      borderRadius: 15,
      child: LiquidGlassSurface(
        quality: quality,
        avoidLiveBlur: true,
        borderRadius: 15,
        opacity: 0.80,
        tintColor:
            active ? CarPlayColors.systemBlue : const Color(0xFF141822),
        padding: const EdgeInsets.all(11),
        child: Icon(icon, size: 18, color: active ? Colors.white : iconColor),
      ),
    );
  }
}

class _FloatingGlassText extends StatelessWidget {
  const _FloatingGlassText({
    required this.label,
    required this.active,
    required this.quality,
    required this.onTap,
  });

  final String label;
  final bool active;
  final GlassQuality quality;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassMotionButton(
      onTap: onTap,
      borderRadius: 15,
      child: LiquidGlassSurface(
        quality: quality,
        avoidLiveBlur: true,
        borderRadius: 15,
        opacity: 0.80,
        tintColor:
            active ? CarPlayColors.systemBlue : const Color(0xFF141822),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 11),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w900,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

class _PoiChip extends StatelessWidget {
  const _PoiChip({
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 7),
      child: GlassMotionButton(
        onTap: onTap,
        borderRadius: 12,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: const Color(0xD912151E),
            border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lightweight fallback used only in headless widget tests / desktop.
class _FallbackRasterMap extends StatelessWidget {
  const _FallbackRasterMap({required this.controller});

  final CarPlayController controller;

  @override
  Widget build(BuildContext context) {
    return fm.FlutterMap(
      options: fm.MapOptions(
        initialCenter: controller.currentPosition,
        initialZoom: 15.6,
        initialRotation:
            controller.headingUp ? -controller.headingDeg : 0.0,
        backgroundColor: const Color(0xFF141B29),
      ),
      children: [
        fm.MarkerLayer(
          markers: [
            fm.Marker(
              point: controller.currentPosition,
              width: 34,
              height: 34,
              child: Transform.rotate(
                angle: (controller.headingUp ? 0 : controller.headingDeg) *
                    math.pi /
                    180.0,
                child: const Icon(
                  CupertinoIcons.location_north_fill,
                  color: CarPlayColors.systemBlue,
                  size: 24,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
