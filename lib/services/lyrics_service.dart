import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/song.dart';
import 'debug_log_service.dart';
import 'monochrome_api.dart';
import 'track_normalizer.dart';

final _lyricsLog = LoopinDebugLogService.instance;

class LyricsData {
  final String text;
  final String? copyright;
  final String? source;

  const LyricsData({
    required this.text,
    this.copyright,
    this.source,
  });
}

class LyricsService {
  static const _jioSaavnBaseUrl = 'https://www.jiosaavn.com/api.php';
  final MonochromeApi _api = MonochromeApi();

  Future<LyricsData> fetch(Song song) async {
    final cleanTitle = TrackNormalizer.normalizeTitle(song.title);
    final cleanArtist = TrackNormalizer.primaryArtist(song.artist);

    // 1. Try JioSaavn official lyrics
    try {
      final jioData = await _fetchJioSaavn(song);
      if (jioData != null && jioData.text.trim().isNotEmpty) {
        _lyricsLog.success('Lyrics fetched from JioSaavn for: ${song.title}');
        return jioData;
      }
    } catch (e) {
      _lyricsLog.info('JioSaavn lyrics lookup failed: $e');
    }

    // 2. Try LRCLIB API (Open Lyrics Database)
    try {
      final lrclibData = await _fetchLrclib(cleanTitle, cleanArtist, song.durationSeconds);
      if (lrclibData != null && lrclibData.text.trim().isNotEmpty) {
        _lyricsLog.success('Lyrics fetched from LRCLIB for: ${song.title}');
        return lrclibData;
      }
    } catch (e) {
      _lyricsLog.info('LRCLIB lyrics lookup failed: $e');
    }

    // 3. Try LRCLIB general search with full title/artist
    try {
      final searchData = await _searchLrclib('${song.title} ${song.artist}');
      if (searchData != null && searchData.text.trim().isNotEmpty) {
        _lyricsLog.success('Lyrics fetched from LRCLIB Search for: ${song.title}');
        return searchData;
      }
    } catch (e) {
      _lyricsLog.info('LRCLIB Search lookup failed: $e');
    }

    // 4. Try lyrics.ovh fallback
    try {
      final ovhData = await _fetchLyricsOvh(cleanArtist, cleanTitle);
      if (ovhData != null && ovhData.text.trim().isNotEmpty) {
        _lyricsLog.success('Lyrics fetched from Lyrics.ovh for: ${song.title}');
        return ovhData;
      }
    } catch (e) {
      _lyricsLog.info('Lyrics.ovh lookup failed: $e');
    }

    throw StateError('Lyrics are not available for "${song.title}".');
  }

  Future<LyricsData?> _fetchJioSaavn(Song song) async {
    var lyricsId = song.lyricsId;
    lyricsId ??= await _api.fetchLyricsId(song.id);
    final targetId = (lyricsId != null && lyricsId.trim().isNotEmpty) ? lyricsId : song.id;

    if (targetId.trim().isEmpty) return null;

    final uri = Uri.parse(_jioSaavnBaseUrl).replace(queryParameters: {
      '__call': 'lyrics.getLyrics',
      'lyrics_id': targetId,
      'ctx': 'web6dot0',
      'api_version': '4',
      '_format': 'json',
      '_marker': '0',
      'cc': 'in',
    });

    final response = await http
        .get(uri, headers: const {'User-Agent': 'Mozilla/5.0'})
        .timeout(const Duration(seconds: 8));

    if (response.statusCode != 200) return null;

    final decoded = jsonDecode(response.body);
    if (decoded is! Map) return null;

    final root = Map<String, dynamic>.from(decoded);
    final rawLyrics = root['lyrics'];
    String text = '';
    String? copyright;

    if (rawLyrics is String) {
      text = rawLyrics;
    } else if (rawLyrics is Map) {
      final lyricsMap = Map<String, dynamic>.from(rawLyrics);
      text = _firstText(lyricsMap, [
        'lyrics', 'text', 'lyrics_text', 'lyrics_html', 'lyrics_body', 'snippet',
      ]);
      copyright = lyricsMap['copyright']?.toString();
    }

    if (text.trim().isEmpty) {
      text = _firstText(root, [
        'lyrics_text', 'lyrics_html', 'lyrics_body', 'text', 'lyrics_snippet',
      ]);
    }

    if (text.trim().isEmpty && root['data'] is Map) {
      text = _firstText(Map<String, dynamic>.from(root['data'] as Map), [
        'lyrics', 'lyrics_text', 'lyrics_html', 'text',
      ]);
    }

    text = _clean(text);
    if (text.isEmpty) return null;
    return LyricsData(text: text, copyright: copyright, source: 'JioSaavn');
  }

