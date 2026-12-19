import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/secrets.local.dart';
import '../services/lyrics_service.dart';
import '../theme/carplay_theme.dart';

enum CarPlayTab { dashboard, maps, media, phone, whatsapp, youtube, apps }

enum GoogleMapLayer { normal, hybrid, terrain }

class WhatsAppMessageItem {
  const WhatsAppMessageItem({
    required this.id,
    required this.sender,
    required this.message,
    required this.timestampMs,
    required this.canReply,
    required this.isBusiness,
    this.repliedText,
  });

  final String id;
  final String sender;
  final String message;
  final int timestampMs;
  final bool canReply;
  final bool isBusiness;
  final String? repliedText;

  WhatsAppMessageItem copyWith({String? repliedText}) {
    return WhatsAppMessageItem(
      id: id,
      sender: sender,
      message: message,
      timestampMs: timestampMs,
      canReply: canReply,
      isBusiness: isBusiness,
      repliedText: repliedText ?? this.repliedText,
    );
  }

  String get timeLabel {
    final dt = DateTime.fromMillisecondsSinceEpoch(timestampMs);
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }
}

class DemoTrack {
  const DemoTrack({
    required this.title,
    required this.artist,
    required this.album,
    required this.durationSec,
    required this.primaryColor,
    required this.secondaryColor,
    required this.monogram,
  });

  final String title;
  final String artist;
  final String album;
  final int durationSec;
  final Color primaryColor;
  final Color secondaryColor;
  final String monogram;
}

class MediaQueueEntry {
  const MediaQueueEntry({
    required this.queueId,
    required this.title,
    required this.artist,
    required this.isCurrent,
  });

  final int queueId;
  final String title;
  final String artist;
  final bool isCurrent;
}

class MediaNowPlaying {
  const MediaNowPlaying({
    required this.title,
    required this.artist,
    required this.album,
    required this.sourceLabel,
    required this.isPlaying,
    required this.elapsedSec,
    required this.durationSec,
    required this.primaryColor,
    required this.secondaryColor,
    required this.isNativeSession,
    this.artBytes,
  });

  final String title;
  final String artist;
  final String album;
  final String sourceLabel;
  final bool isPlaying;
  final int elapsedSec;
  final int durationSec;
  final Color primaryColor;
  final Color secondaryColor;
  final bool isNativeSession;
  final Uint8List? artBytes;
}

class PlaceSearchResult {
  const PlaceSearchResult({
    required this.name,
    required this.subtitle,
    required this.point,
    required this.distanceKm,
    this.placeId = '',
    this.category = '',
    this.rating,
    this.userRatingCount,
    this.openNow,
    this.todayHours,
    this.phoneNumber,
    this.photoUrls = const [],
  });

  final String name;
  final String subtitle;
  final LatLng point;
  final double distanceKm;
  final String placeId;
  final String category;
  final double? rating;
  final int? userRatingCount;
  final bool? openNow;
  final String? todayHours;
  final String? phoneNumber;
  final List<String> photoUrls;

  PlaceSearchResult copyWith({
    String? name,
    String? subtitle,
    String? category,
    double? rating,
    int? userRatingCount,
    bool? openNow,
    String? todayHours,
    String? phoneNumber,
    List<String>? photoUrls,
  }) {
    return PlaceSearchResult(
      name: name ?? this.name,
      subtitle: subtitle ?? this.subtitle,
      point: point,
      distanceKm: distanceKm,
      placeId: placeId,
      category: category ?? this.category,
      rating: rating ?? this.rating,
      userRatingCount: userRatingCount ?? this.userRatingCount,
      openNow: openNow ?? this.openNow,
      todayHours: todayHours ?? this.todayHours,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      photoUrls: photoUrls ?? this.photoUrls,
    );
  }

  String get distanceLabel {
    if (distanceKm < 1.0) {
      return '${(distanceKm * 1000).round()} m';
    }
    return '${distanceKm.toStringAsFixed(distanceKm < 10 ? 1 : 0)} km';
  }
}

class RouteTurnStep {
  const RouteTurnStep({
    required this.instruction,
    required this.maneuver,
    required this.distanceMeters,
    required this.endPoint,
  });

  final String instruction;
  final String maneuver;
  final int distanceMeters;
  final LatLng endPoint;

  String get distanceLabel {
    if (distanceMeters < 1000) {
      return '${math.max(10, (distanceMeters / 10).round() * 10)} m';
    }
    return '${(distanceMeters / 1000.0).toStringAsFixed(1)} km';
  }
}

class NavigationRouteInfo {
  const NavigationRouteInfo({
    required this.destinationName,
    required this.destinationPoint,
    required this.polyline,
    required this.distanceKm,
    required this.durationMin,
    required this.nextInstruction,
    this.steps = const [],
  });

  final String destinationName;
  final LatLng destinationPoint;
  final List<LatLng> polyline;
  final double distanceKm;
  final int durationMin;
  final String nextInstruction;
  final List<RouteTurnStep> steps;
}

class CarPlayController extends ChangeNotifier {
  static const MethodChannel _mediaChannel =
      MethodChannel('com.tancarplay/media');
  static const MethodChannel _whatsappChannel =
      MethodChannel('com.tancarplay/whatsapp');
  static const MethodChannel _voiceChannel =
      MethodChannel('com.tancarplay/voice');
  static const String _defineMapsApiKey =
      String.fromEnvironment('GOOGLE_MAPS_API_KEY');

  String _androidPackageName = '';
  String _androidCertSha1 = '';

  String get googleMapsApiKey {
    if (_defineMapsApiKey.trim().isNotEmpty) return _defineMapsApiKey.trim();
    return LocalSecrets.googleMapsApiKey.trim();
  }

  /// Official Google Android app restriction headers (`X-Android-Package` &
  /// `X-Android-Cert` SHA-1 uppercase hex without colons) so REST calls to
  /// Places API (New), Routes API, Geocoding API, & Place Photos work seamlessly
  /// even when the Google API Key is locked to Android apps!
  Map<String, String> get googleAuthHeaders => {
        if (_androidPackageName.isNotEmpty)
          'X-Android-Package': _androidPackageName,
        if (_androidCertSha1.isNotEmpty) 'X-Android-Cert': _androidCertSha1,
      };

  Future<void> _ensureAndroidSignatureLoaded() async {
    if (!isAndroidPlatform || _androidCertSha1.isNotEmpty) return;
    try {
      final raw = await _mediaChannel
          .invokeMethod<Map<dynamic, dynamic>>('getAppSignature');
      if (raw != null) {
        _androidPackageName = raw['package']?.toString().trim() ?? '';
        _androidCertSha1 = raw['sha1']?.toString().trim() ?? '';
      }
    } catch (_) {}
  }

  static const List<DemoTrack> demoTracks = [
    DemoTrack(
      title: 'Starboy (Night Drive)',
      artist: 'The Weeknd, Daft Punk',
      album: 'Starboy',
      durationSec: 230,
      primaryColor: Color(0xFFE11D48),
      secondaryColor: Color(0xFF312E81),
      monogram: 'SB',
    ),
    DemoTrack(
      title: 'Midnight City',
      artist: 'M83',
      album: 'Hurry Up, We\'re Dreaming',
      durationSec: 243,
      primaryColor: Color(0xFF0284C7),
      secondaryColor: Color(0xFF581C87),
      monogram: 'MC',
    ),
    DemoTrack(
      title: 'Blinding Lights',
      artist: 'The Weeknd',
      album: 'After Hours',
      durationSec: 200,
      primaryColor: Color(0xFFD97706),
      secondaryColor: Color(0xFF7F1D1D),
      monogram: 'BL',
    ),
    DemoTrack(
      title: 'Sialan (CarPlay Mix)',
      artist: 'Adrian Khalif, Juicy Luicy',
      album: 'Night Drive ID',
      durationSec: 241,
      primaryColor: Color(0xFF059669),
      secondaryColor: Color(0xFF064E3B),
      monogram: 'ND',
    ),
    DemoTrack(
      title: 'Instant Crush',
      artist: 'Daft Punk, Julian Casablancas',
      album: 'Random Access Memories',
      durationSec: 337,
      primaryColor: Color(0xFF7C3AED),
      secondaryColor: Color(0xFF0F172A),
      monogram: 'IC',
    ),
  ];

  // Navigation & UI state
  CarPlayTab currentTab = CarPlayTab.dashboard;
  int tabSlideDirection = 0;
  GlassQuality glassQuality = GlassQuality.liquid;
  WallpaperPreset wallpaperPreset = WallpaperPreset.dynamicAlbum;
  bool darkMap = true;
  bool trafficEnabled = true;
  GoogleMapLayer mapLayer = GoogleMapLayer.normal;
  bool headingUp = true;
  bool tilt3D = true;
  bool autoFollowGps = true;
  bool isSearchingRoute = false;

  // Selected Place Detail (Google Maps inspect-before-route card!)
  PlaceSearchResult? selectedPlace;
  bool isLoadingPlaceDetails = false;

  // In-app Google Turn-by-Turn Navigation state
  bool isNavigating = false;
  bool voiceGuidanceEnabled = true;
  int currentStepIndex = 0;
  int distanceToNextTurnMeters = 0;
  double remainingKm = 0;
  int remainingMin = 0;
  int _lastSpokenStepIndex = -1;

  RouteTurnStep? get activeTurnStep {
    final route = activeRoute;
    if (route == null || route.steps.isEmpty) return null;
    final idx = currentStepIndex.clamp(0, route.steps.length - 1);
    return route.steps[idx];
  }

  String get mapLayerLabel {
    switch (mapLayer) {
      case GoogleMapLayer.normal:
        return 'Normal';
      case GoogleMapLayer.hybrid:
        return 'Satelit';
      case GoogleMapLayer.terrain:
        return 'Medan';
    }
  }

