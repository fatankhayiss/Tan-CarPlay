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

import '../services/lyrics_service.dart';
import '../theme/carplay_theme.dart';

enum CarPlayTab { dashboard, maps, media, phone, whatsapp, youtube, apps }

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

class NavigationRouteInfo {
  const NavigationRouteInfo({
    required this.destinationName,
    required this.destinationPoint,
    required this.polyline,
    required this.distanceKm,
    required this.durationMin,
    required this.nextInstruction,
  });

  final String destinationName;
  final LatLng destinationPoint;
  final List<LatLng> polyline;
  final double distanceKm;
  final int durationMin;
  final String nextInstruction;
}

class CarPlayController extends ChangeNotifier {
  static const MethodChannel _mediaChannel =
      MethodChannel('com.tancarplay/media');
  static const MethodChannel _whatsappChannel =
      MethodChannel('com.tancarplay/whatsapp');
  static const MethodChannel _voiceChannel =
      MethodChannel('com.tancarplay/voice');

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
  GlassQuality glassQuality = GlassQuality.liquid;
  WallpaperPreset wallpaperPreset = WallpaperPreset.dynamicAlbum;
  bool darkMap = true;
  bool headingUp = true;
  bool tilt3D = true;
  bool autoFollowGps = true;
  bool isSearchingRoute = false;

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

  void switchTab(CarPlayTab tab) {
    if (currentTab == tab) return;
    currentTab = tab;
    notifyListeners();
  }

  void toggleDashboardOrApps() {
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
        notifyListeners();
      }, onError: (_) {});
    } catch (_) {}
  }

  /// Reverse-geocodes exact GPS coordinates to the real Indonesian Kecamatan
  /// (e.g. Kalideres, Buahbatu, Bojongsoang) via OpenStreetMap Nominatim.
  Future<void> _reverseGeocodeDistrict(double lat, double lng) async {
    _lastGeocodedPos = LatLng(lat, lng);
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

  /// Searches a destination or nearby POI using OpenStreetMap Nominatim
  /// and fetches a live driving route polyline via OSRM (zero API key required).
  Future<void> searchAndRoute(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;

    isSearchingRoute = true;
    notifyListeners();

    try {
      final lat = currentPosition.latitude;
      final lng = currentPosition.longitude;
      final viewbox = '${lng - 0.15},${lat + 0.15},${lng + 0.15},${lat - 0.15}';

      final geoUri = Uri.parse(
        'https://nominatim.openstreetmap.org/search'
        '?q=${Uri.encodeComponent(trimmed)}&format=json&limit=1&viewbox=$viewbox',
      );
      final geoRes = await http.get(
        geoUri,
        headers: {'User-Agent': 'TanCarPlay/1.0 (Flutter CarPlay Demo)'},
      ).timeout(const Duration(seconds: 8));

      if (geoRes.statusCode != 200) {
        throw Exception('Geocoding failed');
      }

      final geoList = jsonDecode(geoRes.body) as List<dynamic>;
      if (geoList.isEmpty) {
        showToast('Tujuan "$trimmed" tidak ditemukan');
        isSearchingRoute = false;
        notifyListeners();
        return;
      }

      final first = geoList.first as Map<String, dynamic>;
      final destLat = double.parse(first['lat'].toString());
      final destLng = double.parse(first['lon'].toString());
      final destPoint = LatLng(destLat, destLng);
      final shortName =
          (first['display_name']?.toString().split(',').first ?? trimmed)
              .trim();

      // Fetch actual driving route polyline from OSRM
      List<LatLng> routePoints = [currentPosition, destPoint];
      double distKm =
          const Distance().as(LengthUnit.Kilometer, currentPosition, destPoint);
      int durMin = math.max(2, (distKm / 0.55).round());
      String instruction = 'Ikuti jalur menuju $shortName';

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
            durMin = math.max(1, (((r0['duration'] as num).toDouble()) / 60.0).round());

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
              if (steps != null && steps.length > 1) {
                final step = steps[1] as Map<String, dynamic>;
                final road = (step['name']?.toString() ?? '').trim();
                final modifier =
                    (step['maneuver']?['modifier']?.toString() ?? '').trim();
                instruction = _formatIndonesianManeuver(modifier, road);
              }
            }
          }
        }
      } catch (_) {}

      activeRoute = NavigationRouteInfo(
        destinationName: shortName,
        destinationPoint: destPoint,
        polyline: routePoints,
        distanceKm: distKm,
        durationMin: durMin,
        nextInstruction: instruction,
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

  void clearRoute() {
    activeRoute = null;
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