  Future<LyricsData?> _fetchLrclib(String title, String artist, int? durationSeconds) async {
    if (title.isEmpty) return null;

    final queryParams = {
      'track_name': title,
      if (artist.isNotEmpty) 'artist_name': artist,
      if (durationSeconds != null && durationSeconds > 0) 'duration': durationSeconds.toString(),
    };

    final uri = Uri.https('lrclib.net', '/api/get', queryParams);
    final response = await http
        .get(uri, headers: const {'User-Agent': 'Loopin/1.0.0 (https://loopin.app)'})
        .timeout(const Duration(seconds: 8));

    if (response.statusCode != 200) return null;

    final decoded = jsonDecode(response.body);
    if (decoded is! Map) return null;

    final plainLyrics = decoded['plainLyrics']?.toString();
    if (plainLyrics != null && plainLyrics.trim().isNotEmpty) {
      return LyricsData(
        text: _clean(plainLyrics),
        copyright: 'Provided by LRCLIB Open Database',
        source: 'LRCLIB',
      );
    }

    final syncedLyrics = decoded['syncedLyrics']?.toString();
    if (syncedLyrics != null && syncedLyrics.trim().isNotEmpty) {
      final parsed = _stripTimecodes(syncedLyrics);
      if (parsed.isNotEmpty) {
        return LyricsData(
          text: _clean(parsed),
          copyright: 'Provided by LRCLIB Open Database',
          source: 'LRCLIB',
        );
      }
    }

    return null;
  }

  Future<LyricsData?> _searchLrclib(String query) async {
    final clean = query.trim();
    if (clean.isEmpty) return null;

    final uri = Uri.https('lrclib.net', '/api/search', {'q': clean});
    final response = await http
        .get(uri, headers: const {'User-Agent': 'Loopin/1.0.0 (https://loopin.app)'})
        .timeout(const Duration(seconds: 8));

    if (response.statusCode != 200) return null;

    final decoded = jsonDecode(response.body);
    if (decoded is! List || decoded.isEmpty) return null;

    for (final item in decoded) {
      if (item is! Map) continue;
      final plain = item['plainLyrics']?.toString();
      if (plain != null && plain.trim().isNotEmpty) {
        return LyricsData(
          text: _clean(plain),
          copyright: 'Provided by LRCLIB Open Database',
          source: 'LRCLIB',
        );
      }

      final synced = item['syncedLyrics']?.toString();
      if (synced != null && synced.trim().isNotEmpty) {
        final parsed = _stripTimecodes(synced);
        if (parsed.isNotEmpty) {
          return LyricsData(
            text: _clean(parsed),
            copyright: 'Provided by LRCLIB Open Database',
            source: 'LRCLIB',
          );
        }
      }
    }

    return null;
  }

  Future<LyricsData?> _fetchLyricsOvh(String artist, String title) async {
    if (artist.isEmpty || title.isEmpty) return null;

    final uri = Uri.https('api.lyrics.ovh', '/v1/$artist/$title');
    final response = await http
        .get(uri, headers: const {'User-Agent': 'Mozilla/5.0'})
        .timeout(const Duration(seconds: 8));

    if (response.statusCode != 200) return null;

    final decoded = jsonDecode(response.body);
    if (decoded is! Map) return null;

    final lyrics = decoded['lyrics']?.toString();
    if (lyrics != null && lyrics.trim().isNotEmpty) {
      return LyricsData(
        text: _clean(lyrics),
        copyright: 'Provided by Lyrics.ovh',
        source: 'Lyrics.ovh',
      );
    }

    return null;
  }

  String _stripTimecodes(String synced) {
    return synced.replaceAll(RegExp(r'\[\d{2}:\d{2}\.\d{2,3}\]'), '').trim();
  }

  String _firstText(Map<String, dynamic> map, Iterable<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value is String && value.trim().isNotEmpty) return value;
    }
    return '';
  }

  String _clean(String value) {
    var cleaned = TrackNormalizer.unescapeHtml(value);
    cleaned = cleaned
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&#039;', "'")
        .trim();
    return cleaned;
  }
}
