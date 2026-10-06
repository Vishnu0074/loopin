import 'dart:convert';
import 'package:dart_des/dart_des.dart';
import 'package:http/http.dart' as http;
import '../models/song.dart';
import 'debug_log_service.dart';

final _debugLog = LoopinDebugLogService.instance;

class MonochromeApi {
  static const _baseUrl = 'https://www.jiosaavn.com/api.php';
  static const _jioSaavnDesKey = '38346591';

  Future<List<Song>> search(String query, {int pages = 2, int limit = 20}) async {
    final clean = query.trim();
    if (clean.isEmpty) return const [];
    final results = <Song>[];
    final seen = <String>{};
    for (var page = 1; page <= pages; page++) {
      final songs = await searchPage(clean, page: page, limit: limit);
      for (final song in songs) {
        if (seen.add(song.id)) results.add(song);
      }
    }
    return results;
  }

  Future<List<Song>> searchPage(String query, {int page = 1, int limit = 20}) async {
    final stopwatch = Stopwatch()..start();
    final clean = query.trim();
    if (clean.isEmpty) return const [];

    try {
      final uri = Uri.parse(_baseUrl).replace(queryParameters: {
        '__call': 'search.getResults',
        'q': clean,
        'n': limit.clamp(1, 50).toString(),
        'p': page.toString(),
        '_format': 'json',
        '_marker': '0',
        'cc': 'in',
        'ctx': 'web6dot0',
        'api_version': '4',
      });
      final response = await http.get(uri, headers: const {'User-Agent': 'Mozilla/5.0'});
      if (response.statusCode != 200) {
        throw Exception('JioSaavn search HTTP ${response.statusCode}');
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) throw const FormatException('JioSaavn search response is not an object');
      final node = decoded['results'];
      final rawResults = node is List
          ? node
          : decoded['songs'] is Map && decoded['songs']['data'] is List
              ? decoded['songs']['data'] as List
              : const [];

      final songs = <Song>[];
      final seen = <String>{};
      for (final raw in rawResults) {
        if (raw is! Map) continue;
        final item = Map<String, dynamic>.from(raw);
        final id = _string(item, 'id');
        final title = _firstString(item, ['song', 'title', 'name']);
        if (id.isEmpty || title.isEmpty || !seen.add(id)) continue;
        final more = item['more_info'] is Map
            ? Map<String, dynamic>.from(item['more_info'] as Map)
            : <String, dynamic>{};
        final artist = _firstString(item, ['primary_artists', 'singers', 'artist', 'subtitle']);
        final album = _firstString(item, ['album']) .isNotEmpty
            ? _firstString(item, ['album'])
            : _string(more, 'album');
        songs.add(Song(
          id: id,
          title: title,
          artist: artist.isEmpty ? 'Unknown Artist' : artist,
          album: album.isEmpty ? null : album,
          imageUrl: _firstString(item, ['image']),
          mediaUrl: '',
          language: _firstString(item, ['language']) .isNotEmpty
              ? _firstString(item, ['language'])
              : _string(more, 'language'),
          durationSeconds: int.tryParse(_firstString(item, ['duration']).isNotEmpty
              ? _firstString(item, ['duration'])
              : _string(more, 'duration')),
          tempo: double.tryParse(_firstString(item, ['tempo']).isNotEmpty
              ? _firstString(item, ['tempo'])
              : _firstString(more, ['tempo', 'bpm'])),
          lyricsId: _firstString(item, ['lyrics_id']).isNotEmpty
              ? _firstString(item, ['lyrics_id'])
              : _string(more, 'lyrics_id'),
        ));
      }
      _debugLog.success('JIOSAAVN SEARCH page=$page parsed ${songs.length} songs in ${stopwatch.elapsedMilliseconds}ms');
      return songs;
    } finally {
      stopwatch.stop();
    }
  }