  String get etaClockText {
    final mins = isNavigating
        ? remainingMin
        : (activeRoute?.durationMin ?? 0);
    final eta = DateTime.now().add(Duration(minutes: math.max(1, mins)));
    final hh = eta.hour.toString().padLeft(2, '0');
    final mm = eta.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  // Clock
  String clockText = '05:25';
  String dateText = 'Kam, 3 Des';

  // Toast
  String? toastMessage;
  Timer? _toastTimer;

  // GPS & Speedometer (defaults to Bandung, Asia Afrika)
  LatLng currentPosition = const LatLng(-6.9218, 107.6071);
  double headingDeg = 22;
  double? gpsAccuracy;
  bool hasRealGps = false;
  double speedKmh = 0;
  double maxSpeedKmh = 0;
  double tripKm = 0;

  // Driving simulation along realistic Bandung loop
  bool simActive = false;
  double _simTick = 0;

  // Active Route
  NavigationRouteInfo? activeRoute;
  List<String> recentDestinations = [
    'Gedung Sate Bandung',
    'Alun-Alun Bandung',
    'Paris Van Java',
  ];

  // Weather (Open-Meteo) & Real GPS Kecamatan Reverse Geocoding
  String weatherCity = 'Mencari area...';
  String weatherRegion = '';
  int weatherTempC = 24;
  String weatherCondition = 'Cerah Berawan';
  IconData weatherIcon = Icons.cloud_queue_rounded;
  LatLng? _lastGeocodedPos;

  // Media Player (Android MediaSession + Zero-Ad Built-in Demo)
  bool androidMediaPermissionGranted = false;
  bool useNativeMediaSession = true;
  int _demoTrackIdx = 0;
  bool _demoPlaying = true;
  int _demoElapsedMs = 48000;
  bool shuffleEnabled = false;
  bool repeatEnabled = false;

  // Dedicated high-frequency notifier ONLY for lyric sweep & progress bar
  // so MapLibre, Dock, and Liquid Glass shells NEVER rebuild at 12fps!
  final ValueNotifier<int> playbackTick = ValueNotifier<int>(0);

  // Real player queue (from Android MediaController.queue) + live session history
  List<MediaQueueEntry> nativeQueue = const [];
  final List<MediaQueueEntry> sessionHistory = [];

  // Real-time Android WhatsApp CarPlay messages + incoming Glass Banner
  final List<WhatsAppMessageItem> whatsAppMessages = [];
  WhatsAppMessageItem? incomingWhatsAppBanner;
  Timer? _waBannerTimer;

  // Live Synced Lyrics state (multi-version candidates + persisted per-track offset!)
  String _lastLyricsKey = '';
  bool isLoadingLyrics = false;
  List<LyricsCandidate> lyricsCandidates = const [];
  int selectedLyricsIndex = 0;
  int lyricOffsetMs = 0;
  int _nativeElapsedMs = 0;
  DateTime _nativeSyncWallTime = DateTime.now();
  String _lastPolledSignature = '';
  String? _lastNativeArtKey;
  Uint8List? _cachedNativeArtBytes;

  LyricsResult? get currentLyrics {
    if (lyricsCandidates.isEmpty) return null;
    final idx = selectedLyricsIndex.clamp(0, lyricsCandidates.length - 1);
    return lyricsCandidates[idx].result;
  }

  LyricsCandidate? get activeLyricsCandidate {
    if (lyricsCandidates.isEmpty) return null;
    final idx = selectedLyricsIndex.clamp(0, lyricsCandidates.length - 1);
    return lyricsCandidates[idx];
  }

  MediaNowPlaying? _nativeNowPlaying;
  StreamSubscription<Position>? _gpsSub;
  Timer? _engineTimer;
  Timer? _lyricTickTimer;
  int _engineSecCounter = 0;
  int _lyricTickCounter = 0;

  bool get isAndroidPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  int get livePlaybackMs {
    if (useNativeMediaSession && _nativeNowPlaying != null) {
      if (!_nativeNowPlaying!.isPlaying) return _nativeElapsedMs;
      final delta = DateTime.now().difference(_nativeSyncWallTime).inMilliseconds;
      final totalMs = _nativeNowPlaying!.durationSec * 1000;
      return (_nativeElapsedMs + delta).clamp(0, math.max(totalMs, _nativeElapsedMs + delta));
    }
    return _demoElapsedMs;
  }

  int get syncedLyricPositionMs => math.max(0, livePlaybackMs + lyricOffsetMs);

  int get activeLyricIndex =>
      currentLyrics?.activeIndexAt(syncedLyricPositionMs) ?? -1;

  String? get previousLyricLine {
    final res = currentLyrics;
    if (res == null || res.isEmpty) return null;
    final idx = activeLyricIndex;
    if (idx <= 0 || idx - 1 >= res.lines.length) return null;
    return res.lines[idx - 1].text;
  }

  String? get currentLyricLine {
    final res = currentLyrics;
    if (res == null || res.isEmpty) return null;
    final idx = activeLyricIndex;
    if (idx < 0 || idx >= res.lines.length) {
      return res.lines.first.text;
    }
    return res.lines[idx].text;
  }

  String? get nextLyricLine {
    final res = currentLyrics;
    if (res == null || res.isEmpty) return null;
    final idx = activeLyricIndex;
    final nextIdx = idx < 0 ? 1 : idx + 1;
    if (nextIdx >= 0 && nextIdx < res.lines.length) {
      return res.lines[nextIdx].text;
    }
    return null;
  }

  /// Continuous 0.0 -> 1.0 vocal progress across the currently active lyric line,
  /// powering smooth word-by-word / character-by-character illumination.
  double get activeLyricProgress {
    final res = currentLyrics;
    if (res == null || res.isEmpty || !res.isSynced) return 1.0;
    final idx = activeLyricIndex;
    if (idx < 0 || idx >= res.lines.length) return 0.0;

    final startMs = res.lines[idx].timestampMs;
    final rawEndMs = (idx + 1 < res.lines.length)
        ? res.lines[idx + 1].timestampMs
        : nowPlaying.durationSec * 1000;
    // Cap sweep window so long instrumental pauses don't freeze text mid-line
    final textLen = res.lines[idx].text.length;
    final idealMaxMs = (textLen * 115).clamp(2400, 6200);
    final durationMs = (rawEndMs - startMs).clamp(1100, idealMaxMs);

    final elapsedInLine = (syncedLyricPositionMs + 180) - startMs;
    return (elapsedInLine / durationMs).clamp(0.0, 1.0);
  }

  MediaNowPlaying get nowPlaying {
    if (useNativeMediaSession && _nativeNowPlaying != null) {
      final liveSec = (livePlaybackMs / 1000).floor();
      return MediaNowPlaying(
        title: _nativeNowPlaying!.title,
        artist: _nativeNowPlaying!.artist,
        album: _nativeNowPlaying!.album,
        sourceLabel: _nativeNowPlaying!.sourceLabel,
        isPlaying: _nativeNowPlaying!.isPlaying,
        elapsedSec: liveSec.clamp(0, _nativeNowPlaying!.durationSec),
        durationSec: _nativeNowPlaying!.durationSec,
        primaryColor: _nativeNowPlaying!.primaryColor,
        secondaryColor: _nativeNowPlaying!.secondaryColor,
        isNativeSession: true,
        artBytes: _nativeNowPlaying!.artBytes,
      );
    }
    final tr = demoTracks[_demoTrackIdx];
    return MediaNowPlaying(
      title: tr.title,
      artist: tr.artist,
      album: tr.album,
      sourceLabel: isAndroidPlatform && androidMediaPermissionGranted
          ? 'MediaSession Siap • Demo'
          : 'CarPlay Player (Bebas Iklan)',
      isPlaying: _demoPlaying,
      elapsedSec: (_demoElapsedMs / 1000).floor(),
      durationSec: tr.durationSec,
      primaryColor: tr.primaryColor,
      secondaryColor: tr.secondaryColor,
      isNativeSession: false,
    );
  }

  Future<void> init() async {
    _updateClock();
    await _loadPrefs();
    _startEngineLoop();
    _initGps();
    _fetchWeather(currentPosition.latitude, currentPosition.longitude);
    _reverseGeocodeDistrict(currentPosition.latitude, currentPosition.longitude);
    if (isAndroidPlatform) {
      await _ensureAndroidSignatureLoaded();
      _setupWhatsAppChannel();
      await refreshAndroidMediaPermission();
      await refreshWhatsAppMessages();
    }
    _syncLyricsIfTrackChanged();
  }

  void _setupWhatsAppChannel() {
    _whatsappChannel.setMethodCallHandler((call) async {
      if (call.method == 'onNewMessage') {
        final raw = call.arguments;
        if (raw is Map) {
          final item = _parseWhatsAppItem(raw);
          if (item != null) {
            _insertWhatsAppMessage(item, showBanner: true);
          }
        }
      } else if (call.method == 'onVoiceReplyCompleted') {
        final raw = call.arguments;
        if (raw is Map) {
          final id = raw['id']?.toString() ?? '';
          final text = raw['text']?.toString() ?? '';
          final sent = raw['sent'] == true;
          if (sent && text.isNotEmpty) {
            _markWhatsAppReplied(id, text);
            showToast('Balasan suara terkirim: "$text"');
          } else if (text.isNotEmpty) {
            showToast('Gagal mengirim balasan WhatsApp');
          }
        }
      }
    });
  }

  WhatsAppMessageItem? _parseWhatsAppItem(Map<dynamic, dynamic> raw) {
    final id = raw['id']?.toString() ?? '';
    final sender = raw['sender']?.toString().trim() ?? '';
    final message = raw['message']?.toString().trim() ?? '';
    if (id.isEmpty || sender.isEmpty || message.isEmpty) return null;
    return WhatsAppMessageItem(
      id: id,
      sender: sender,
      message: message,
      timestampMs: ((raw['timestampMs'] as num?) ??
              DateTime.now().millisecondsSinceEpoch)
          .toInt(),
      canReply: raw['canReply'] == true,
      isBusiness: raw['isBusiness'] == true,
    );
  }

  void _insertWhatsAppMessage(
    WhatsAppMessageItem item, {
    required bool showBanner,
  }) {
    final exists = whatsAppMessages.any((m) => m.id == item.id);
    if (exists) return;
    whatsAppMessages.insert(0, item);
    if (whatsAppMessages.length > 30) {
      whatsAppMessages.removeLast();
    }
    if (showBanner && currentTab != CarPlayTab.whatsapp) {
      incomingWhatsAppBanner = item;
      _waBannerTimer?.cancel();
      _waBannerTimer = Timer(const Duration(seconds: 7), () {
        incomingWhatsAppBanner = null;
        notifyListeners();
      });
    }
    notifyListeners();
  }

  void dismissWhatsAppBanner() {
    _waBannerTimer?.cancel();
    if (incomingWhatsAppBanner != null) {
      incomingWhatsAppBanner = null;
      notifyListeners();
    }
  }

  Future<void> refreshWhatsAppMessages() async {
    if (!isAndroidPlatform) return;
    try {
      final list = await _whatsappChannel.invokeMethod<List<dynamic>>(
        'getMessages',
      );
      if (list == null) return;
      for (final raw in list.reversed) {
        if (raw is Map) {
          final item = _parseWhatsAppItem(raw);
          if (item != null) {
            _insertWhatsAppMessage(item, showBanner: false);
          }
        }
      }
    } catch (_) {}
  }

  Future<void> speakWhatsAppMessage(WhatsAppMessageItem item) async {
    final spoken = 'Pesan WhatsApp dari ${item.sender}: ${item.message}';
    if (!isAndroidPlatform) {
      showToast(spoken);
      return;
    }
    try {
      await _voiceChannel.invokeMethod('speak', {'text': spoken});
    } catch (_) {}
  }

  Future<bool> replyWhatsAppMessage(String id, String text) async {
    final cleaned = text.trim();
    if (cleaned.isEmpty) return false;
    if (!isAndroidPlatform) {
      _markWhatsAppReplied(id, cleaned);
      showToast('Terkirim (simulasi): "$cleaned"');
      return true;
    }
    try {
      final ok = await _whatsappChannel.invokeMethod<bool>(
            'replyMessage',
            {'id': id, 'text': cleaned},
          ) ??
          false;
      if (ok) {
        _markWhatsAppReplied(id, cleaned);
        showToast('Balasan WhatsApp terkirim');
      } else {
        showToast('Pesan ini tidak mendukung balas langsung');
      }
      return ok;
    } catch (_) {
      showToast('Gagal mengirim balasan WhatsApp');
      return false;
    }
  }

  Future<void> startWhatsAppVoiceReply(WhatsAppMessageItem item) async {
    if (!isAndroidPlatform) {
      showToast('Balas suara WhatsApp aktif otomatis di HP Android');
      return;
    }
    try {
      await _whatsappChannel.invokeMethod('startVoiceReply', {
        'id': item.id,
        'sender': item.sender,
      });
    } catch (_) {
      showToast('Gagal membuka Google Voice');
    }
  }

  Future<void> clearWhatsAppMessages() async {
    whatsAppMessages.clear();
    incomingWhatsAppBanner = null;
    if (isAndroidPlatform) {
      try {
        await _whatsappChannel.invokeMethod('clearMessages');
      } catch (_) {}
    }
    notifyListeners();
  }

  void _markWhatsAppReplied(String id, String replyText) {
    final idx = whatsAppMessages.indexWhere((m) => m.id == id);
    if (idx >= 0) {
      whatsAppMessages[idx] =
          whatsAppMessages[idx].copyWith(repliedText: replyText);
      notifyListeners();
    }
  }

  Future<void> _loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final qualityIndex = prefs.getInt('cp_glass_quality') ?? 0;
      glassQuality = GlassQuality
          .values[qualityIndex.clamp(0, GlassQuality.values.length - 1)];
      final wpIndex = prefs.getInt('cp_wallpaper') ?? 0;
      wallpaperPreset = WallpaperPreset
          .values[wpIndex.clamp(0, WallpaperPreset.values.length - 1)];
      darkMap = prefs.getBool('cp_dark_map') ?? true;
      trafficEnabled = prefs.getBool('cp_traffic') ?? true;
      final layerIdx = prefs.getInt('cp_map_layer') ?? 0;
      mapLayer = GoogleMapLayer
          .values[layerIdx.clamp(0, GoogleMapLayer.values.length - 1)];
      headingUp = prefs.getBool('cp_heading_up') ?? true;
      tilt3D = prefs.getBool('cp_tilt_3d') ?? true;
      final savedRecent = prefs.getStringList('cp_recent_dest');
      if (savedRecent != null && savedRecent.isNotEmpty) {
        recentDestinations = savedRecent;
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _savePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('cp_glass_quality', glassQuality.index);
      await prefs.setInt('cp_wallpaper', wallpaperPreset.index);
      await prefs.setBool('cp_dark_map', darkMap);
      await prefs.setBool('cp_traffic', trafficEnabled);
      await prefs.setInt('cp_map_layer', mapLayer.index);
      await prefs.setBool('cp_heading_up', headingUp);
      await prefs.setBool('cp_tilt_3d', tilt3D);
      await prefs.setStringList('cp_recent_dest', recentDestinations);
    } catch (_) {}
  }

