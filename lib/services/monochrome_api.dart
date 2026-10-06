import 'dart:convert';

import 'package:dart_des/dart_des.dart';
import 'package:http/http.dart' as http;

import '../models/song.dart';
import 'debug_log_service.dart';

final _debugLog = LoopinDebugLogService.instance;

class MonochromeApi {
  static const _baseUrl = 'https://www.jiosaavn.com/api.php';
  static const _jioSaavnDesKey = '38346591';

  Future<List<Song>> search(String query) async {
    final stopwatch = Stopwatch()..start();
    _debugLog.info('JIOSAAVN SEARCH start: query="${query}"');

    try {
      final uri = Uri.parse(_baseUrl).replace(
        queryParameters: {
          '__call': 'search.getResults',
          'q': query,
          'n': '20',
          'p': '1',
          '_format': 'json',
          '_marker': '0',
          'cc': 'in',
          'ctx': 'web6dot0',
          'api_version': '4',
        },
      );

      _debugLog.info('JIOSAAVN SEARCH GET: ${uri}');
      final response = await http.get(
        uri,
        headers: const {'User-Agent': 'Mozilla/5.0'},
      );

      _debugLog.info(
        'JIOSAAVN SEARCH HTTP: status=${response.statusCode} '
        'bytes=${response.bodyBytes.length} elapsed=${stopwatch.elapsedMilliseconds}ms',
      );

      if (response.statusCode != 200) {
        throw Exception('JioSaavn search HTTP ${response.statusCode}: ${_preview(response.body)}');
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map) {
        throw const FormatException('JioSaavn search response is not an object');
      }

      final songsNode = decoded['results'];
      final results = songsNode is List
          ? songsNode
          : decoded['songs'] is Map && decoded['songs']['data'] is List
              ? decoded['songs']['data'] as List
              : const [];

      _debugLog.info(
        'JIOSAAVN SEARCH response: total=${decoded['total'] ?? decoded['songs']?['total'] ?? 'unknown'} '
        'returned=${results.length}',
      );

      final songs = <Song>[];
      final seen = <String>{};

      for (final raw in results) {
        if (raw is! Map) continue;
        final item = Map<String, dynamic>.from(raw);

        final id = _string(item, 'id');
        final title = _firstString(item, ['song', 'title', 'name']);
        if (id.isEmpty || title.isEmpty || !seen.add(id)) continue;

        final moreInfo = item['more_info'] is Map
            ? Map<String, dynamic>.from(item['more_info'] as Map)
            : <String, dynamic>{};

        final artist = _firstString(item, [
          'primary_artists',
          'singers',
          'artist',
          'subtitle',
        ]);
        final album = _firstString(item, ['album']);
        final image = _firstString(item, ['image']);

        songs.add(
          Song(
            id: id,
            title: title,
            artist: artist.isEmpty ? 'Unknown Artist' : artist,
            album: album.isEmpty ? _string(moreInfo, 'album') : album,
            imageUrl: image,
            mediaUrl: '',
          ),
        );
      }

      _debugLog.success(
        'JIOSAAVN SEARCH parsed ${songs.length} songs '
        'elapsed=${stopwatch.elapsedMilliseconds}ms',
      );
      return songs;
    } catch (error, stack) {
      _debugLog.error(
        'JIOSAAVN SEARCH failed after ${stopwatch.elapsedMilliseconds}ms: '
        '${error.runtimeType}: ${error}',
      );
      _debugLog.error('JIOSAAVN SEARCH stack: ${_oneLineStack(stack)}');
      rethrow;
    } finally {
      stopwatch.stop();
    }
  }

