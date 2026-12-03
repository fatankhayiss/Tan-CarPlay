import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/secrets.local.dart';
import '../state/carplay_controller.dart';

class AgnesChatMessage {
  const AgnesChatMessage({
    required this.role,
    required this.content,
    required this.timestamp,
    this.isError = false,
  });

  final String role;
  final String content;
  final DateTime timestamp;
  final bool isError;
}

class AgnesActionResult {
  const AgnesActionResult({
    required this.spokenText,
    this.executedLabel,
  });

  final String spokenText;
  final String? executedLabel;
}

/// OpenAI-compatible voice co-pilot client for Agnes AI (`https://apihub.agnes-ai.com/v1`).
/// Supports `agnes-3.0-flash` and `agnes-2.5-flash` plus live CarPlay actions:
/// - Music control (next / previous / pause / play)
/// - Live time & real-time Open-Meteo weather for ANY city asked by voice
/// - Navigation route search & tab switching
class AgnesAiService {
  static const List<String> availableModels = [
    'agnes-3.0-flash',
    'agnes-2.5-flash',
  ];

  static const String _prefKeyApiKey = 'cp_agnes_api_key';
  static const String _prefKeyModel = 'cp_agnes_model';
  static const String _defineApiKey = String.fromEnvironment('AGNES_API_KEY');

