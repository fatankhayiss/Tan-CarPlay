import 'dart:convert';

import 'package:http/http.dart' as http;

class LyricLine {
  const LyricLine({required this.timestampMs, required this.text});

  final int timestampMs;
  final String text;
}

class LyricsResult {
  const LyricsResult({
    required this.lines,
    required this.isSynced,
  });

  final List<LyricLine> lines;
  final bool isSynced;

  bool get isEmpty => lines.isEmpty;

  /// Returns the index of the active lyric line for [positionMs],
  /// or -1 if before the first timestamped line.
  int activeIndexAt(int positionMs) {
    if (lines.isEmpty) return -1;
    if (!isSynced) return 0;

    // Slight +220ms anticipation feels natural when glancing/singing along
    final target = positionMs + 220;
    int low = 0;
    int high = lines.length - 1;
    int result = -1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      if (lines[mid].timestampMs <= target) {
        result = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return result;
  }
}

class LyricsCandidate {
  const LyricsCandidate({
    required this.id,
    required this.trackName,
    required this.artistName,
    required this.albumName,
    required this.durationSec,
    required this.result,
  });

  final int id;
  final String trackName;
  final String artistName;
  final String albumName;
  final int? durationSec;
  final LyricsResult result;

  String get shortDuration {
    final d = durationSec;
    if (d == null || d <= 0) return '--:--';
    final m = d ~/ 60;
    final s = (d % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

/// Fetches free, ad-free, timestamped (.lrc) lyrics from LRCLIB using:
/// 1) Exact match `/api/get` with track + artist + album + duration
/// 2) Multi-candidate `/api/search` sorted by synced availability & closest duration
/// so users can also switch between Studio / Live / Video versions in 1 tap.
class LyricsService {
  static final Map<String, List<LyricsCandidate>> _cache = {};
  static const _headers = {'User-Agent': 'TanCarPlay/1.0 (Flutter CarPlay)'};

  static String cleanQuery(String raw) {
    return raw
        .replaceAll(RegExp(r'\([^)]*\)'), '')
        .replaceAll(RegExp(r'\[[^\]]*\]'), '')
        .replaceAll(
          RegExp(
            r'\b(feat\.?|ft\.?|official|music video|lyric|audio|live)\b',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static Future<List<LyricsCandidate>> fetchCandidates({
    required String title,
    required String artist,
    String album = '',
    int? durationSec,
  }) async {
    final cleanTitle = cleanQuery(title);
    final cleanArtist = cleanQuery(artist.split(',').first);
    final cleanAlbum = cleanQuery(album);
    if (cleanTitle.isEmpty) return const [];

    final cacheKey =
        '${cleanTitle.toLowerCase()}|${cleanArtist.toLowerCase()}|${durationSec ?? 0}';
    if (_cache.containsKey(cacheKey)) {
      return _cache[cacheKey]!;
    }

    final Map<int, LyricsCandidate> byId = {};
    int? exactId;

    // 1. Try LRCLIB Exact Match `/api/get` first (matches album + exact duration!)
    if (cleanArtist.isNotEmpty && durationSec != null && durationSec > 0) {
      try {
        final getUri = Uri.https('lrclib.net', '/api/get', {
          'track_name': cleanTitle,
          'artist_name': cleanArtist,
          if (cleanAlbum.isNotEmpty) 'album_name': cleanAlbum,
          'duration': '$durationSec',
        });
        final res = await http
            .get(getUri, headers: _headers)
            .timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) {
          final item = jsonDecode(res.body);
          if (item is Map<String, dynamic>) {
            final cand = _parseCandidate(item);
            if (cand != null) {
              byId[cand.id] = cand;
              exactId = cand.id;
            }
          }
        }
      } catch (_) {}
    }

    // 2. Collect alternative versions via `/api/search`
    try {
      final searchUri = Uri.https('lrclib.net', '/api/search', {
        'track_name': cleanTitle,
        if (cleanArtist.isNotEmpty) 'artist_name': cleanArtist,
      });
      await _collectFromSearch(searchUri, byId);

      if (byId.isEmpty && cleanArtist.isNotEmpty) {
        final broadUri = Uri.https('lrclib.net', '/api/search', {
          'q': '$cleanTitle $cleanArtist',
        });
        await _collectFromSearch(broadUri, byId);
      }

      if (byId.isEmpty) {
        final titleOnlyUri = Uri.https('lrclib.net', '/api/search', {
          'track_name': cleanTitle,
        });
        await _collectFromSearch(titleOnlyUri, byId);
      }
    } catch (_) {}

    final list = byId.values.toList();
    list.sort((a, b) {
      // 1. Prefer synced lyrics over plain lyrics
      if (a.result.isSynced != b.result.isSynced) {
        return a.result.isSynced ? -1 : 1;
      }
      // 2. Prefer exact `/api/get` match first
      if (exactId != null) {
        if (a.id == exactId) return -1;
        if (b.id == exactId) return 1;
      }
      // 3. Sort by closest duration difference to the playing track
      if (durationSec != null && durationSec > 0) {
        final diffA =
            a.durationSec != null ? (a.durationSec! - durationSec).abs() : 9999;
        final diffB =
            b.durationSec != null ? (b.durationSec! - durationSec).abs() : 9999;
        if (diffA != diffB) return diffA.compareTo(diffB);
      }
      return b.result.lines.length.compareTo(a.result.lines.length);
    });

    final capped = list.take(8).toList();
    _cache[cacheKey] = capped;
    return capped;
  }

  static Future<void> _collectFromSearch(
    Uri uri,
    Map<int, LyricsCandidate> target,
  ) async {
    final res = await http
        .get(uri, headers: _headers)
        .timeout(const Duration(seconds: 7));
    if (res.statusCode != 200) return;
    final decoded = jsonDecode(res.body);
    if (decoded is! List) return;

    for (final raw in decoded) {
      if (raw is! Map<String, dynamic>) continue;
      final cand = _parseCandidate(raw);
      if (cand != null && !target.containsKey(cand.id)) {
        target[cand.id] = cand;
      }
    }
  }

  static LyricsCandidate? _parseCandidate(Map<String, dynamic> item) {
    final id = (item['id'] as num?)?.toInt() ?? item.hashCode;
    final synced = item['syncedLyrics']?.toString().trim() ?? '';
    final plain = item['plainLyrics']?.toString().trim() ?? '';
    final dur = (item['duration'] as num?)?.round();
    final track = item['trackName']?.toString().trim() ?? '';
    final artist = item['artistName']?.toString().trim() ?? '';
    final album = item['albumName']?.toString().trim() ?? '';

    if (synced.isNotEmpty) {
      final parsed = parseLrc(synced);
      if (parsed.isNotEmpty) {
        return LyricsCandidate(
          id: id,
          trackName: track,
          artistName: artist,
          albumName: album,
          durationSec: dur,
          result: LyricsResult(lines: parsed, isSynced: true),
        );
      }
    }

    if (plain.isNotEmpty) {
      final rawLines = plain
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .map((e) => LyricLine(timestampMs: 0, text: e))
          .toList();
      if (rawLines.isNotEmpty) {
        return LyricsCandidate(
          id: id,
          trackName: track,
          artistName: artist,
          albumName: album,
          durationSec: dur,
          result: LyricsResult(lines: rawLines, isSynced: false),
        );
      }
    }

    return null;
  }

  static List<LyricLine> parseLrc(String lrc) {
    final tagRegex = RegExp(r'\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]');
    final List<LyricLine> out = [];

    for (final rawLine in lrc.split('\n')) {
      final matches = tagRegex.allMatches(rawLine).toList();
      if (matches.isEmpty) continue;

      final text = rawLine.replaceAll(tagRegex, '').trim();
      if (text.isEmpty) continue;

      for (final m in matches) {
        final min = int.tryParse(m.group(1) ?? '0') ?? 0;
        final sec = int.tryParse(m.group(2) ?? '0') ?? 0;
        final fracRaw = m.group(3) ?? '0';
        final ms = fracRaw.length == 3
            ? (int.tryParse(fracRaw) ?? 0)
            : fracRaw.length == 2
                ? (int.tryParse(fracRaw) ?? 0) * 10
                : (int.tryParse(fracRaw) ?? 0) * 100;

        final totalMs = (min * 60 + sec) * 1000 + ms;
        out.add(LyricLine(timestampMs: totalMs, text: text));
      }
    }

    out.sort((a, b) => a.timestampMs.compareTo(b.timestampMs));
    return out;
  }
}