  Future<String?> resolveStream(Song song, {String quality = 'auto'}) async {
    try {
      if (_isHttpUrl(song.mediaUrl)) return song.mediaUrl;
      if (song.id.trim().isEmpty) return null;
      final uri = Uri.parse(_baseUrl).replace(queryParameters: {
        '__call': 'song.getDetails',
        'pids': song.id,
        '_format': 'json',
        '_marker': '0',
        'cc': 'in',
        'ctx': 'web6dot0',
        'api_version': '4',
      });
      final response = await http.get(uri, headers: const {'User-Agent': 'Mozilla/5.0'});
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return null;
      final songs = decoded['songs'];
      final rawSong = songs is List && songs.isNotEmpty ? songs.first : null;
      if (rawSong is! Map) return null;
      final data = Map<String, dynamic>.from(rawSong);
      final more = data['more_info'] is Map ? Map<String, dynamic>.from(data['more_info'] as Map) : <String, dynamic>{};
      final encrypted = _firstString(more, ['encrypted_media_url', 'encrypted_media_path']);
      final is320 = _string(more, '320kbps').toLowerCase() == 'true';
      if (encrypted.isEmpty) return _firstHttpUrl([_string(more, 'media_preview_url'), _string(more, 'vlink')]);
      final decrypted = _decryptMediaUrl(encrypted);
      if (!_isHttpUrl(decrypted)) return null;
      return _selectQuality(decrypted, quality, is320);
    } catch (error, stack) {
      _debugLog.error('JIOSAAVN PLAY resolve failed: $error');
      _debugLog.error(_oneLineStack(stack));
      return null;
    }
  }

  Future<String?> fetchLyricsId(String songId) async {
    if (songId.trim().isEmpty) return null;
    try {
      final uri = Uri.parse(_baseUrl).replace(queryParameters: {
        '__call': 'song.getDetails', 'pids': songId, '_format': 'json', '_marker': '0',
        'cc': 'in', 'ctx': 'web6dot0', 'api_version': '4',
      });
      final response = await http.get(uri, headers: const {'User-Agent': 'Mozilla/5.0'});
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      final songs = decoded is Map ? decoded['songs'] : null;
      final raw = songs is List && songs.isNotEmpty ? songs.first : null;
      if (raw is! Map) return null;
      final more = raw['more_info'] is Map ? Map<String, dynamic>.from(raw['more_info'] as Map) : <String, dynamic>{};
      return _firstString(Map<String, dynamic>.from(raw), ['lyrics_id']).isNotEmpty
          ? _firstString(Map<String, dynamic>.from(raw), ['lyrics_id'])
          : _string(more, 'lyrics_id');
    } catch (_) {
      return null;
    }
  }

  String _decryptMediaUrl(String encryptedUrl) {
    try {
      final encryptedBytes = base64.decode(encryptedUrl);
      final des = DES(key: _jioSaavnDesKey.codeUnits, mode: DESMode.ECB);
      final decryptedBytes = des.decrypt(encryptedBytes);
      return utf8.decode(decryptedBytes).trim().replaceAll(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]'), '');
    } catch (_) {
      return '';
    }
  }

  String _selectQuality(String url, String quality, bool has320) {
    if (quality == 'auto') return has320 ? _replaceQuality(url, '320') : url;
    if (quality == '320' && !has320) return url;
    return _replaceQuality(url, quality);
  }

  String _replaceQuality(String url, String quality) => url.replaceFirst(RegExp(r'_(96|160|320)(?=[._])'), '_$quality');

  String _string(Map<String, dynamic> map, String key) => map[key]?.toString().trim() ?? '';

  String _firstString(Map<String, dynamic> map, Iterable<String> keys) {
    for (final key in keys) {
      final value = _string(map, key);
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  String? _firstHttpUrl(Iterable<String> values) {
    for (final value in values) if (_isHttpUrl(value)) return value;
    return null;
  }

  bool _isHttpUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
  }

  String _oneLineStack(StackTrace stack) => stack.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}
