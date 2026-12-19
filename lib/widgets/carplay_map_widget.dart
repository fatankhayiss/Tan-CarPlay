import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' as fm;
import 'package:google_maps_flutter/google_maps_flutter.dart' as gm;
import 'package:latlong2/latlong.dart' as ll;

import '../state/carplay_controller.dart';
import '../theme/carplay_theme.dart';
import 'liquid_glass.dart';

/// Persistent, hardware-accelerated Google Maps 3D Engine (Maps SDK for Android/iOS)
/// with Apple CarPlay custom Night/Day styling, real-time Live Traffic layer,
/// 3D buildings & tilt, Heading-Up rotation, Google Places Autocomplete, and
/// traffic-aware Google Routes navigation.
///
/// Automatically morphs between compact Dashboard HUD and Fullscreen Navigation HUD
/// without destroying or reloading the underlying GoogleMap surface.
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
  /// Sleek Apple CarPlay Midnight Dark style JSON for Google Maps Night Mode.
  static const String _darkGoogleMapStyle = '''
[
  {"elementType":"geometry","stylers":[{"color":"#111827"}]},
  {"elementType":"labels.text.fill","stylers":[{"color":"#94A3B8"}]},
  {"elementType":"labels.text.stroke","stylers":[{"color":"#0B1120"}]},
  {"featureType":"administrative.locality","elementType":"labels.text.fill","stylers":[{"color":"#E2E8F0"}]},
  {"featureType":"poi","elementType":"labels.text.fill","stylers":[{"color":"#64748B"}]},
  {"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#0F2922"}]},
  {"featureType":"poi.park","elementType":"labels.text.fill","stylers":[{"color":"#4ADE80"}]},
  {"featureType":"road","elementType":"geometry","stylers":[{"color":"#1E293B"}]},
  {"featureType":"road","elementType":"geometry.stroke","stylers":[{"color":"#0F172A"}]},
  {"featureType":"road","elementType":"labels.text.fill","stylers":[{"color":"#CBD5E1"}]},
  {"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#2B3F62"}]},
  {"featureType":"road.highway","elementType":"geometry.stroke","stylers":[{"color":"#1E3A5F"}]},
  {"featureType":"road.highway","elementType":"labels.text.fill","stylers":[{"color":"#F8FAFC"}]},
  {"featureType":"transit","elementType":"geometry","stylers":[{"color":"#1E293B"}]},
  {"featureType":"water","elementType":"geometry","stylers":[{"color":"#0B1528"}]},
  {"featureType":"water","elementType":"labels.text.fill","stylers":[{"color":"#38BDF8"}]}
]
''';

  final TextEditingController _searchController = TextEditingController();
  gm.GoogleMapController? _gmController;
  NavigationRouteInfo? _lastFramedRoute;
  PlaceSearchResult? _lastFocusedPlace;
  gm.LatLng? _lastCamPos;
  double _lastHeading = -999;
  bool _lastTilt3D = true;
  bool _lastHeadingUp = true;
  bool _programmaticMove = false;
  DateTime _lastCameraAnim = DateTime.fromMillisecondsSinceEpoch(0);

  // Live Autocomplete Search & Turn-by-Turn Steps Sheet state
  Timer? _searchDebounce;
  List<PlaceSearchResult> _suggestions = const [];
  bool _isLoadingSuggestions = false;
  bool _showSuggestions = false;
  bool _showStepsList = false;
  int _searchRequestSeq = 0;

  gm.MapType _resolveMapType(GoogleMapLayer layer) {
    switch (layer) {
      case GoogleMapLayer.normal:
        return gm.MapType.normal;
      case GoogleMapLayer.hybrid:
        return gm.MapType.hybrid;
      case GoogleMapLayer.terrain:
        return gm.MapType.terrain;
    }
  }

  IconData _maneuverIcon(String maneuver) {
    final m = maneuver.toUpperCase();
    if (m.contains('UTURN')) return Icons.u_turn_left_rounded;
    if (m.contains('ROUNDABOUT')) return Icons.roundabout_left_rounded;
    if (m.contains('SHARP_LEFT')) return Icons.turn_sharp_left_rounded;
    if (m.contains('SHARP_RIGHT')) return Icons.turn_sharp_right_rounded;
    if (m.contains('SLIGHT_LEFT')) return Icons.turn_slight_left_rounded;
    if (m.contains('SLIGHT_RIGHT')) return Icons.turn_slight_right_rounded;
    if (m.contains('LEFT')) return Icons.turn_left_rounded;
    if (m.contains('RIGHT')) return Icons.turn_right_rounded;
    if (m.contains('MERGE')) return Icons.merge_rounded;
    if (m.contains('RAMP')) return Icons.ramp_right_rounded;
    return Icons.straight_rounded;
  }

  String _formatMeters(int meters) {
    if (meters < 1000) {
      return '${math.max(10, (meters / 10).round() * 10)} m';
    }
    return '${(meters / 1000.0).toStringAsFixed(1)} km';
  }

  bool get _supportsNativeGoogleMaps {
    // Use Google Maps native SDK on Android & iOS.
    // On headless widget tests, Web, or desktop, gracefully use FlutterMap fallback.
    if (kIsWeb) return false;
    final inWidgetTest =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (inWidgetTest) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void didUpdateWidget(covariant CarPlayMapWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final layoutChanged = oldWidget.isExpanded != widget.isExpanded ||
        oldWidget.isLandscape != widget.isLandscape ||
        (oldWidget.stageWidth - widget.stageWidth).abs() > 2 ||
        (oldWidget.stageHeight - widget.stageHeight).abs() > 2;
    if (layoutChanged && _gmController != null && widget.controller.autoFollowGps) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _animateCameraToPosition(force: true);
      });
    }
    if (!widget.isExpanded && _showSuggestions) {
      _showSuggestions = false;
    }
  }

  EdgeInsets _computeCameraInsets() {
    if (widget.isExpanded) {
      // Fullscreen Maps: center cleanly between top search/POI chips and bottom banner
      return const EdgeInsets.only(top: 102, bottom: 86);
    }
    if (widget.isLandscape) {
      // Landscape Dashboard: shift map vanishing point to dead-center of visible left 57% card
      final coveredRight =
          (widget.stageWidth - widget.dashboardVisibleWidth).clamp(0.0, 2000.0);
      return EdgeInsets.only(top: 56, right: coveredRight);
    }
    // Portrait Dashboard: shift map vanishing point to dead-center of visible top 51% card
    final coveredBottom =
        (widget.stageHeight - widget.dashboardVisibleHeight).clamp(0.0, 2000.0);
    return EdgeInsets.only(top: 56, bottom: coveredBottom);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    widget.controller.removeListener(_onControllerChanged);
    _gmController?.dispose();
    _searchController.dispose();
    super.dispose();
  }

  gm.LatLng get _gmPos => gm.LatLng(
        widget.controller.currentPosition.latitude,
        widget.controller.currentPosition.longitude,
      );

  void _onControllerChanged() {
    final map = _gmController;
    if (map == null) return;

    final c = widget.controller;

    // 1. Auto-frame full route bounds whenever a new destination route arrives
    if (_lastFramedRoute != c.activeRoute) {
      _lastFramedRoute = c.activeRoute;
      if (c.activeRoute != null) {
        _frameActiveRoute(c.activeRoute!);
        return;
      }
    }

    // 1b. Focus camera smoothly on a searched/inspected place pin (Google Maps style!)
    final sel = c.selectedPlace;
    final selChanged = _lastFocusedPlace?.point != sel?.point ||
        _lastFocusedPlace?.name != sel?.name;
    if (selChanged) {
      _lastFocusedPlace = sel;
      if (sel != null) {
        _focusOnPlace(sel);
        return;
      }
    }

    // 2. Smoothly follow vehicle ONLY when autoFollow is active & pose changed
    final pos = _gmPos;
    final posChanged = _lastCamPos == null ||
        (_lastCamPos!.latitude - pos.latitude).abs() > 0.00001 ||
        (_lastCamPos!.longitude - pos.longitude).abs() > 0.00001;
    final cameraModeChanged =
        _lastTilt3D != c.tilt3D || _lastHeadingUp != c.headingUp;
    final headingChanged = (_lastHeading - c.headingDeg).abs() > 2.0;

    if (c.autoFollowGps && (posChanged || headingChanged || cameraModeChanged)) {
      _lastCamPos = pos;
      _lastHeading = c.headingDeg;
      _lastTilt3D = c.tilt3D;
      _lastHeadingUp = c.headingUp;
      _animateCameraToPosition(force: cameraModeChanged);
    }
  }

  Future<void> _focusOnPlace(PlaceSearchResult place) async {
    final map = _gmController;
    if (map == null) return;
    try {
      _programmaticMove = true;
      await map.animateCamera(
        gm.CameraUpdate.newCameraPosition(
          gm.CameraPosition(
            target: gm.LatLng(place.point.latitude, place.point.longitude),
            zoom: 17.0,
            tilt: widget.controller.tilt3D ? 45.0 : 0.0,
            bearing: 0.0,
          ),
        ),
      );
    } catch (_) {
    } finally {
      Future.delayed(const Duration(milliseconds: 450), () {
        _programmaticMove = false;
      });
    }
  }

  Future<void> _frameActiveRoute(NavigationRouteInfo route) async {
    final map = _gmController;
    if (map == null) return;

    double minLat = widget.controller.currentPosition.latitude;
    double maxLat = minLat;
    double minLng = widget.controller.currentPosition.longitude;
    double maxLng = minLng;

    for (final p in route.polyline) {
      if (p.latitude < minLat) minLat = p.latitude;
      if (p.latitude > maxLat) maxLat = p.latitude;
      if (p.longitude < minLng) minLng = p.longitude;
      if (p.longitude > maxLng) maxLng = p.longitude;
    }
    const padDeg = 0.0025;
    final bounds = gm.LatLngBounds(
      southwest: gm.LatLng(minLat - padDeg, minLng - padDeg),
      northeast: gm.LatLng(maxLat + padDeg, maxLng + padDeg),
    );

    try {
      _programmaticMove = true;
      await map.animateCamera(gm.CameraUpdate.newLatLngBounds(bounds, 52));
    } catch (_) {
    } finally {
      Future.delayed(const Duration(milliseconds: 500), () {
        _programmaticMove = false;
      });
    }
  }

  Future<void> _animateCameraToPosition({bool force = false}) async {
    final map = _gmController;
    if (map == null) return;

    final now = DateTime.now();
    if (!force && now.difference(_lastCameraAnim).inMilliseconds < 500) {
      return;
    }
    _lastCameraAnim = now;

    final c = widget.controller;
    final targetZoom = c.isNavigating
        ? 17.5
        : (widget.isExpanded
            ? (c.tilt3D ? 17.0 : 16.2)
            : (c.tilt3D ? 16.2 : 15.6));
    final targetTilt = c.isNavigating ? 58.0 : (c.tilt3D ? 52.0 : 0.0);
    final targetBearing = c.headingUp ? c.headingDeg : 0.0;

    try {
      _programmaticMove = true;
      await map.animateCamera(
        gm.CameraUpdate.newCameraPosition(
          gm.CameraPosition(
            target: _gmPos,
            zoom: targetZoom,
            tilt: targetTilt,
            bearing: targetBearing,
          ),
        ),
      );
    } catch (_) {
    } finally {
      Future.delayed(const Duration(milliseconds: 450), () {
        _programmaticMove = false;
      });
    }
  }

  Set<gm.Polyline> _buildRoutePolylines(NavigationRouteInfo? route) {
    if (route == null || route.polyline.length < 2) return const {};
    final pts =
        route.polyline.map((p) => gm.LatLng(p.latitude, p.longitude)).toList();
    return {
      gm.Polyline(
        polylineId: const gm.PolylineId('route-glow'),
        points: pts,
        color: const Color(0x550A84FF),
        width: 12,
        jointType: gm.JointType.round,
        startCap: gm.Cap.roundCap,
        endCap: gm.Cap.roundCap,
        zIndex: 1,
      ),
      gm.Polyline(
        polylineId: const gm.PolylineId('route-core'),
        points: pts,
        color: const Color(0xFF38BDF8),
        width: 6,
        jointType: gm.JointType.round,
        startCap: gm.Cap.roundCap,
        endCap: gm.Cap.roundCap,
        zIndex: 2,
      ),
    };
  }

  Set<gm.Marker> _buildMarkers(
    NavigationRouteInfo? route,
    PlaceSearchResult? selectedPlace,
  ) {
    if (route != null) {
      return {
        gm.Marker(
          markerId: const gm.MarkerId('destination-pin'),
          position: gm.LatLng(
            route.destinationPoint.latitude,
            route.destinationPoint.longitude,
          ),
          icon: gm.BitmapDescriptor.defaultMarkerWithHue(
            gm.BitmapDescriptor.hueRed,
          ),
          infoWindow: gm.InfoWindow(
            title: route.destinationName,
            snippet:
                '${route.durationMin} mnt • ${route.distanceKm.toStringAsFixed(1)} km',
          ),
        ),
      };
    }
    if (selectedPlace != null) {
      return {
        gm.Marker(
          markerId: const gm.MarkerId('inspected-place-pin'),
          position: gm.LatLng(
            selectedPlace.point.latitude,
            selectedPlace.point.longitude,
          ),
          icon: gm.BitmapDescriptor.defaultMarkerWithHue(
            gm.BitmapDescriptor.hueRed,
          ),
          infoWindow: gm.InfoWindow(
            title: selectedPlace.name,
            snippet: selectedPlace.category.isNotEmpty
                ? '${selectedPlace.category} • ${selectedPlace.distanceLabel}'
                : selectedPlace.distanceLabel,
          ),
        ),
      };
    }
    return const {};
  }

  Set<gm.Circle> _buildVehiclePuckCircles() {
    final pos = _gmPos;
    return {
      gm.Circle(
        circleId: const gm.CircleId('car-puck-glow'),
        center: pos,
        radius: 26,
        fillColor: const Color(0x380A84FF),
        strokeColor: const Color(0x8864D2FF),
        strokeWidth: 2,
        zIndex: 3,
      ),
      gm.Circle(
        circleId: const gm.CircleId('car-puck-core'),
        center: pos,
        radius: 9,
        fillColor: const Color(0xFF0A84FF),
        strokeColor: Colors.white,
        strokeWidth: 3,
        zIndex: 4,
      ),
    };
  }

  void _recenterNow() {
    widget.controller.setAutoFollow(true);
    _animateCameraToPosition(force: true);
  }

  void _onSearchQueryChanged(String value) {
    _searchDebounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _suggestions = const [];
        _isLoadingSuggestions = false;
        _showSuggestions = false;
      });
      return;
    }
    if (trimmed.length < 2) {
      setState(() => _showSuggestions = false);
      return;
    }
    setState(() {
      _showSuggestions = true;
      _isLoadingSuggestions = true;
    });
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      _fetchSuggestions(trimmed);
    });
  }

  Future<void> _fetchSuggestions(String query) async {
    final seq = ++_searchRequestSeq;
    final hits = await widget.controller.searchPlaces(query);
    if (!mounted || seq != _searchRequestSeq) return;
    setState(() {
      _suggestions = hits;
      _isLoadingSuggestions = false;
      _showSuggestions = true;
    });
  }

  void _triggerPoiSearch(String query) {
    _searchDebounce?.cancel();
    _searchController.text = query;
    _searchController.selection = TextSelection.collapsed(offset: query.length);
    FocusScope.of(context).unfocus();
    setState(() {
      _showSuggestions = true;
      _isLoadingSuggestions = true;
      _suggestions = const [];
    });
    _fetchSuggestions(query);
  }

  void _selectSuggestion(PlaceSearchResult place) {
    _searchDebounce?.cancel();
    _searchController.text = place.name;
    FocusScope.of(context).unfocus();
    setState(() => _showSuggestions = false);
    // Open Google Maps Place Detail sheet (photo, rating, hours, address)
    // instead of immediately jumping into route/navigation!
    widget.controller.inspectPlace(place);
  }

  void _clearSearchInput() {
    _searchDebounce?.cancel();
    _searchController.clear();
    widget.controller.clearSelectedPlace();
    setState(() {
      _suggestions = const [];
      _isLoadingSuggestions = false;
      _showSuggestions = false;
    });
  }

  /// Pressing Enter or tapping "Cari" searches Google Places and shows the
  /// matching results list (never auto-starts navigation before user inspects!).
  void _submitSearch([String? preset]) {
    final query = (preset ?? _searchController.text).trim();
    if (query.isEmpty) return;
    _searchDebounce?.cancel();
    _searchController.text = query;
    _searchController.selection = TextSelection.collapsed(offset: query.length);
    FocusScope.of(context).unfocus();
    setState(() {
      _showSuggestions = true;
      _isLoadingSuggestions = true;
    });
    _fetchSuggestions(query);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final route = c.activeRoute;
    final selectedPlace = c.selectedPlace;
    final expanded = widget.isExpanded;

    return Stack(
      children: [
        // 1. Hardware-Accelerated Full Google Maps 3D Canvas (persistent across morph!)
        Positioned.fill(
          child: RepaintBoundary(
            child: _supportsNativeGoogleMaps
                ? gm.GoogleMap(
                    initialCameraPosition: gm.CameraPosition(
                      target: _gmPos,
                      zoom: 16.2,
                      tilt: c.tilt3D ? 52.0 : 0.0,
                      bearing: c.headingUp ? c.headingDeg : 0.0,
                    ),
                    style: (c.darkMap && c.mapLayer == GoogleMapLayer.normal)
                        ? _darkGoogleMapStyle
                        : null,
                    mapType: _resolveMapType(c.mapLayer),
                    trafficEnabled: c.trafficEnabled,
                    buildingsEnabled: true,
                    myLocationEnabled: c.hasRealGps && !c.simActive,
                    myLocationButtonEnabled: false,
                    zoomControlsEnabled: false,
                    compassEnabled: false,
                    mapToolbarEnabled: false,
                    rotateGesturesEnabled: true,
                    tiltGesturesEnabled: true,
                    padding: _computeCameraInsets(),
                    polylines: _buildRoutePolylines(route),
                    markers: _buildMarkers(route, selectedPlace),
                    circles: _buildVehiclePuckCircles(),
                    onLongPress: (pt) {
                      setState(() => _showSuggestions = false);
                      final llPt = ll.LatLng(pt.latitude, pt.longitude);
                      final km = const ll.Distance().as(
                        ll.LengthUnit.Kilometer,
                        c.currentPosition,
                        llPt,
                      );
                      c.inspectPlace(
                        PlaceSearchResult(
                          name:
                              'Pin Peta (${pt.latitude.toStringAsFixed(4)}, ${pt.longitude.toStringAsFixed(4)})',
                          subtitle: 'Titik dipilih di Google Maps',
                          point: llPt,
                          distanceKm: km,
                          category: 'Pin Peta',
                        ),
                      );
                    },
                    onMapCreated: (ctrl) {
                      _gmController = ctrl;
                      if (route != null) {
                        _lastFramedRoute = route;
                        _frameActiveRoute(route);
                      } else if (c.autoFollowGps) {
                        _animateCameraToPosition(force: true);
                      }
                    },
                    onCameraMoveStarted: () {
                      if (!_programmaticMove && c.autoFollowGps) {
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
                                    : 'Google Maps 3D • ${c.trafficEnabled ? 'Live Traffic' : 'Arah ${c.compassLabel}'} • Ketuk perbesar',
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
                    // When actively navigating: show iconic Google Maps Green Turn-by-Turn Banner!
                    if (c.isNavigating && route != null) ...[
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 540),
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(22),
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFF0F766E), Color(0xFF065F46)],
                            ),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.28),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.45),
                                blurRadius: 18,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  color: Colors.white.withValues(alpha: 0.18),
                                ),
                                child: Icon(
                                  _maneuverIcon(
                                    c.activeTurnStep?.maneuver ?? 'STRAIGHT',
                                  ),
                                  size: 28,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _formatMeters(c.distanceToNextTurnMeters),
                                      style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w900,
                                        color: Colors.white,
                                        height: 1.05,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      c.activeTurnStep?.instruction ??
                                          route.nextInstruction,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              GlassMotionButton(
                                onTap: c.toggleVoiceGuidance,
                                borderRadius: 11,
                                child: Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(11),
                                    color: Colors.white.withValues(alpha: 0.16),
                                  ),
                                  child: Icon(
                                    c.voiceGuidanceEnabled
                                        ? CupertinoIcons.volume_up
                                        : CupertinoIcons.volume_off,
                                    size: 16,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              if (route.steps.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                GlassMotionButton(
                                  onTap: () => setState(
                                    () => _showStepsList = !_showStepsList,
                                  ),
                                  borderRadius: 11,
                                  child: Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(11),
                                      color:
                                          Colors.white.withValues(alpha: 0.16),
                                    ),
                                    child: Icon(
                                      _showStepsList
                                          ? CupertinoIcons.chevron_up
                                          : CupertinoIcons.list_bullet,
                                      size: 16,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      if (_showStepsList && route.steps.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: 540,
                            maxHeight: widget.isLandscape ? 145 : 220,
                          ),
                          child: LiquidGlassSurface(
                            quality: c.glassQuality,
                            avoidLiveBlur: true,
                            borderRadius: 18,
                            opacity: 0.90,
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: ListView.separated(
                              shrinkWrap: true,
                              padding: EdgeInsets.zero,
                              itemCount: route.steps.length,
                              separatorBuilder: (_, _) => Divider(
                                height: 1,
                                color: Colors.white.withValues(alpha: 0.08),
                              ),
                              itemBuilder: (context, idx) {
                                final st = route.steps[idx];
                                final isCurrent = idx == c.currentStepIndex;
                                return Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        _maneuverIcon(st.maneuver),
                                        size: 18,
                                        color: isCurrent
                                            ? CarPlayColors.systemGreen
                                            : Colors.white70,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          st.instruction,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: isCurrent
                                                ? FontWeight.w800
                                                : FontWeight.w600,
                                            color: isCurrent
                                                ? CarPlayColors.systemMint
                                                : Colors.white,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        st.distanceLabel,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: Colors.white60,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ],
                    ] else ...[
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
                                  onChanged: _onSearchQueryChanged,
                                  onSubmitted: (_) => _submitSearch(),
                                  textInputAction: TextInputAction.search,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                  decoration: const InputDecoration(
                                    hintText:
                                        'Cari di Google Maps (alamat, tempat)...',
                                    hintStyle: TextStyle(color: Colors.white54),
                                    border: InputBorder.none,
                                    isDense: true,
                                  ),
                                ),
                              ),
                            if (_searchController.text.isNotEmpty) ...[
                              GestureDetector(
                                onTap: _clearSearchInput,
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 6),
                                  child: Icon(
                                    CupertinoIcons.clear_circled_solid,
                                    size: 18,
                                    color: Colors.white54,
                                  ),
                                ),
                              ),
                            ],
                            if (c.isSearchingRoute || _isLoadingSuggestions)
                              const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 6),
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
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
                                    'Cari',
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
                            onTap: () => _triggerPoiSearch('SPBU'),
                          ),
                          _PoiChip(
                            icon: Icons.mosque_rounded,
                            color: CarPlayColors.systemMint,
                            label: 'Masjid',
                            onTap: () => _triggerPoiSearch('Masjid'),
                          ),
                          _PoiChip(
                            icon: Icons.local_cafe_rounded,
                            color: CarPlayColors.systemOrange,
                            label: 'Kopi',
                            onTap: () => _triggerPoiSearch('Cafe'),
                          ),
                          _PoiChip(
                            icon: Icons.shopping_basket_rounded,
                            color: CarPlayColors.systemCyan,
                            label: 'Minimarket',
                            onTap: () => _triggerPoiSearch('Minimarket'),
                          ),
                          _PoiChip(
                            icon: Icons.build_rounded,
                            color: CarPlayColors.systemPurple,
                            label: 'Bengkel',
                            onTap: () => _triggerPoiSearch('Bengkel'),
                          ),
                          _PoiChip(
                            icon: Icons.local_parking_rounded,
                            color: CarPlayColors.systemBlue,
                            label: 'Rest Area',
                            onTap: () => _triggerPoiSearch('Rest Area'),
                          ),
                          _PoiChip(
                            icon: Icons.local_hospital_rounded,
                            color: CarPlayColors.systemRed,
                            label: 'Rumah Sakit',
                            onTap: () => _triggerPoiSearch('Rumah Sakit'),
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
                    // Live Liquid Glass Search Results Dropdown
                    if (_showSuggestions) ...[
                      const SizedBox(height: 8),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: 520,
                          maxHeight: widget.isLandscape ? 165 : 260,
                        ),
                        child: LiquidGlassSurface(
                          quality: c.glassQuality,
                          avoidLiveBlur: true,
                          borderRadius: 18,
                          opacity: 0.90,
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: _isLoadingSuggestions && _suggestions.isEmpty
                              ? const Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: 15,
                                        height: 15,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      ),
                                      SizedBox(width: 10),
                                      Text(
                                        'Mencari lokasi terdekat...',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white70,
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : _suggestions.isEmpty
                                  ? Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 12,
                                      ),
                                      child: Row(
                                        children: [
                                          const Icon(
                                            CupertinoIcons.search,
                                            size: 15,
                                            color: Colors.white54,
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              'Lokasi "${_searchController.text.trim()}" tidak ditemukan',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w600,
                                                color: Colors.white60,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    )
                                  : ListView.separated(
                                      shrinkWrap: true,
                                      padding: EdgeInsets.zero,
                                      itemCount: _suggestions.length,
                                      separatorBuilder: (_, _) => Divider(
                                        height: 1,
                                        color:
                                            Colors.white.withValues(alpha: 0.08),
                                      ),
                                      itemBuilder: (context, idx) {
                                        final place = _suggestions[idx];
                                        return InkWell(
                                          onTap: () => _selectSuggestion(place),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 9,
                                            ),
                                            child: Row(
                                              children: [
                                                Container(
                                                  width: 30,
                                                  height: 30,
                                                  decoration: BoxDecoration(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            10),
                                                    color: CarPlayColors
                                                        .systemBlue
                                                        .withValues(alpha: 0.22),
                                                  ),
                                                  child: const Icon(
                                                    CupertinoIcons.location_solid,
                                                    size: 15,
                                                    color: CarPlayColors
                                                        .systemCyan,
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Text(
                                                        place.name,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: const TextStyle(
                                                          fontSize: 13,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: Colors.white,
                                                        ),
                                                      ),
                                                      if (place.subtitle
                                                              .isNotEmpty ||
                                                          place.category
                                                              .isNotEmpty)
                                                        Text(
                                                          place.category
                                                                  .isNotEmpty
                                                              ? '${place.category}${place.subtitle.isNotEmpty ? ' • ${place.subtitle}' : ''}'
                                                              : place.subtitle,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style:
                                                              const TextStyle(
                                                            fontSize: 11,
                                                            color:
                                                                Colors.white60,
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 8,
                                                    vertical: 4,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            999),
                                                    color: Colors.white
                                                        .withValues(alpha: 0.10),
                                                  ),
                                                  child: Text(
                                                    place.distanceLabel,
                                                    style: const TextStyle(
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: CarPlayColors
                                                          .systemMint,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                        ),
                      ),
                    ],
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),

        // Expanded Right-Side Floating Controls (auto-hide when inspecting a place
        // card so controls never overlap the Place Detail card on Landscape!)
        Positioned(
          right: 14,
          bottom: 98,
          child: IgnorePointer(
            ignoring: !expanded || selectedPlace != null,
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 240),
              opacity: (expanded && selectedPlace == null) ? 1.0 : 0.0,
              child: AnimatedSlide(
                duration: const Duration(milliseconds: 340),
                curve: Curves.easeOutExpo,
                offset: (expanded && selectedPlace == null)
                    ? Offset.zero
                    : const Offset(0.4, 0),
                child: widget.isLandscape
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _FloatingGlassIcon(
                                icon: Icons.layers_rounded,
                                active: c.mapLayer != GoogleMapLayer.normal,
                                iconColor: c.mapLayer == GoogleMapLayer.normal
                                    ? Colors.white
                                    : CarPlayColors.systemCyan,
                                quality: c.glassQuality,
                                onTap: c.cycleMapLayer,
                              ),
                              const SizedBox(height: 8),
                              _FloatingGlassIcon(
                                icon: Icons.traffic_rounded,
                                active: c.trafficEnabled,
                                iconColor: c.trafficEnabled
                                    ? CarPlayColors.systemGreen
                                    : Colors.white70,
                                quality: c.glassQuality,
                                onTap: c.toggleTraffic,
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
                          const SizedBox(width: 8),
                          Column(
                            mainAxisSize: MainAxisSize.min,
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
                            ],
                          ),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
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
                            icon: Icons.layers_rounded,
                            active: c.mapLayer != GoogleMapLayer.normal,
                            iconColor: c.mapLayer == GoogleMapLayer.normal
                                ? Colors.white
                                : CarPlayColors.systemCyan,
                            quality: c.glassQuality,
                            onTap: c.cycleMapLayer,
                          ),
                          const SizedBox(height: 8),
                          _FloatingGlassIcon(
                            icon: Icons.traffic_rounded,
                            active: c.trafficEnabled,
                            iconColor: c.trafficEnabled
                                ? CarPlayColors.systemGreen
                                : Colors.white70,
                            quality: c.glassQuality,
                            onTap: c.toggleTraffic,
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

        // Expanded Bottom Area: Google Maps Place Detail Card (photos, rating, hours)
        // OR Turn-by-Turn / Route Preview / Idle Status Banner!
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
                child: (selectedPlace != null && route == null)
                    ? _PlaceDetailBottomCard(
                        controller: c,
                        place: selectedPlace,
                        isLoadingDetails: c.isLoadingPlaceDetails,
                        isLandscape: widget.isLandscape,
                        onClose: c.clearSelectedPlace,
                        onPreviewRoute: () => c.routeToPlace(selectedPlace),
                        onStartNavigation: () async {
                          setState(() {
                            _showSuggestions = false;
                            _showStepsList = false;
                          });
                          await c.startNavigationToPlace(selectedPlace);
                          if (mounted) _animateCameraToPosition(force: true);
                        },
                      )
                    : LiquidGlassSurface(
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
                              c.isNavigating && route != null
                                  ? '${c.remainingMin} mnt • ${c.remainingKm.toStringAsFixed(1)} km'
                                  : route != null
                                      ? '${route.durationMin} menit • ${route.distanceKm.toStringAsFixed(1)} km'
                                      : (c.simActive
                                          ? 'Simulasi 3D • ${c.speedKmh.round()} km/h'
                                          : 'Google Maps • ${c.mapLayerLabel} • Arah ${c.compassLabel}'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: c.isNavigating ? 16 : 14,
                                fontWeight: FontWeight.w900,
                                color: c.isNavigating
                                    ? CarPlayColors.systemGreen
                                    : Colors.white,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              route != null
                                  ? 'Tiba ${c.etaClockText} • ${route.destinationName}'
                                  : 'Tahan lama di peta untuk pilih titik • ${c.weatherCity}',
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
                      if (route != null && c.isNavigating) ...[
                        GlassMotionButton(
                          onTap: () {
                            setState(() => _showStepsList = false);
                            c.stopNavigation();
                          },
                          borderRadius: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              color: CarPlayColors.systemRed,
                            ),
                            child: const Text(
                              'Akhiri',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ] else if (route != null) ...[
                        GlassMotionButton(
                          onTap: c.clearRoute,
                          borderRadius: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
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
                        GlassMotionButton(
                          onTap: () {
                            setState(() {
                              _showSuggestions = false;
                              _showStepsList = false;
                            });
                            c.startInAppNavigation();
                            _animateCameraToPosition(force: true);
                          },
                          borderRadius: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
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
                                  CupertinoIcons.location_fill,
                                  size: 14,
                                  color: Colors.black,
                                ),
                                SizedBox(width: 5),
                                Text(
                                  'Mulai',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.black,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ] else ...[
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
                      ],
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

class _PlaceDetailBottomCard extends StatelessWidget {
  const _PlaceDetailBottomCard({
    required this.controller,
    required this.place,
    required this.isLoadingDetails,
    required this.isLandscape,
    required this.onClose,
    required this.onPreviewRoute,
    required this.onStartNavigation,
  });

  final CarPlayController controller;
  final PlaceSearchResult place;
  final bool isLoadingDetails;
  final bool isLandscape;
  final VoidCallback onClose;
  final VoidCallback onPreviewRoute;
  final VoidCallback onStartNavigation;

  @override
  Widget build(BuildContext context) {
    final photoHeight = isLandscape ? 66.0 : 104.0;
    final hasPhotos = place.photoUrls.isNotEmpty;

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: isLandscape ? 540 : 600),
      child: LiquidGlassSurface(
        quality: controller.glassQuality,
        avoidLiveBlur: true,
        borderRadius: 24,
        opacity: 0.90,
        accentGlow: CarPlayColors.systemBlue,
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Google Places Real Photo Strip (when available)
            if (hasPhotos) ...[
              SizedBox(
                height: photoHeight,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: place.photoUrls.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, idx) {
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: SizedBox(
                        width: isLandscape ? 124 : 158,
                        height: photoHeight,
                        child: Image.network(
                          place.photoUrls[idx],
                          headers: controller.googleAuthHeaders,
                          fit: BoxFit.cover,
                          loadingBuilder: (context, child, progress) {
                            if (progress == null) return child;
                            return Container(
                              color: Colors.white.withValues(alpha: 0.08),
                              child: const Center(
                                child: SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              ),
                            );
                          },
                          errorBuilder: (_, _, _) => Container(
                            color: Colors.white.withValues(alpha: 0.08),
                            child: const Icon(
                              CupertinoIcons.photo,
                              color: Colors.white38,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
            ] else if (isLoadingDetails) ...[
              Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  color: Colors.white.withValues(alpha: 0.06),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 8),
                    Text(
                      'Memuat foto & detail tempat dari Google...',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],

            // 2. Title + Rating + Open/Closed + Distance + Close Button
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        place.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (place.rating != null)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.star_rounded,
                                  size: 14,
                                  color: CarPlayColors.systemYellow,
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  place.userRatingCount != null
                                      ? '${place.rating!.toStringAsFixed(1)} (${place.userRatingCount})'
                                      : place.rating!.toStringAsFixed(1),
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          if (place.openNow != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(6),
                                color: (place.openNow!
                                        ? CarPlayColors.systemGreen
                                        : CarPlayColors.systemRed)
                                    .withValues(alpha: 0.22),
                              ),
                              child: Text(
                                place.openNow! ? 'Buka' : 'Tutup',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: place.openNow!
                                      ? CarPlayColors.systemGreen
                                      : CarPlayColors.systemRed,
                                ),
                              ),
                            ),
                          if (place.category.isNotEmpty)
                            Text(
                              place.category,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Colors.white70,
                              ),
                            ),
                          Text(
                            '• ${place.distanceLabel}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: CarPlayColors.systemMint,
                            ),
                          ),
                        ],
                      ),
                      if (place.subtitle.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          place.subtitle,
                          maxLines: isLandscape ? 1 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.white60,
                          ),
                        ),
                      ],
                      if (place.todayHours != null && !isLandscape) ...[
                        const SizedBox(height: 2),
                        Text(
                          place.todayHours!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white54,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                GlassMotionButton(
                  onTap: onClose,
                  borderRadius: 11,
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(11),
                      color: Colors.white.withValues(alpha: 0.12),
                    ),
                    child: const Icon(
                      CupertinoIcons.xmark,
                      size: 14,
                      color: Colors.white70,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // 3. Google Maps Action Buttons: Rute / Mulai / Telepon
            Row(
              children: [
                Expanded(
                  child: GlassMotionButton(
                    onTap: onPreviewRoute,
                    borderRadius: 13,
                    child: Container(
                      height: 38,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(13),
                        color: CarPlayColors.systemBlue,
                      ),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            CupertinoIcons.arrow_turn_up_right,
                            size: 15,
                            color: Colors.white,
                          ),
                          SizedBox(width: 6),
                          Text(
                            'Rute',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: GlassMotionButton(
                    onTap: onStartNavigation,
                    borderRadius: 13,
                    child: Container(
                      height: 38,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(13),
                        color: CarPlayColors.systemGreen,
                      ),
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            CupertinoIcons.location_fill,
                            size: 14,
                            color: Colors.black,
                          ),
                          SizedBox(width: 6),
                          Text(
                            'Mulai',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w900,
                              color: Colors.black,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (place.phoneNumber != null &&
                    place.phoneNumber!.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  GlassMotionButton(
                    onTap: () => controller.dialPhoneNumber(place.phoneNumber!),
                    borderRadius: 13,
                    child: Container(
                      height: 38,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(13),
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            CupertinoIcons.phone_fill,
                            size: 14,
                            color: Colors.white,
                          ),
                          SizedBox(width: 5),
                          Text(
                            'Telepon',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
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