  Future<String?> resolveStream(Song song, {String quality = 'auto'}) async {
    final stopwatch = Stopwatch()..start();
    _debugLog.info(
      'JIOSAAVN PLAY resolve: title="${song.title}" id=${song.id}',
    );

    try {
      if (_isHttpUrl(song.mediaUrl)) {
        _debugLog.success('JIOSAAVN PLAY using existing mediaUrl');
        return song.mediaUrl;
      }

      if (song.id.trim().isEmpty) {
        _debugLog.error('JIOSAAVN PLAY cannot resolve: empty song id');
        return null;
      }

      final uri = Uri.parse(_baseUrl).replace(
        queryParameters: {
          '__call': 'song.getDetails',
          'pids': song.id,
          '_format': 'json',
          '_marker': '0',
          'cc': 'in',
          'ctx': 'web6dot0',
          'api_version': '4',
        },
      );

      _debugLog.info('JIOSAAVN PLAY details GET: ${uri}');
      final response = await http.get(
        uri,
        headers: const {'User-Agent': 'Mozilla/5.0'},
      );

      _debugLog.info(
        'JIOSAAVN PLAY details HTTP: status=${response.statusCode} '
        'bytes=${response.bodyBytes.length} elapsed=${stopwatch.elapsedMilliseconds}ms',
      );

      if (response.statusCode != 200) {
        throw Exception('JioSaavn details HTTP ${response.statusCode}: ${_preview(response.body)}');
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map) {
        throw const FormatException('JioSaavn details response is not an object');
      }

      final songsNode = decoded['songs'];
      final rawSong = songsNode is List && songsNode.isNotEmpty ? songsNode.first : null;
      if (rawSong is! Map) {
        _debugLog.error(
          'JIOSAAVN PLAY details missing for id=${song.id}; keys=${decoded.keys.toList()} '
          'songsType=${songsNode.runtimeType}',
        );
        return null;
      }

      final data = Map<String, dynamic>.from(rawSong);
      final moreInfo = data['more_info'] is Map
          ? Map<String, dynamic>.from(data['more_info'] as Map)
          : <String, dynamic>{};

      final encrypted = _firstString(moreInfo, [
        'encrypted_media_url',
        'encrypted_media_path',
      ]);
      final is320 = _string(moreInfo, '320kbps').toLowerCase() == 'true';

      _debugLog.info(
        'JIOSAAVN PLAY details: encryptedMedia=${encrypted.isEmpty ? 'missing' : 'present'} '
        '320kbps=${is320} duration=${_string(moreInfo, 'duration')}',
      );

      if (encrypted.isEmpty) {
        final preview = _firstHttpUrl([
          _string(moreInfo, 'media_preview_url'),
          _string(moreInfo, 'vlink'),
        ]);
        if (preview != null) {
          _debugLog.warning('JIOSAAVN PLAY encrypted media missing; using preview URL');
          return preview;
        }
        _debugLog.error('JIOSAAVN PLAY no encrypted media or preview URL');
        return null;
      }

      final decrypted = _decryptMediaUrl(encrypted);
      if (!_isHttpUrl(decrypted)) {
        _debugLog.error(
          'JIOSAAVN PLAY media URL decryption failed: result=${_preview(decrypted)}',
        );
        return null;
      }

      final playable = _selectQuality(decrypted, quality, is320);
      _debugLog.success(
        'JIOSAAVN PLAY stream resolved: requested='+quality+' available320='+is320.toString()+' '
        'url=${_preview(playable)} elapsed=${stopwatch.elapsedMilliseconds}ms',
      );
      return playable;
    } catch (error, stack) {
      _debugLog.error(
        'JIOSAAVN PLAY resolve failed after ${stopwatch.elapsedMilliseconds}ms: '
        '${error.runtimeType}: ${error}',
      );
      _debugLog.error('JIOSAAVN PLAY stack: ${_oneLineStack(stack)}');
      return null;
    } finally {
      stopwatch.stop();
    }
  }

  String _decryptMediaUrl(String encryptedUrl) {
    try {
      final encryptedBytes = base64.decode(encryptedUrl);
      final des = DES(key: _jioSaavnDesKey.codeUnits, mode: DESMode.ECB);
      final decryptedBytes = des.decrypt(encryptedBytes);
      final value = utf8
          .decode(decryptedBytes)
          .trim()
          .replaceAll(RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]'), '');

      _debugLog.info('JIOSAAVN CRYPTO decrypt OK: chars=${value.length}');
      return value;
    } catch (error, stack) {
      _debugLog.error('JIOSAAVN CRYPTO decrypt failed: ${error.runtimeType}: ${error}');
      _debugLog.error('JIOSAAVN CRYPTO stack: ${_oneLineStack(stack)}');
      return '';
    }
  }

  String _selectQuality(String url, String quality, bool has320) {
    if (quality == 'auto') return has320 ? _replaceQuality(url, '320') : url;
    if (quality == '320' && !has320) return url;
    return _replaceQuality(url, quality);
  }

  String _replaceQuality(String url, String quality) {
    final upgraded = url.replaceFirst(RegExp(r'_(96|160|320)(?=[._])'), '_'+quality);
    if (upgraded != url) _debugLog.info('JIOSAAVN PLAY selected '+quality+'kbps URL variant');
    return upgraded;
  }

  String _string(Map<String, dynamic> map, String key) {
    return map[key]?.toString().trim() ?? '';
  }

  String _firstString(Map<String, dynamic> map, Iterable<String> keys) {
    for (final key in keys) {
      final value = _string(map, key);
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  String? _firstHttpUrl(Iterable<String> values) {
    for (final value in values) {
      if (_isHttpUrl(value)) return value;
    }
    return null;
  }

  bool _isHttpUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
  }

  String _preview(String value) {
    final normalized = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.length <= 220) return normalized;
    return '${normalized.substring(0, 220)}…';
  }

  String _oneLineStack(StackTrace stack) {
    return stack.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}
