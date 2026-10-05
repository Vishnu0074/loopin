import 'dart:convert';

import 'package:dart_des/dart_des.dart';
import 'package:saavn_play/saavn_play.dart';

import '../models/song.dart';
import 'debug_log_service.dart';

final _debugLog = LoopinDebugLogService.instance;

class MonochromeApi {
  static const _jioSaavnDesKey = '38346591';
  static final SaavnPlayClient _client = SaavnPlayClient();

  Future<List<Song>> search(String query) async {
    final stopwatch = Stopwatch()..start();
    _debugLog.info('JIOSAAVN SEARCH start: query="${query}"');

    try {
      final response = await _client.search.songs(query, page: 0, limit: 20);
      final results = response.results;

      _debugLog.info(
        'JIOSAAVN SEARCH response: total=${response.total} start=${response.start} '
        'returned=${results.length} elapsed=${stopwatch.elapsedMilliseconds}ms',
      );

      final songs = <Song>[];
      final seen = <String>{};

      for (final item in results) {
        if (item.id.isEmpty || item.title.trim().isEmpty) {
          _debugLog.warning('JIOSAAVN SEARCH skipped malformed result');
          continue;
        }
        if (!seen.add(item.id)) continue;

        songs.add(
          Song(
            id: item.id,
            title: item.title,
            artist: item.subtitle.trim().isEmpty ? 'Unknown Artist' : item.subtitle.trim(),
            album: item.moreInfo?.album.trim().isEmpty == true ? null : item.moreInfo?.album,
            imageUrl: item.image,
            mediaUrl: '',
          ),
        );
      }

      _debugLog.success(
        'JIOSAAVN SEARCH parsed ${songs.length} songs elapsed=${stopwatch.elapsedMilliseconds}ms',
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

  Future<String?> resolveStream(Song song) async {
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

      _debugLog.info('JIOSAAVN PLAY requesting song details for id=${song.id}');
      final detailsResponse = await _client.songs.detailsById([song.id]);
      final rawSong = detailsResponse[song.id];

      if (rawSong is! Map) {
        _debugLog.error(
          'JIOSAAVN PLAY song details missing for id=${song.id}; '
          'keys=${detailsResponse.keys.toList()}',
        );
        return null;
      }

      final data = Map<String, dynamic>.from(rawSong);
      final moreInfo = data['more_info'] is Map
          ? Map<String, dynamic>.from(data['more_info'] as Map)
          : <String, dynamic>{};

      final encrypted = _string(moreInfo, 'encrypted_media_url');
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

      final playable = is320 ? _upgradeTo320(decrypted) : decrypted;
      _debugLog.success(
        'JIOSAAVN PLAY stream resolved: quality=${is320 ? '320kbps' : 'source'} '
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

  String _upgradeTo320(String url) {
    final upgraded = url.replaceFirst('_96.', '_320.').replaceFirst('_96_', '_320_');
    if (upgraded != url) {
      _debugLog.info('JIOSAAVN PLAY upgraded stream to 320kbps');
    }
    return upgraded;
  }

  String _string(Map<String, dynamic> map, String key) {
    return map[key]?.toString().trim() ?? '';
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