  static Future<String> resolveApiKey() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefKeyApiKey)?.trim() ?? '';
      if (saved.isNotEmpty) return saved;
    } catch (_) {}

    if (_defineApiKey.trim().isNotEmpty) {
      return _defineApiKey.trim();
    }

    return LocalSecrets.agnesApiKey.trim();
  }

  static Future<void> saveRuntimeApiKey(String key) async {
    final prefs = await SharedPreferences.getInstance();
    final cleaned = key.trim();
    if (cleaned.isEmpty) {
      await prefs.remove(_prefKeyApiKey);
    } else {
      await prefs.setString(_prefKeyApiKey, cleaned);
    }
  }

  static Future<String> loadPreferredModel() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefKeyModel);
      if (saved != null && availableModels.contains(saved)) {
        return saved;
      }
    } catch (_) {}
    return LocalSecrets.defaultAgnesModel;
  }

  static Future<void> savePreferredModel(String model) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKeyModel, model);
    } catch (_) {}
  }

  /// Sends voice transcript to Agnes AI, executes any CarPlay command tags,
  /// resolves real-time city weather when requested, and returns clean spoken text.
  static Future<AgnesActionResult> askAndExecute({
    required List<AgnesChatMessage> history,
    required String model,
    required CarPlayController carPlay,
  }) async {
    final apiKey = await resolveApiKey();
    if (apiKey.isEmpty) {
      throw const AgnesApiException(
        'API Key Tan! AI belum diisi. Isi di file secrets.local.dart atau ketuk ikon kunci.',
      );
    }

    final rawReply = await _callCompletions(
      apiKey: apiKey,
      model: model,
      history: history,
      carPlay: carPlay,
    );

    // Parse & execute embedded CarPlay action tags (e.g. [[NEXT_TRACK]], [[WEATHER:Bandung]])
    final tagRegex = RegExp(r'\[\[([A-Z_]+)(?::([^\]]+))?\]\]');
    final matches = tagRegex.allMatches(rawReply).toList();
    String cleanSpeech = rawReply
        .replaceAll(tagRegex, '')
        .replaceAll(RegExp(r'[*_`#]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    String? executedLabel;
    String? requestedWeatherCity;

    for (final m in matches) {
      final cmd = (m.group(1) ?? '').toUpperCase();
      final arg = (m.group(2) ?? '').trim();

      switch (cmd) {
        case 'NEXT_TRACK':
          await carPlay.nextTrack();
          executedLabel = 'Ganti ke lagu selanjutnya';
          break;
        case 'PREV_TRACK':
          await carPlay.previousTrack();
          executedLabel = 'Kembali ke lagu sebelumnya';
          break;
        case 'PAUSE_MUSIC':
          await carPlay.pauseMusic();
          executedLabel = 'Musik dijeda';
          break;
        case 'PLAY_MUSIC':
          await carPlay.playMusic();
          executedLabel = 'Musik dilanjutkan';
          break;
        case 'NAVIGATE':
          if (arg.isNotEmpty) {
            carPlay.switchTab(CarPlayTab.maps);
            carPlay.searchAndRoute(arg);
            executedLabel = 'Navigasi ke $arg';
          }
          break;
        case 'OPEN_TAB':
          final target = arg.toLowerCase();
          if (target == 'maps' || target == 'peta') {
            carPlay.switchTab(CarPlayTab.maps);
            executedLabel = 'Membuka Peta';
          } else if (target == 'media' || target == 'musik') {
            carPlay.switchTab(CarPlayTab.media);
            executedLabel = 'Membuka Musik';
          } else if (target == 'phone' || target == 'telepon') {
            carPlay.switchTab(CarPlayTab.phone);
            executedLabel = 'Membuka Telepon';
          } else if (target == 'whatsapp' || target == 'wa') {
            carPlay.switchTab(CarPlayTab.whatsapp);
            executedLabel = 'Membuka WhatsApp';
          } else if (target == 'youtube' || target == 'yt') {
            carPlay.switchTab(CarPlayTab.youtube);
            executedLabel = 'Membuka YouTube';
          } else if (target == 'apps' || target == 'menu') {
            carPlay.switchTab(CarPlayTab.apps);
            executedLabel = 'Membuka Menu';
          } else {
            carPlay.switchTab(CarPlayTab.dashboard);
            executedLabel = 'Kembali ke Dashboard';
          }
          break;
        case 'MAP_THEME':
          final wantDark = arg.toLowerCase().contains('dark') ||
              arg.toLowerCase().contains('gelap') ||
              arg.toLowerCase().contains('malam');
          if (carPlay.darkMap != wantDark) {
            carPlay.toggleDarkMap();
          }
          executedLabel = wantDark ? 'Peta mode malam' : 'Peta mode siang';
          break;
        case 'WEATHER':
          if (arg.isNotEmpty) {
            requestedWeatherCity = arg;
          }
          break;
      }
    }

    // Real-time city weather tool resolution via Open-Meteo (zero hallucination!)
    if (requestedWeatherCity != null) {
      final liveWeather = await CarPlayController.fetchLiveWeatherSummaryForCity(
        requestedWeatherCity,
      );
      if (liveWeather != null) {
        executedLabel = 'Cuaca $requestedWeatherCity';
        cleanSpeech = liveWeather;
      } else if (cleanSpeech.isEmpty) {
        cleanSpeech =
            'Maaf, aku belum berhasil menemukan data cuaca untuk $requestedWeatherCity saat ini.';
      }
    }

    if (cleanSpeech.isEmpty) {
      cleanSpeech = executedLabel != null ? 'Siap, $executedLabel.' : 'Siap!';
    }

    return AgnesActionResult(
      spokenText: cleanSpeech,
      executedLabel: executedLabel,
    );
  }

  static Future<String> _callCompletions({
    required String apiKey,
    required String model,
    required List<AgnesChatMessage> history,
    required CarPlayController carPlay,
  }) async {
    final baseUrl = LocalSecrets.agnesBaseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$baseUrl/chat/completions');

    final media = carPlay.nowPlaying;
    final route = carPlay.activeRoute;
    final locLabel = carPlay.weatherRegion.isNotEmpty
        ? '${carPlay.weatherCity}, ${carPlay.weatherRegion}'
        : carPlay.weatherCity;

    final systemPrompt = '''
Kamu adalah Tan! AI ("Your Assistant on the Road"), asisten suara pintar bawaan aplikasi Tan-CarPlay.
Aturan jati diri (WAJIB DIPATUHI):
- Namamu adalah Tan! AI, asisten berkendara resmi dari Tan-CarPlay.
- Jika pengguna bertanya siapa kamu, siapa yang membuatmu, atau menggunakan AI/model apa, jawab dengan ramah bahwa kamu adalah Tan! AI, asisten pintar bawaan Tan-CarPlay yang siap menemani perjalanan di jalan.
- JANGAN PERNAH menyebut nama Agnes, Agnes AI, OpenAI, GPT, Gemini, Claude, LLM, atau nama penyedia/model pihak ketiga mana pun dalam situasi apa pun.

Aturan berbicara:
- Jawab dengan bahasa Indonesia yang natural, ramah, hangat, dan SINGKAT (1 sampai 2 kalimat saja) karena akan langsung dibacakan dengan suara (TTS).
- JANGAN gunakan simbol markdown (*, #, _, bullet list) atau emoji.
- Data real-time saat ini:
  * Waktu sekarang: ${carPlay.fullIndonesianDateTimeText}
  * Lokasi GPS sekarang: $locLabel
  * Cuaca lokasi sekarang: ${carPlay.weatherTempC} derajat Celsius, ${carPlay.weatherCondition}
  * Kecepatan: ${carPlay.speedKmh.round()} km per jam
  * Musik aktif: "${media.title}" oleh ${media.artist} (${media.isPlaying ? 'sedang diputar' : 'dijeda'})
  * Navigasi aktif: ${route != null ? 'Menuju ${route.destinationName}, ${route.distanceKm.toStringAsFixed(1)} km, sekitar ${route.durationMin} menit' : 'Tidak ada rute aktif'}

Kemampuan AKSI (tambahkan TEPAT satu tag perintah di akhir jawaban HANYA jika pengguna meminta aksi tersebut):
- Ganti lagu / next / lagu selanjutnya / lewati lagu: [[NEXT_TRACK]]
- Lagu sebelumnya / balik lagu tadi: [[PREV_TRACK]]
- Jeda / pause / matikan musik sementara: [[PAUSE_MUSIC]]
- Putar / lanjutkan musik: [[PLAY_MUSIC]]
- Cari rute / arahkan ke suatu tempat: [[NAVIGATE:nama tempat]]
- Buka layar tertentu: [[OPEN_TAB:dashboard]] atau [[OPEN_TAB:maps]] atau [[OPEN_TAB:media]] atau [[OPEN_TAB:phone]] atau [[OPEN_TAB:whatsapp]] atau [[OPEN_TAB:youtube]] atau [[OPEN_TAB:apps]]
- Ubah mode peta gelap/terang: [[MAP_THEME:dark]] atau [[MAP_THEME:light]]
- Jika pengguna menanyakan suhu atau cuaca di KOTA LAIN (bukan lokasi GPS sekarang), WAJIB sertakan: [[WEATHER:nama kota]]
''';

    final recentHistory = history.length > 10
        ? history.sublist(history.length - 10)
        : history;

    final messagesPayload = <Map<String, String>>[
      {'role': 'system', 'content': systemPrompt},
      for (final msg in recentHistory)
        if (!msg.isError) {'role': msg.role, 'content': msg.content},
    ];

    final response = await http
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $apiKey',
          },
          body: jsonEncode({
            'model': model,
            'messages': messagesPayload,
            'temperature': 0.65,
            'max_tokens': 240,
          }),
        )
        .timeout(const Duration(seconds: 22));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      String detail = 'HTTP ${response.statusCode}';
      try {
        final errJson = jsonDecode(response.body);
        if (errJson is Map && errJson['error'] is Map) {
          detail = errJson['error']['message']?.toString() ?? detail;
        }
      } catch (_) {}
      detail = detail.replaceAll(RegExp(r'agnes', caseSensitive: false), 'Tan! AI');
      throw AgnesApiException('Tan! AI gagal merespons ($detail)');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final choices = data['choices'] as List<dynamic>?;
    if (choices == null || choices.isEmpty) {
      throw const AgnesApiException('Respons kosong dari Tan! AI.');
    }

    final first = choices.first as Map<String, dynamic>;
    final message = first['message'] as Map<String, dynamic>?;
    final content = message?['content']?.toString().trim() ?? '';
    if (content.isEmpty) {
      throw const AgnesApiException('Tan! AI tidak mengembalikan balasan.');
    }
    return content;
  }
}

class AgnesApiException implements Exception {
  const AgnesApiException(this.message);
  final String message;

  @override
  String toString() => message;
}