  void showToast(String message) {
    toastMessage = message;
    notifyListeners();
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(milliseconds: 2400), () {
      toastMessage = null;
      notifyListeners();
    });
  }

  static const List<CarPlayTab> _swipeTabOrder = [
    CarPlayTab.dashboard,
    CarPlayTab.media,
    CarPlayTab.phone,
    CarPlayTab.apps,
  ];

  void switchTab(CarPlayTab tab, {int slideDirection = 0}) {
    if (currentTab == tab) return;
    tabSlideDirection = slideDirection;
    currentTab = tab;
    notifyListeners();
  }

  /// Swipes between adjacent non-map tabs (`Dashboard <-> Musik <-> Telepon <-> Menu`).
  /// Fullscreen Maps is intentionally excluded so map panning never conflicts.
  /// On sub-apps (`WhatsApp` / `YouTube`), swiping right returns to `Menu`.
  bool swipeToAdjacentTab({required bool toNext}) {
    if (currentTab == CarPlayTab.maps) return false;

    if (currentTab == CarPlayTab.whatsapp) {
      if (!toNext) {
        switchTab(CarPlayTab.apps, slideDirection: -1);
        return true;
      }
      switchTab(CarPlayTab.youtube, slideDirection: 1);
      return true;
    }
    if (currentTab == CarPlayTab.youtube) {
      if (!toNext) {
        switchTab(CarPlayTab.apps, slideDirection: -1);
        return true;
      }
      return false;
    }

    final idx = _swipeTabOrder.indexOf(currentTab);
    if (idx < 0) return false;
    final nextIdx = idx + (toNext ? 1 : -1);
    if (nextIdx < 0 || nextIdx >= _swipeTabOrder.length) return false;

    switchTab(_swipeTabOrder[nextIdx], slideDirection: toNext ? 1 : -1);
    return true;
  }

  void toggleDashboardOrApps() {
    tabSlideDirection = 0;
    currentTab = currentTab == CarPlayTab.dashboard
        ? CarPlayTab.apps
        : CarPlayTab.dashboard;
    notifyListeners();
  }

  void setGlassQuality(GlassQuality quality) {
    glassQuality = quality;
    _savePrefs();
    showToast(
      quality == GlassQuality.liquid
          ? 'Mode Liquid Glass Penuh aktif'
          : 'Mode Smooth 60fps aktif (hemat GPU)',
    );
    notifyListeners();
  }

  void setWallpaperPreset(WallpaperPreset preset) {
    wallpaperPreset = preset;
    _savePrefs();
    notifyListeners();
  }

  void toggleDarkMap() {
    darkMap = !darkMap;
    _savePrefs();
    showToast(darkMap ? 'Peta Mode Malam aktif' : 'Peta Mode Siang aktif');
    notifyListeners();
  }

  void toggleTraffic() {
    trafficEnabled = !trafficEnabled;
    _savePrefs();
    showToast(
      trafficEnabled
          ? 'Info Kemacetan Live Traffic aktif'
          : 'Info Kemacetan disembunyikan',
    );
    notifyListeners();
  }

  void cycleMapLayer() {
    final nextIdx = (mapLayer.index + 1) % GoogleMapLayer.values.length;
    mapLayer = GoogleMapLayer.values[nextIdx];
    _savePrefs();
    showToast('Layer Google Maps: $mapLayerLabel');
    notifyListeners();
  }

  void toggleVoiceGuidance() {
    voiceGuidanceEnabled = !voiceGuidanceEnabled;
    showToast(
      voiceGuidanceEnabled
          ? 'Panduan suara navigasi aktif'
          : 'Panduan suara navigasi dibisukan',
    );
    notifyListeners();
  }

  void startInAppNavigation() {
    final route = activeRoute;
    if (route == null) return;
    isNavigating = true;
    autoFollowGps = true;
    headingUp = true;
    tilt3D = true;
    currentStepIndex = 0;
    remainingKm = route.distanceKm;
    remainingMin = route.durationMin;
    distanceToNextTurnMeters = route.steps.isNotEmpty
        ? route.steps.first.distanceMeters
        : (route.distanceKm * 1000).round();
    _lastSpokenStepIndex = -1;
    showToast('Navigasi ke ${route.destinationName} dimulai');
    _announceStepIfNeeded(0, forceIntro: true);
    notifyListeners();
  }

  void stopNavigation() {
    if (!isNavigating) return;
    isNavigating = false;
    _lastSpokenStepIndex = -1;
    showToast('Navigasi diakhiri');
    notifyListeners();
  }

  Future<void> _announceStepIfNeeded(
    int stepIdx, {
    bool forceIntro = false,
  }) async {
    if (!voiceGuidanceEnabled || !isAndroidPlatform) return;
    if (_lastSpokenStepIndex == stepIdx) return;
    final route = activeRoute;
    if (route == null) return;
    _lastSpokenStepIndex = stepIdx;
    final step = route.steps.isNotEmpty
        ? route.steps[stepIdx.clamp(0, route.steps.length - 1)]
        : null;
    final spoken = forceIntro
        ? 'Memulai navigasi menuju ${route.destinationName}. ${step?.instruction ?? route.nextInstruction}.'
        : (step?.instruction ?? '');
    if (spoken.isEmpty) return;
    try {
      await _voiceChannel.invokeMethod('speak', {'text': spoken});
    } catch (_) {}
  }

  void _updateActiveNavigationProgress() {
    final route = activeRoute;
    if (!isNavigating || route == null) return;
    const distCalc = Distance();

    final destMeters = distCalc.as(
      LengthUnit.Meter,
      currentPosition,
      route.destinationPoint,
    );
    remainingKm = destMeters / 1000.0;
    final avgSpeedKmh = speedKmh > 12 ? speedKmh : 32.0;
    remainingMin = math.max(1, ((remainingKm / avgSpeedKmh) * 60.0).round());

    if (destMeters <= 45) {
      isNavigating = false;
      showToast('Anda telah tiba di ${route.destinationName}');
      if (voiceGuidanceEnabled && isAndroidPlatform) {
        _voiceChannel.invokeMethod(
          'speak',
          {'text': 'Anda telah tiba di tujuan, ${route.destinationName}.'},
        ).catchError((_) {});
      }
      return;
    }

    if (route.steps.isNotEmpty) {
      final idx = currentStepIndex.clamp(0, route.steps.length - 1);
      final stepEndMeters = distCalc.as(
        LengthUnit.Meter,
        currentPosition,
        route.steps[idx].endPoint,
      );
      distanceToNextTurnMeters = stepEndMeters.round();
      if (stepEndMeters <= 40 && idx + 1 < route.steps.length) {
        currentStepIndex = idx + 1;
        distanceToNextTurnMeters = route.steps[currentStepIndex].distanceMeters;
        _announceStepIfNeeded(currentStepIndex);
      }
    } else {
      distanceToNextTurnMeters = destMeters.round();
    }
  }

  void toggleHeadingUp() {
    headingUp = !headingUp;
    _savePrefs();
    showToast(headingUp ? 'Kamera Ikuti Arah Mobil' : 'Kamera Utara di Atas');
    notifyListeners();
  }

  void toggleTilt3D() {
    tilt3D = !tilt3D;
    _savePrefs();
    showToast(tilt3D ? 'Tampilan Peta 3D aktif' : 'Tampilan Peta 2D Datar');
    notifyListeners();
  }

  void setAutoFollow(bool enabled, {bool silent = false}) {
    if (autoFollowGps == enabled) return;
    autoFollowGps = enabled;
    if (!silent) {
      showToast(
        enabled ? 'Peta mengunci posisi GPS' : 'Geser peta bebas aktif',
      );
    }
    notifyListeners();
  }

  void toggleSimulation() {
    simActive = !simActive;
    if (simActive) {
      autoFollowGps = true;
      showToast('Simulasi berkendara aktif');
    } else {
      speedKmh = 0;
      showToast('Simulasi berkendara dihentikan');
    }
    notifyListeners();
  }

  void resetTrip() {
    tripKm = 0;
    maxSpeedKmh = 0;
    showToast('Trip & kecepatan maks direset');
    notifyListeners();
  }

  String get fullIndonesianDateTimeText {
    final now = DateTime.now();
    const fullDays = [
      'Senin',
      'Selasa',
      'Rabu',
      'Kamis',
      'Jumat',
      'Sabtu',
      'Minggu',
    ];
    const fullMonths = [
      'Januari',
      'Februari',
      'Maret',
      'April',
      'Mei',
      'Juni',
      'Juli',
      'Agustus',
      'September',
      'Oktober',
      'November',
      'Desember',
    ];
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    return '${fullDays[now.weekday - 1]}, ${now.day} ${fullMonths[now.month - 1]} ${now.year}, jam $hh:$mm';
  }

  void _updateClock() {
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    clockText = '$hh:$mm';

    const days = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'Mei',
      'Jun',
      'Jul',
      'Agu',
      'Sep',
      'Okt',
      'Nov',
      'Des',
    ];
    dateText = '${days[now.weekday - 1]}, ${now.day} ${months[now.month - 1]}';
  }

  void _startEngineLoop() {
    _engineTimer?.cancel();
    _lyricTickTimer?.cancel();

    // Smooth lyric sweep & progress tick:
    // - Fullscreen Media tab (map Offstage): 100ms (~10fps) silky karaoke sweep.
    // - Dashboard tab (over MapLibre SurfaceView): 300ms (~3.3fps) to avoid
    //   Android 11 Hybrid Composition overlay stalls while keeping lyrics crisp.
    // - All other tabs: zero UI ticks!
    _lyricTickTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      final active = nowPlaying;
      if (!active.isPlaying) return;
      if (_nativeNowPlaying == null) {
        final tr = demoTracks[_demoTrackIdx];
        _demoElapsedMs += 100;
        if (_demoElapsedMs >= tr.durationSec * 1000) {
          if (repeatEnabled) {
            _demoElapsedMs = 0;
          } else {
            _advanceDemoTrack(1);
            notifyListeners();
          }
        }
      }
      _lyricTickCounter++;
      if (currentTab == CarPlayTab.media) {
        playbackTick.value++;
      } else if (currentTab == CarPlayTab.dashboard &&
          _lyricTickCounter % 3 == 0) {
        playbackTick.value++;
      }
    });

    _engineTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _engineSecCounter++;
      final prevClock = clockText;
      final prevDate = dateText;
      _updateClock();
      bool structuralChange = prevClock != clockText || prevDate != dateText;

      // Poll Android MediaSession every 2 seconds (cuts native GC allocations in half
      // while Dart smoothly extrapolates live playback time in between).
      if (isAndroidPlatform &&
          androidMediaPermissionGranted &&
          useNativeMediaSession &&
          _engineSecCounter % 2 == 0) {
        _pollAndroidMedia();
      }

      // Advance driving simulation smoothly
      if (simActive) {
        _simTick += 0.22;
        final kmh = 46 + math.sin(_simTick) * 24 + math.cos(_simTick * 0.45) * 8;
        speedKmh = kmh.clamp(12, 92);
        if (speedKmh > maxSpeedKmh) maxSpeedKmh = speedKmh;

        final metersPerSec = speedKmh / 3.6;
        tripKm += metersPerSec / 1000.0;
        headingDeg = (headingDeg + math.sin(_simTick * 0.5) * 6.5) % 360;
        if (headingDeg < 0) headingDeg += 360;

        final rad = headingDeg * math.pi / 180.0;
        final nextLat =
            currentPosition.latitude + (math.cos(rad) * metersPerSec) / 111320.0;
        final nextLng = currentPosition.longitude +
            (math.sin(rad) * metersPerSec) /
                (111320.0 * math.cos(currentPosition.latitude * math.pi / 180.0));
        currentPosition = LatLng(nextLat, nextLng);
        _updateActiveNavigationProgress();
        structuralChange = true;
      }

      if (structuralChange) {
        notifyListeners();
      }
    });
  }

  Future<void> _initGps() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return;

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return;
      }

      _gpsSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 3,
        ),
      ).listen((pos) {
        if (simActive) return;
        final firstFix = !hasRealGps;
        hasRealGps = true;
        currentPosition = LatLng(pos.latitude, pos.longitude);
        gpsAccuracy = pos.accuracy;
        if (pos.heading >= 0 && !pos.heading.isNaN) {
          headingDeg = pos.heading;
        }
        if (pos.speed >= 0 && !pos.speed.isNaN) {
          final kmh = pos.speed * 3.6;
          speedKmh = kmh < 2 ? 0 : kmh;
          if (speedKmh > maxSpeedKmh) maxSpeedKmh = speedKmh;
          tripKm += speedKmh / 3600.0;
        }
        if (firstFix) {
          _fetchWeather(pos.latitude, pos.longitude);
          _reverseGeocodeDistrict(pos.latitude, pos.longitude);
          showToast('GPS terkunci (±${pos.accuracy.round()}m)');
        } else if (_lastGeocodedPos != null) {
          final movedMeters = const Distance().as(
            LengthUnit.Meter,
            _lastGeocodedPos!,
            currentPosition,
          );
          if (movedMeters >= 1200) {
            _reverseGeocodeDistrict(pos.latitude, pos.longitude);
            _fetchWeather(pos.latitude, pos.longitude);
          }
        }
        _updateActiveNavigationProgress();
        notifyListeners();
      }, onError: (_) {});
    } catch (_) {}
  }

  /// Reverse-geocodes exact GPS coordinates to the real Indonesian Kecamatan:
  /// 1. Primary: Google Geocoding API (if Google Maps API Key has Geocoding enabled).
  /// 2. Fallback: OpenStreetMap Nominatim.
  Future<void> _reverseGeocodeDistrict(double lat, double lng) async {
    _lastGeocodedPos = LatLng(lat, lng);

    final gKey = googleMapsApiKey;
    if (gKey.isNotEmpty) {
      await _ensureAndroidSignatureLoaded();
      try {
        final gUri = Uri.https('maps.googleapis.com', '/maps/api/geocode/json', {
          'latlng': '$lat,$lng',
          'language': 'id',
          'key': gKey,
        });
        final gRes = await http
            .get(gUri, headers: googleAuthHeaders)
            .timeout(const Duration(seconds: 6));
        if (gRes.statusCode == 200) {
          final gData = jsonDecode(gRes.body) as Map<String, dynamic>;
          final results = gData['results'] as List<dynamic>?;
          if (results != null && results.isNotEmpty) {
            String? kec;
            String? city;
            for (final r in results.take(3)) {
              final comps = (r as Map)['address_components'] as List<dynamic>?;
              if (comps == null) continue;
              for (final c in comps) {
                final types = ((c as Map)['types'] as List<dynamic>? ?? const [])
                    .map((e) => e.toString())
                    .toSet();
                final name = c['long_name']?.toString().trim() ?? '';
                if (name.isEmpty) continue;
                if (kec == null &&
                    (types.contains('administrative_area_level_3') ||
                        types.contains('sublocality_level_1'))) {
                  kec = name;
                }
                if (city == null &&
                    (types.contains('administrative_area_level_2') ||
                        types.contains('locality'))) {
                  city = name;
                }
              }
            }
            if (kec != null && kec.isNotEmpty) {
              weatherCity = kec
                  .replaceFirst(
                    RegExp(r'^(Kecamatan|Kec\.?)\s+', caseSensitive: false),
                    '',
                  )
                  .trim();
              if (city != null && city.isNotEmpty) weatherRegion = city;
              notifyListeners();
              return;
            }
          }
        }
      } catch (_) {}
    }

    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse'
        '?lat=$lat&lon=$lng&format=json&zoom=14&accept-language=id',
      );
      final res = await http.get(
        uri,
        headers: const {'User-Agent': 'TanCarPlay/1.0 (Flutter CarPlay)'},
      ).timeout(const Duration(seconds: 7));
      if (res.statusCode != 200) return;

      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final addr = data['address'] as Map<String, dynamic>?;
      if (addr == null) return;

      // Indonesian Kecamatan hierarchy in OSM: city_district -> suburb -> municipality -> town -> village
      final rawDistrict = (addr['city_district'] ??
              addr['suburb'] ??
              addr['municipality'] ??
              addr['town'] ??
              addr['village'] ??
              addr['county'] ??
              addr['city'])
          ?.toString()
          .trim();

      final rawRegion = (addr['city'] ?? addr['county'] ?? addr['state'])
          ?.toString()
          .trim();

      if (rawDistrict != null && rawDistrict.isNotEmpty) {
        final cleaned = rawDistrict
            .replaceFirst(
              RegExp(r'^(Kecamatan|Kec\.?)\s+', caseSensitive: false),
              '',
            )
            .trim();
        if (cleaned.isNotEmpty) {
          weatherCity = cleaned;
        }
      }
      if (rawRegion != null && rawRegion.isNotEmpty) {
        weatherRegion = rawRegion;
      }
      notifyListeners();
    } catch (_) {}
  }

  /// Fetches live temperature & Indonesian weather description for ANY city name
  /// using free Open-Meteo Geocoding + Forecast APIs (used by Agnes AI voice queries!).
  static Future<String?> fetchLiveWeatherSummaryForCity(String cityName) async {
    final cleaned = cityName.trim();
    if (cleaned.isEmpty) return null;
    try {
      final geoUri = Uri.https('geocoding-api.open-meteo.com', '/v1/search', {
        'name': cleaned,
        'count': '1',
        'language': 'id',
      });
      final geoRes = await http.get(geoUri).timeout(const Duration(seconds: 6));
      if (geoRes.statusCode != 200) return null;
      final geoData = jsonDecode(geoRes.body) as Map<String, dynamic>;
      final results = geoData['results'] as List<dynamic>?;
      if (results == null || results.isEmpty) return null;

      final first = results.first as Map<String, dynamic>;
      final lat = (first['latitude'] as num).toDouble();
      final lng = (first['longitude'] as num).toDouble();
      final resolvedName = first['name']?.toString() ?? cleaned;

      final weatherUri = Uri.parse(
        'https://api.open-meteo.com/v1/forecast'
        '?latitude=$lat&longitude=$lng&current=temperature_2m,relative_humidity_2m,weather_code',
      );
      final wRes =
          await http.get(weatherUri).timeout(const Duration(seconds: 6));
      if (wRes.statusCode != 200) return null;
      final wData = jsonDecode(wRes.body) as Map<String, dynamic>;
      final current = wData['current'] as Map<String, dynamic>?;
      if (current == null) return null;

      final temp = ((current['temperature_2m'] as num?) ?? 26).round();
      final humidity = ((current['relative_humidity_2m'] as num?) ?? 70).round();
      final code = (current['weather_code'] as num?)?.toInt() ?? 1;
      final cond = _describeWeatherCode(code);
      return 'Di $resolvedName saat ini suhunya $temp derajat Celsius, kondisi $cond dengan kelembapan $humidity persen.';
    } catch (_) {
      return null;
    }
  }

  static String _describeWeatherCode(int code) {
    if (code >= 80) return 'hujan deras';
    if (code >= 61) return 'hujan ringan';
    if (code >= 3) return 'berawan';
    if (code == 0) return 'cerah';
    return 'cerah berawan';
  }

  Future<void> _fetchWeather(double lat, double lng) async {
    try {
      final uri = Uri.parse(
        'https://api.open-meteo.com/v1/forecast'
        '?latitude=$lat&longitude=$lng&current=temperature_2m,weather_code',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final current = data['current'] as Map<String, dynamic>?;
      if (current == null) return;

      weatherTempC = ((current['temperature_2m'] as num?) ?? 24).round();
      final code = (current['weather_code'] as num?)?.toInt() ?? 1;
      if (code >= 80) {
        weatherCondition = 'Hujan Deras';
        weatherIcon = Icons.thunderstorm_rounded;
      } else if (code >= 61) {
        weatherCondition = 'Hujan Ringan';
        weatherIcon = Icons.water_drop_rounded;
      } else if (code >= 3) {
        weatherCondition = 'Berawan';
        weatherIcon = Icons.cloud_rounded;
      } else if (code == 0) {
        weatherCondition = 'Cerah';
        weatherIcon = Icons.wb_sunny_rounded;
      } else {
        weatherCondition = 'Cerah Berawan';
        weatherIcon = Icons.wb_cloudy_rounded;
      }
      notifyListeners();
    } catch (_) {}
  }

  /// Searches places & nearby POIs using Photon (fast fuzzy OSM autocomplete
  /// biased to live GPS) with automatic fallback to Nominatim (Indonesia).
  /// Zero API key required!
  Future<List<PlaceSearchResult>> searchPlaces(String query) async {
    final raw = query.trim();
    if (raw.isEmpty) return const [];

    // Strip Indonesian proximity filler words ("terdekat", "dekat sini") because
    // OSM geocoders already bias by GPS lat/lon and the literal word breaks matching.
    final cleaned = raw
        .replaceAll(
          RegExp(r'\b(terdekat|dekat\s+sini|sekitar\s+sini|di\s+sekitar)\b',
              caseSensitive: false),
          '',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final effectiveQuery = cleaned.isNotEmpty ? cleaned : raw;

    final lat = currentPosition.latitude;
    final lng = currentPosition.longitude;
    const distCalc = Distance();

    final List<PlaceSearchResult> results = [];
    final Set<String> seen = {};

    void addCandidate({
      required String name,
      required String subtitle,
      required double destLat,
      required double destLng,
      String placeId = '',
      String category = '',
    }) {
      final cleanName = name.trim();
      if (cleanName.isEmpty) return;
      final pt = LatLng(destLat, destLng);
      final km = distCalc.as(LengthUnit.Kilometer, currentPosition, pt);
      final dedupeKey =
          '${cleanName.toLowerCase()}|${destLat.toStringAsFixed(3)}|${destLng.toStringAsFixed(3)}';
      if (!seen.add(dedupeKey)) return;
      results.add(
        PlaceSearchResult(
          name: cleanName,
          subtitle: subtitle.trim(),
          point: pt,
          distanceKm: km,
          placeId: placeId.trim(),
          category: category.trim(),
        ),
      );
    }

    // 0. Primary: Google Places API (New) when Google Maps API Key is configured!
    // Uses minimal field mask (id, displayName, formattedAddress, location, primaryTypeDisplayName)
    // so live typing stays fast & quota-friendly; rich photos/rating load only on tap!
    final gKey = googleMapsApiKey;
    if (gKey.isNotEmpty) {
      await _ensureAndroidSignatureLoaded();
      try {
        final placesUri = Uri.parse(
          'https://places.googleapis.com/v1/places:searchText',
        );
        final gRes = await http
            .post(
              placesUri,
              headers: {
                'Content-Type': 'application/json',
                'X-Goog-Api-Key': gKey,
                'X-Goog-FieldMask':
                    'places.id,places.displayName,places.formattedAddress,places.location,places.primaryTypeDisplayName',
                ...googleAuthHeaders,
              },
              body: jsonEncode({
                'textQuery': effectiveQuery,
                'languageCode': 'id',
                'regionCode': 'ID',
                'maxResultCount': 6,
                'locationBias': {
                  'circle': {
                    'center': {'latitude': lat, 'longitude': lng},
                    'radius': 15000.0,
                  },
                },
              }),
            )
            .timeout(const Duration(seconds: 7));
        if (gRes.statusCode == 200) {
          final gData = jsonDecode(gRes.body) as Map<String, dynamic>;
          final places = gData['places'] as List<dynamic>? ?? const [];
          for (final p in places) {
            if (p is! Map) continue;
            final loc = p['location'] as Map?;
            final pLat = (loc?['latitude'] as num?)?.toDouble();
            final pLng = (loc?['longitude'] as num?)?.toDouble();
            if (pLat == null || pLng == null) continue;
            final pId = p['id']?.toString().trim() ?? '';
            final displayObj = p['displayName'] as Map?;
            final pName =
                displayObj?['text']?.toString().trim() ?? effectiveQuery;
            final addr = p['formattedAddress']?.toString().trim() ?? '';
            final typeObj = p['primaryTypeDisplayName'] as Map?;
            final cat = typeObj?['text']?.toString().trim() ?? '';
            addCandidate(
              name: pName,
              subtitle: addr,
              destLat: pLat,
              destLng: pLng,
              placeId: pId,
              category: cat,
            );
          }
        }
      } catch (_) {}
    }

    // 1. Secondary/Fallback: Photon (Komoot OSM fuzzy autocomplete, fast & GPS-biased)
    if (results.isEmpty) {
      try {
        final photonUri = Uri.https('photon.komoot.io', '/api/', {
          'q': effectiveQuery,
          'lat': lat.toStringAsFixed(5),
          'lon': lng.toStringAsFixed(5),
          'limit': '8',
        });
        final res = await http
            .get(
              photonUri,
              headers: const {'User-Agent': 'TanCarPlay/1.0 (Flutter CarPlay)'},
            )
            .timeout(const Duration(seconds: 7));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          final features = data['features'] as List<dynamic>? ?? const [];
          for (final f in features) {
            if (f is! Map) continue;
            final geom = f['geometry'] as Map?;
            final coords = geom?['coordinates'] as List?;
            final props = f['properties'] as Map?;
            if (coords == null || coords.length < 2 || props == null) continue;

            final pLng = (coords[0] as num).toDouble();
            final pLat = (coords[1] as num).toDouble();
            final pName = (props['name'] ??
                    props['street'] ??
                    props['district'] ??
                    props['city'] ??
                    '')
                .toString()
                .trim();
            final subParts = <String>[
              if (props['street'] != null &&
                  props['street'].toString().trim() != pName)
                props['street'].toString().trim(),
              if (props['district'] != null &&
                  props['district'].toString().trim() != pName)
                props['district'].toString().trim(),
              if (props['city'] != null &&
                  props['city'].toString().trim() != pName)
                props['city'].toString().trim(),
              if (props['county'] != null &&
                  props['city'] == null &&
                  props['county'].toString().trim() != pName)
                props['county'].toString().trim(),
              if (props['state'] != null) props['state'].toString().trim(),
            ].where((s) => s.isNotEmpty).toList();

            addCandidate(
              name: pName.isNotEmpty ? pName : effectiveQuery,
              subtitle: subParts.take(3).join(', '),
              destLat: pLat,
              destLng: pLng,
            );
          }
        }
      } catch (_) {}
    }

    // 2. Fallback: OpenStreetMap Nominatim (Indonesia-biased) if Photon returned few/no hits
    if (results.length < 2) {
      try {
        final viewbox =
            '${lng - 0.35},${lat + 0.35},${lng + 0.35},${lat - 0.35}';
        final nomUri = Uri.https('nominatim.openstreetmap.org', '/search', {
          'q': effectiveQuery,
          'format': 'json',
          'addressdetails': '1',
          'limit': '6',
          'countrycodes': 'id',
          'accept-language': 'id',
          'viewbox': viewbox,
        });
        final nomRes = await http
            .get(
              nomUri,
              headers: const {
                'User-Agent': 'TanCarPlay/1.0 (https://github.com/fatankhayiss/Tan-CarPlay)',
              },
            )
            .timeout(const Duration(seconds: 7));
        if (nomRes.statusCode == 200) {
          final nomList = jsonDecode(nomRes.body) as List<dynamic>;
          for (final item in nomList) {
            if (item is! Map) continue;
            final pLat = double.tryParse(item['lat']?.toString() ?? '');
            final pLng = double.tryParse(item['lon']?.toString() ?? '');
            if (pLat == null || pLng == null) continue;
            final display = item['display_name']?.toString() ?? effectiveQuery;
            final parts = display
                .split(',')
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty)
                .toList();
            final title = parts.isNotEmpty ? parts.first : effectiveQuery;
            final sub = parts.length > 1 ? parts.skip(1).take(3).join(', ') : '';
            addCandidate(
              name: title,
              subtitle: sub,
              destLat: pLat,
              destLng: pLng,
            );
          }
        }
      } catch (_) {}
    }

    // Sort generic POI searches (e.g. SPBU, Masjid, Cafe) strictly by closest distance
    final isGenericPoi = RegExp(
      r'^(spbu|pom bensin|masjid|mushola|cafe|kopi|minimarket|indomaret|alfamart|bengkel|rumah sakit|rs|atm|rest area|parkir)',
      caseSensitive: false,
    ).hasMatch(effectiveQuery);
    if (isGenericPoi) {
      results.sort((a, b) => a.distanceKm.compareTo(b.distanceKm));
    }

    return results.take(6).toList();
  }

  /// Inspects a searched place on Google Maps (zooms to pin + loads Google
  /// Place Details: real photos, star rating, review count, open/closed status,
  /// opening hours, and phone number) WITHOUT starting navigation yet!
  Future<void> inspectPlace(PlaceSearchResult place) async {
    selectedPlace = place;
    activeRoute = null;
    isNavigating = false;
    autoFollowGps = false;
    isLoadingPlaceDetails =
        place.placeId.isNotEmpty && googleMapsApiKey.isNotEmpty;

    recentDestinations.removeWhere(
      (d) => d.toLowerCase() == place.name.toLowerCase(),
    );
    recentDestinations.insert(0, place.name);
    if (recentDestinations.length > 6) {
      recentDestinations = recentDestinations.take(6).toList();
    }
    _savePrefs();
    notifyListeners();

    final gKey = googleMapsApiKey;
    if (place.placeId.isEmpty || gKey.isEmpty) return;

    await _ensureAndroidSignatureLoaded();
    try {
      final detailUri = Uri.https(
        'places.googleapis.com',
        '/v1/places/${place.placeId}',
        {'languageCode': 'id'},
      );
      final res = await http
          .get(
            detailUri,
            headers: {
              'X-Goog-Api-Key': gKey,
              'X-Goog-FieldMask':
                  'id,displayName,formattedAddress,primaryTypeDisplayName,rating,userRatingCount,currentOpeningHours,nationalPhoneNumber,photos',
              ...googleAuthHeaders,
            },
          )
          .timeout(const Duration(seconds: 7));
      if (selectedPlace?.placeId != place.placeId) return;

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final rating = (data['rating'] as num?)?.toDouble();
        final reviewCount = (data['userRatingCount'] as num?)?.toInt();
        final phone = data['nationalPhoneNumber']?.toString().trim();
        final addr = data['formattedAddress']?.toString().trim();
        final typeObj = data['primaryTypeDisplayName'] as Map?;
        final cat = typeObj?['text']?.toString().trim();

        final hoursObj = data['currentOpeningHours'] as Map?;
        final openNow = hoursObj?['openNow'] as bool?;
        String? todayHours;
        final weekdayDescs = hoursObj?['weekdayDescriptions'] as List<dynamic>?;
        if (weekdayDescs != null && weekdayDescs.isNotEmpty) {
          // DateTime.weekday: Monday = 1 -> index 0 in Google weekdayDescriptions
          final idx = (DateTime.now().weekday - 1).clamp(
            0,
            weekdayDescs.length - 1,
          );
          todayHours = weekdayDescs[idx]?.toString().trim();
        }

        final List<String> photoUrls = [];
        final rawPhotos = data['photos'] as List<dynamic>?;
        if (rawPhotos != null) {
          for (final ph in rawPhotos.take(4)) {
            if (ph is! Map) continue;
            final photoName = ph['name']?.toString().trim() ?? '';
            if (photoName.isEmpty) continue;
            photoUrls.add(
              'https://places.googleapis.com/v1/$photoName/media'
              '?maxWidthPx=640&maxHeightPx=360&key=$gKey',
            );
          }
        }

        selectedPlace = place.copyWith(
          subtitle: (addr != null && addr.isNotEmpty) ? addr : null,
          category: (cat != null && cat.isNotEmpty) ? cat : null,
          rating: rating,
          userRatingCount: reviewCount,
          openNow: openNow,
          todayHours: todayHours,
          phoneNumber: (phone != null && phone.isNotEmpty) ? phone : null,
          photoUrls: photoUrls,
        );
      }
    } catch (_) {
    } finally {
      if (selectedPlace?.placeId == place.placeId) {
        isLoadingPlaceDetails = false;
        notifyListeners();
      }
    }
  }

  void clearSelectedPlace() {
    if (selectedPlace == null && !isLoadingPlaceDetails) return;
    selectedPlace = null;
    isLoadingPlaceDetails = false;
    notifyListeners();
  }

  Future<void> startNavigationToPlace(PlaceSearchResult place) async {
    await routeToPlace(place);
    if (activeRoute != null) {
      startInAppNavigation();
    }
  }

  /// Calculates live driving route via Google Routes API (with OSRM fallback)
  /// to a selected [PlaceSearchResult].
  Future<void> routeToPlace(PlaceSearchResult place) async {
    selectedPlace = null;
    isLoadingPlaceDetails = false;
    isSearchingRoute = true;
    notifyListeners();

    try {
      final lat = currentPosition.latitude;
      final lng = currentPosition.longitude;
      final destPoint = place.point;
      final destLat = destPoint.latitude;
      final destLng = destPoint.longitude;
      final shortName = place.name;

      List<LatLng> routePoints = [currentPosition, destPoint];
      double distKm = place.distanceKm;
      int durMin = math.max(2, (distKm / 0.55).round());
      String instruction = 'Ikuti jalur menuju $shortName';
      final List<RouteTurnStep> parsedSteps = [];
      bool routeResolved = false;

      // 1. Primary: Google Routes API (traffic-aware ETA & full Indonesian turn-by-turn steps!)
      final gKey = googleMapsApiKey;
      if (gKey.isNotEmpty) {
        await _ensureAndroidSignatureLoaded();
        try {
          final routesUri = Uri.parse(
            'https://routes.googleapis.com/directions/v2:computeRoutes',
          );
          final gRes = await http
              .post(
                routesUri,
                headers: {
                  'Content-Type': 'application/json',
                  'X-Goog-Api-Key': gKey,
                  'X-Goog-FieldMask':
                      'routes.duration,routes.distanceMeters,routes.polyline.encodedPolyline,routes.legs.steps.distanceMeters,routes.legs.steps.endLocation,routes.legs.steps.navigationInstruction',
                  ...googleAuthHeaders,
                },
                body: jsonEncode({
                  'origin': {
                    'location': {
                      'latLng': {'latitude': lat, 'longitude': lng},
                    },
                  },
                  'destination': {
                    'location': {
                      'latLng': {'latitude': destLat, 'longitude': destLng},
                    },
                  },
                  'travelMode': 'DRIVE',
                  'routingPreference': 'TRAFFIC_AWARE',
                  'languageCode': 'id',
                }),
              )
              .timeout(const Duration(seconds: 8));
          if (gRes.statusCode == 200) {
            final gJson = jsonDecode(gRes.body) as Map<String, dynamic>;
            final routes = gJson['routes'] as List<dynamic>?;
            if (routes != null && routes.isNotEmpty) {
              final r0 = routes.first as Map<String, dynamic>;
              final distMeters = (r0['distanceMeters'] as num?)?.toDouble();
              if (distMeters != null && distMeters > 0) {
                distKm = distMeters / 1000.0;
              }
              final durStr = r0['duration']?.toString() ?? '';
              final durSec = int.tryParse(durStr.replaceAll('s', ''));
              if (durSec != null && durSec > 0) {
                durMin = math.max(1, (durSec / 60.0).round());
              }
              final encoded =
                  (r0['polyline'] as Map?)?['encodedPolyline']?.toString() ?? '';
              if (encoded.isNotEmpty) {
                final decoded = _decodeGooglePolyline(encoded);
                if (decoded.length >= 2) {
                  routePoints = decoded;
                  routeResolved = true;
                }
              }
              final legs = r0['legs'] as List<dynamic>?;
              if (legs != null && legs.isNotEmpty) {
                final steps = (legs.first as Map)['steps'] as List<dynamic>?;
                if (steps != null && steps.isNotEmpty) {
                  for (final s in steps) {
                    if (s is! Map) continue;
                    final nav = s['navigationInstruction'] as Map?;
                    final text = nav?['instructions']?.toString().trim() ?? '';
                    if (text.isEmpty) continue;
                    final cleanInstr = text.split('\n').first.trim();
                    final maneuver = nav?['maneuver']?.toString() ?? 'STRAIGHT';
                    final stepMeters =
                        ((s['distanceMeters'] as num?) ?? 100).round();
                    final endLoc =
                        (s['endLocation'] as Map?)?['latLng'] as Map?;
                    final endPt = endLoc != null
                        ? LatLng(
                            (endLoc['latitude'] as num).toDouble(),
                            (endLoc['longitude'] as num).toDouble(),
                          )
                        : destPoint;
                    parsedSteps.add(
                      RouteTurnStep(
                        instruction: cleanInstr,
                        maneuver: maneuver,
                        distanceMeters: stepMeters,
                        endPoint: endPt,
                      ),
                    );
                  }
                  if (parsedSteps.isNotEmpty) {
                    instruction = parsedSteps.first.instruction;
                  }
                }
              }
            }
          }
        } catch (_) {}
      }

      // 2. Fallback: Free OSRM Driving Route
      if (!routeResolved) {
        try {
          final osrmUri = Uri.parse(
            'https://router.project-osrm.org/route/v1/driving/'
            '$lng,$lat;$destLng,$destLat?overview=full&geometries=geojson&steps=true',
          );
          final osrmRes =
              await http.get(osrmUri).timeout(const Duration(seconds: 8));
          if (osrmRes.statusCode == 200) {
            final osrmJson = jsonDecode(osrmRes.body) as Map<String, dynamic>;
            final routes = osrmJson['routes'] as List<dynamic>?;
            if (routes != null && routes.isNotEmpty) {
              final r0 = routes.first as Map<String, dynamic>;
              distKm = ((r0['distance'] as num).toDouble()) / 1000.0;
              durMin = math.max(
                1,
                (((r0['duration'] as num).toDouble()) / 60.0).round(),
              );

              final coords =
                  (r0['geometry']['coordinates'] as List<dynamic>?) ?? [];
              if (coords.isNotEmpty) {
                routePoints = coords
                    .map((c) => LatLng(
                          (c[1] as num).toDouble(),
                          (c[0] as num).toDouble(),
                        ))
                    .toList();
              }

              final legs = r0['legs'] as List<dynamic>?;
              if (legs != null && legs.isNotEmpty) {
                final steps = legs.first['steps'] as List<dynamic>?;
                if (steps != null && steps.isNotEmpty) {
                  for (final rawStep in steps) {
                    if (rawStep is! Map) continue;
                    final road = (rawStep['name']?.toString() ?? '').trim();
                    final maneuverObj = rawStep['maneuver'] as Map?;
                    final modifier =
                        (maneuverObj?['modifier']?.toString() ?? '').trim();
                    final loc = maneuverObj?['location'] as List?;
                    final pt = (loc != null && loc.length >= 2)
                        ? LatLng(
                            (loc[1] as num).toDouble(),
                            (loc[0] as num).toDouble(),
                          )
                        : destPoint;
                    final stepDist =
                        ((rawStep['distance'] as num?) ?? 100).round();
                    parsedSteps.add(
                      RouteTurnStep(
                        instruction: _formatIndonesianManeuver(modifier, road),
                        maneuver: _mapOsrmModifierToGoogleManeuver(modifier),
                        distanceMeters: stepDist,
                        endPoint: pt,
                      ),
                    );
                  }
                  if (parsedSteps.length > 1) {
                    instruction = parsedSteps[1].instruction;
                  } else if (parsedSteps.isNotEmpty) {
                    instruction = parsedSteps.first.instruction;
                  }
                }
              }
            }
          }
        } catch (_) {}
      }

      // Pause GPS lock momentarily so the map camera can frame the full route
      // & destination pin immediately on screen (tap Mulai or GPS to start 3D follow!).
      isNavigating = false;
      currentStepIndex = 0;
      remainingKm = distKm;
      remainingMin = durMin;
      distanceToNextTurnMeters = parsedSteps.isNotEmpty
          ? parsedSteps.first.distanceMeters
          : (distKm * 1000).round();
      autoFollowGps = false;
      activeRoute = NavigationRouteInfo(
        destinationName: shortName,
        destinationPoint: destPoint,
        polyline: routePoints,
        distanceKm: distKm,
        durationMin: durMin,
        nextInstruction: instruction,
        steps: parsedSteps,
      );

      recentDestinations.removeWhere(
        (d) => d.toLowerCase() == shortName.toLowerCase(),
      );
      recentDestinations.insert(0, shortName);
      if (recentDestinations.length > 6) {
        recentDestinations = recentDestinations.take(6).toList();
      }
      _savePrefs();

      showToast('Rute ke $shortName (${distKm.toStringAsFixed(1)} km)');
    } catch (_) {
      showToast('Gagal memuat rute. Periksa koneksi internet.');
    } finally {
      isSearchingRoute = false;
      notifyListeners();
    }
  }

  /// Searches a destination or nearby POI and routes directly to the top hit
  /// (used by voice commands and direct search submit).
  Future<void> searchAndRoute(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;

    isSearchingRoute = true;
    notifyListeners();

    try {
      final hits = await searchPlaces(trimmed);
      if (hits.isEmpty) {
        showToast('Tujuan "$trimmed" tidak ditemukan');
        isSearchingRoute = false;
        notifyListeners();
        return;
      }
      await routeToPlace(hits.first);
    } catch (_) {
      showToast('Gagal memuat rute. Periksa koneksi internet.');
      isSearchingRoute = false;
      notifyListeners();
    }
  }

  /// Decodes a Google Encoded Polyline string into GPS coordinates.
  static List<LatLng> _decodeGooglePolyline(String encoded) {
    final List<LatLng> points = [];
    int index = 0;
    int lat = 0;
    int lng = 0;
    while (index < encoded.length) {
      int shift = 0;
      int result = 0;
      int b;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20 && index < encoded.length);
      final dlat = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      lat += dlat;

      shift = 0;
      result = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20 && index < encoded.length);
      final dlng = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      lng += dlng;

      points.add(LatLng(lat / 1e5, lng / 1e5));
    }
    return points;
  }

  String _formatIndonesianManeuver(String modifier, String road) {
    final roadSuffix = road.isNotEmpty ? ' ke $road' : '';
    switch (modifier) {
      case 'left':
      case 'sharp left':
        return 'Belok kiri$roadSuffix';
      case 'slight left':
        return 'Ambil arah kiri$roadSuffix';
      case 'right':
      case 'sharp right':
        return 'Belok kanan$roadSuffix';
      case 'slight right':
        return 'Ambil arah kanan$roadSuffix';
      case 'uturn':
        return 'Putar balik$roadSuffix';
      default:
        return road.isNotEmpty ? 'Lurus terus di $road' : 'Lurus ikuti jalan';
    }
  }

  /// Drops a pin on any coordinate (e.g., long-press on Google Map) and routes there.
  Future<void> routeToCoordinates(LatLng target, {String? label}) async {
    final km = const Distance().as(LengthUnit.Kilometer, currentPosition, target);
    await routeToPlace(
      PlaceSearchResult(
        name: label ??
            'Titik Peta (${target.latitude.toStringAsFixed(4)}, ${target.longitude.toStringAsFixed(4)})',
        subtitle: 'Dipilih dari Google Maps',
        point: target,
        distanceKm: km,
      ),
    );
  }

  String _mapOsrmModifierToGoogleManeuver(String modifier) {
    switch (modifier) {
      case 'left':
        return 'TURN_LEFT';
      case 'sharp left':
        return 'TURN_SHARP_LEFT';
      case 'slight left':
        return 'TURN_SLIGHT_LEFT';
      case 'right':
        return 'TURN_RIGHT';
      case 'sharp right':
        return 'TURN_SHARP_RIGHT';
      case 'slight right':
        return 'TURN_SLIGHT_RIGHT';
      case 'uturn':
        return 'UTURN_LEFT';
      default:
        return 'STRAIGHT';
    }
  }

  void clearRoute() {
    activeRoute = null;
    isNavigating = false;
    currentStepIndex = 0;
    _lastSpokenStepIndex = -1;
    showToast('Navigasi rute dibatalkan');
    notifyListeners();
  }

  Future<void> launchExternalGoogleMaps() async {
    final dest = activeRoute != null
        ? '${activeRoute!.destinationPoint.latitude},${activeRoute!.destinationPoint.longitude}'
        : 'SPBU terdekat';
    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1'
      '&origin=${currentPosition.latitude},${currentPosition.longitude}'
      '&destination=${Uri.encodeComponent(dest)}&travelmode=driving',
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> dialPhoneNumber(String number) async {
    final cleaned = number.replaceAll(RegExp(r'[^0-9+*#]'), '');
    if (cleaned.isEmpty) {
      showToast('Masukkan nomor telepon terlebih dahulu');
      return;
    }
    final uri = Uri(scheme: 'tel', path: cleaned);
    final ok = await launchUrl(uri);
    if (!ok) {
      showToast('Memanggil $cleaned...');
    }
  }

  // ---------------------------------------------------------------------------
  // ANDROID MEDIASESSION + ZERO-AD DEMO PLAYER
  // ---------------------------------------------------------------------------
  Future<void> refreshAndroidMediaPermission() async {
    if (!isAndroidPlatform) return;
    try {
      final granted =
          await _mediaChannel.invokeMethod<bool>('isPermissionGranted') ??
              false;
      androidMediaPermissionGranted = granted;
      if (granted) {
        await _pollAndroidMedia();
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> openAndroidMediaPermissionSettings() async {
    if (!isAndroidPlatform) {
      showToast('Android MediaSession aktif otomatis saat dijalankan di HP Android');
      return;
    }
    try {
      await _mediaChannel.invokeMethod('openPermissionSettings');
      showToast('Aktifkan "TanCarPlay Media Control" lalu kembali ke aplikasi');
    } catch (_) {
      showToast('Buka Pengaturan > Akses Notifikasi > TanCarPlay');
    }
  }

  Future<void> _pollAndroidMedia() async {
    try {
      final raw = await _mediaChannel.invokeMethod<Map<dynamic, dynamic>>(
        'getActiveMedia',
        {'lastArtKey': _lastNativeArtKey},
      );
      if (raw == null) {
        _nativeNowPlaying = null;
        _lastNativeArtKey = null;
        _cachedNativeArtBytes = null;
        return;
      }

      final title = raw['title']?.toString() ?? '';
      if (title.isEmpty) {
        _nativeNowPlaying = null;
        _lastNativeArtKey = null;
        _cachedNativeArtBytes = null;
        return;
      }

      final pkg = raw['packageName']?.toString() ?? '';
      final artKey = raw['artKey']?.toString();
      final artUnchanged = raw['artUnchanged'] == true;
      Uint8List? artBytes;
      if (artUnchanged && artKey != null && artKey == _lastNativeArtKey) {
        artBytes = _cachedNativeArtBytes;
      } else {
        final artB64 = raw['artBase64']?.toString();
        if (artB64 != null && artB64.isNotEmpty) {
          try {
            artBytes = base64Decode(artB64);
          } catch (_) {}
        }
        _lastNativeArtKey = artKey;
        _cachedNativeArtBytes = artBytes;
      }

      final posMs = ((raw['positionMs'] as num?) ?? 0).toInt();
      final durMs = math.max(1000, ((raw['durationMs'] as num?) ?? 180000).toInt());
      _nativeElapsedMs = posMs.clamp(0, durMs);
      _nativeSyncWallTime = DateTime.now();

      // Parse real queue items from Android MediaController.queue
      final rawQueue = raw['queue'];
      final List<MediaQueueEntry> parsedQueue = [];
      if (rawQueue is List) {
        for (final item in rawQueue) {
          if (item is Map) {
            final qTitle = item['title']?.toString() ?? '';
            if (qTitle.isEmpty) continue;
            parsedQueue.add(
              MediaQueueEntry(
                queueId: ((item['queueId'] as num?) ?? -1).toInt(),
                title: qTitle,
                artist: item['artist']?.toString() ?? '',
                isCurrent: item['isCurrent'] == true,
              ),
            );
          }
        }
      }
      nativeQueue = parsedQueue;

      final artistName = raw['artist']?.toString() ?? 'Unknown Artist';
      final isPlayingNow = raw['isPlaying'] == true;
      final (c1, c2, label) = _styleForMediaPackage(pkg);
      _nativeNowPlaying = MediaNowPlaying(
        title: title,
        artist: artistName,
        album: raw['album']?.toString() ?? '',
        sourceLabel: label,
        isPlaying: isPlayingNow,
        elapsedSec: (posMs / 1000).floor(),
        durationSec: math.max(1, (durMs / 1000).floor()),
        primaryColor: c1,
        secondaryColor: c2,
        isNativeSession: true,
        artBytes: artBytes,
      );

      // Record real track into session history (useful when apps like Spotify hide queue)
      if (sessionHistory.isEmpty ||
          sessionHistory.first.title.toLowerCase() != title.toLowerCase()) {
        sessionHistory.removeWhere(
          (e) => e.title.toLowerCase() == title.toLowerCase(),
        );
        sessionHistory.insert(
          0,
          MediaQueueEntry(
            queueId: -1,
            title: title,
            artist: artistName,
            isCurrent: true,
          ),
        );
        if (sessionHistory.length > 20) {
          sessionHistory.removeLast();
        }
      }

      _syncLyricsIfTrackChanged();

      // Only rebuild full UI if track/play-state/queue actually changed;
      // otherwise only bump lightweight playbackTick!
      final sig = '$title|$artistName|$isPlayingNow|${parsedQueue.length}';
      if (sig != _lastPolledSignature) {
        _lastPolledSignature = sig;
        notifyListeners();
      } else {
        playbackTick.value++;
      }
    } catch (_) {}
  }

  Future<void> skipToQueueItem(int queueId) async {
    if (queueId < 0 || !isAndroidPlatform) return;
    try {
      await _mediaChannel.invokeMethod('skipToQueueItem', {'queueId': queueId});
      Future.delayed(const Duration(milliseconds: 350), _pollAndroidMedia);
    } catch (_) {}
  }

  String _lyricPrefSuffix(String key) {
    return key.replaceAll(RegExp(r'[^a-z0-9]'), '_');
  }

  Future<void> adjustLyricOffsetMs(int deltaMs) async {
    lyricOffsetMs = (lyricOffsetMs + deltaMs).clamp(-30000, 30000);
    playbackTick.value++;
    notifyListeners();
    if (_lastLyricsKey.isNotEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt(
          'cp_lyr_off_${_lyricPrefSuffix(_lastLyricsKey)}',
          lyricOffsetMs,
        );
      } catch (_) {}
    }
  }

  Future<void> resetLyricOffset() async {
    if (lyricOffsetMs == 0) return;
    lyricOffsetMs = 0;
    playbackTick.value++;
    showToast('Offset lirik direset ke 0.0s');
    notifyListeners();
    if (_lastLyricsKey.isNotEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove('cp_lyr_off_${_lyricPrefSuffix(_lastLyricsKey)}');
      } catch (_) {}
    }
  }

  Future<void> cycleLyricsCandidate() async {
    if (lyricsCandidates.length <= 1) return;
    selectedLyricsIndex = (selectedLyricsIndex + 1) % lyricsCandidates.length;
    final cand = lyricsCandidates[selectedLyricsIndex];
    playbackTick.value++;
    showToast(
      'Versi lirik ${selectedLyricsIndex + 1}/${lyricsCandidates.length} (${cand.shortDuration})',
    );
    notifyListeners();
    if (_lastLyricsKey.isNotEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt(
          'cp_lyr_id_${_lyricPrefSuffix(_lastLyricsKey)}',
          cand.id,
        );
      } catch (_) {}
    }
  }

  Future<void> _syncLyricsIfTrackChanged() async {
    final media = nowPlaying;
    final key = '${media.title.trim().toLowerCase()}|${media.artist.trim().toLowerCase()}';
    if (key == _lastLyricsKey || media.title.trim().isEmpty) return;

    _lastLyricsKey = key;
    isLoadingLyrics = true;
    lyricsCandidates = const [];
    selectedLyricsIndex = 0;
    lyricOffsetMs = 0;
    notifyListeners();

    int? savedCandidateId;
    try {
      final prefs = await SharedPreferences.getInstance();
      final suffix = _lyricPrefSuffix(key);
      lyricOffsetMs = prefs.getInt('cp_lyr_off_$suffix') ?? 0;
      savedCandidateId = prefs.getInt('cp_lyr_id_$suffix');
    } catch (_) {}

    final candidates = await LyricsService.fetchCandidates(
      title: media.title,
      artist: media.artist,
      album: media.album,
      durationSec: media.durationSec,
    );

    if (_lastLyricsKey != key) return;
    lyricsCandidates = candidates;
    if (savedCandidateId != null && candidates.isNotEmpty) {
      final foundIdx = candidates.indexWhere((c) => c.id == savedCandidateId);
      if (foundIdx >= 0) selectedLyricsIndex = foundIdx;
    }
    isLoadingLyrics = false;
    playbackTick.value++;
    notifyListeners();
  }

  (Color, Color, String) _styleForMediaPackage(String pkg) {
    final lower = pkg.toLowerCase();
    if (lower.contains('spotify')) {
      return (const Color(0xFF1ED760), const Color(0xFF064E3B), 'Spotify • MediaSession');
    }
    if (lower.contains('youtube')) {
      return (const Color(0xFFFF3B30), const Color(0xFF450A0A), 'YT Music • MediaSession');
    }
    if (lower.contains('apple')) {
      return (const Color(0xFFFA2D48), const Color(0xFF4C0519), 'Apple Music');
    }
    if (lower.contains('poweramp') || lower.contains('musicolet') || lower.contains('music')) {
      return (const Color(0xFF0A84FF), const Color(0xFF1E1B4B), 'Pemutar Lokal');
    }
    return (const Color(0xFF38BDF8), const Color(0xFF1E293B), 'Android Media');
  }

  Future<void> togglePlayPause() async {
    if (_nativeNowPlaying != null) {
      await _mediaChannel.invokeMethod('playPause');
      Future.delayed(const Duration(milliseconds: 250), _pollAndroidMedia);
      return;
    }
    _demoPlaying = !_demoPlaying;
    notifyListeners();
  }

  Future<void> playMusic() async {
    if (_nativeNowPlaying != null) {
      await _mediaChannel.invokeMethod('play');
      Future.delayed(const Duration(milliseconds: 250), _pollAndroidMedia);
      return;
    }
    if (!_demoPlaying) {
      _demoPlaying = true;
      notifyListeners();
    }
  }

  Future<void> pauseMusic() async {
    if (_nativeNowPlaying != null) {
      await _mediaChannel.invokeMethod('pause');
      Future.delayed(const Duration(milliseconds: 250), _pollAndroidMedia);
      return;
    }
    if (_demoPlaying) {
      _demoPlaying = false;
      notifyListeners();
    }
  }

  Future<void> nextTrack() async {
    if (_nativeNowPlaying != null) {
      await _mediaChannel.invokeMethod('next');
      Future.delayed(const Duration(milliseconds: 350), _pollAndroidMedia);
      return;
    }
    _advanceDemoTrack(1);
    notifyListeners();
  }

  Future<void> previousTrack() async {
    if (_nativeNowPlaying != null) {
      await _mediaChannel.invokeMethod('previous');
      Future.delayed(const Duration(milliseconds: 350), _pollAndroidMedia);
      return;
    }
    _advanceDemoTrack(-1);
    notifyListeners();
  }

  Future<void> seekTrackRatio(double ratio) async {
    final clamped = ratio.clamp(0.0, 1.0);
    if (_nativeNowPlaying != null) {
      final targetMs = (_nativeNowPlaying!.durationSec * 1000 * clamped).round();
      await seekToMs(targetMs);
      return;
    }
    final tr = demoTracks[_demoTrackIdx];
    _demoElapsedMs = (tr.durationSec * 1000 * clamped).round();
    notifyListeners();
  }

  Future<void> seekToMs(int positionMs) async {
    final safeMs = math.max(0, positionMs);
    if (_nativeNowPlaying != null) {
      _nativeElapsedMs = safeMs;
      _nativeSyncWallTime = DateTime.now();
      notifyListeners();
      await _mediaChannel.invokeMethod('seekTo', {'positionMs': safeMs});
      Future.delayed(const Duration(milliseconds: 250), _pollAndroidMedia);
      return;
    }
    _demoElapsedMs = safeMs;
    notifyListeners();
  }

  void selectDemoTrack(int index) {
    useNativeMediaSession = false;
    _nativeNowPlaying = null;
    _demoTrackIdx = index.clamp(0, demoTracks.length - 1);
    _demoElapsedMs = 0;
    _demoPlaying = true;
    _syncLyricsIfTrackChanged();
    notifyListeners();
  }

  void toggleShuffle() {
    shuffleEnabled = !shuffleEnabled;
    showToast(shuffleEnabled ? 'Acak lagu aktif' : 'Acak lagu nonaktif');
    notifyListeners();
  }

  void toggleRepeat() {
    repeatEnabled = !repeatEnabled;
    showToast(repeatEnabled ? 'Ulangi lagu aktif' : 'Ulangi lagu nonaktif');
    notifyListeners();
  }

  void _advanceDemoTrack(int delta) {
    if (shuffleEnabled && demoTracks.length > 1) {
      final rnd = math.Random();
      int next = _demoTrackIdx;
      while (next == _demoTrackIdx) {
        next = rnd.nextInt(demoTracks.length);
      }
      _demoTrackIdx = next;
    } else {
      _demoTrackIdx =
          (_demoTrackIdx + delta + demoTracks.length) % demoTracks.length;
    }
    _demoElapsedMs = 0;
    _demoPlaying = true;
    _syncLyricsIfTrackChanged();
  }

  String get compassLabel {
    const dirs = ['U', 'TL', 'T', 'TG', 'S', 'BD', 'B', 'BL'];
    final idx = (((headingDeg % 360) + 360) % 360 / 45).round() % 8;
    return dirs[idx];
  }

  static String formatDuration(int seconds) {
    final safe = math.max(0, seconds);
    final m = safe ~/ 60;
    final s = (safe % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  void dispose() {
    _engineTimer?.cancel();
    _lyricTickTimer?.cancel();
    _toastTimer?.cancel();
    _waBannerTimer?.cancel();
    _gpsSub?.cancel();
    if (isAndroidPlatform) {
      _whatsappChannel.setMethodCallHandler(null);
    }
    playbackTick.dispose();
    super.dispose();
  }
}
