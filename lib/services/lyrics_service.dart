import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/song.dart';
import 'monochrome_api.dart';

class LyricsData {
  final String text;
  final String? copyright;
  const LyricsData({required this.text, this.copyright});
}

class LyricsService {
  static const _baseUrl = 'https://www.jiosaavn.com/api.php';
  final MonochromeApi _api = MonochromeApi();

  Future<LyricsData> fetch(Song song) async {
    var lyricsId = song.lyricsId;
    lyricsId ??= await _api.fetchLyricsId(song.id);
    if (lyricsId == null || lyricsId.trim().isEmpty) {
      throw StateError('Lyrics are not available for this song.');
    }

    final uri = Uri.parse(_baseUrl).replace(queryParameters: {
      '__call': 'lyrics.getLyrics',
      'lyrics_id': lyricsId,
      'ctx': 'web6dot0',
      'api_version': '4',
      '_format': 'json',
      '_marker': '0',
      'cc': 'in',
    });
    final response = await http.get(uri, headers: const {'User-Agent': 'Mozilla/5.0'})
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw StateError('Unable to load lyrics right now.');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map) throw StateError('Lyrics response was invalid.');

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
    if (text.isEmpty) throw StateError('Lyrics are not available for this song.');
    return LyricsData(text: text, copyright: copyright);
  }

  String _firstText(Map<String, dynamic> map, Iterable<String> keys) {
    for (final key in keys) {
      final value = map[key];
      if (value is String && value.trim().isNotEmpty) return value;
    }
    return '';
  }

  String _clean(String value) => value
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .trim();
}
