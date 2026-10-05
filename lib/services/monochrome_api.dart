import 'dart:convert';
import 'dart:io';

import '../models/song.dart';
import 'debug_log_service.dart';

final _debugLog = LoopinDebugLogService.instance;

class MonochromeApi {
  static const _searchBaseUrl = 'https://tracks.monochrome.st';
  static const _playbackBases = [
    'https://api.monochrome.tf',
    'https://monochrome-api.samidy.com',
    'https://eu-central.monochrome.tf',
    'https://us-west.monochrome.tf',
  ];

  Future<List<Song>> search(String query) async {
    _debugLog.info('SEARCH start: query="$query"');
    final uri = Uri.parse(_searchBaseUrl).replace(
      path: '/search/tracks',
      queryParameters: {'q': query},
    );
    final decoded = await _getJson(uri);
    final records = _records(decoded);

    final songs = records.map(_songFromRecord).whereType<Song>().toList(growable: false);
    _debugLog.success('SEARCH parsed ${songs.length} songs from ${records.length} records');
      final seen = <String>{};
    return songs.where((song) => seen.add(song.id)).toList(growable: false);
  }

  Future<String?> resolveStream(Song song) async {
    _debugLog.info('PLAY resolve: "${song.title}" id=${song.id} isrc=${song.isrc ?? 'none'} mediaUrl=${song.mediaUrl.isEmpty ? 'empty' : 'present'}');
    if (_isHttpUrl(song.mediaUrl)) {
      _debugLog.success('PLAY using mediaUrl already present');
      return song.mediaUrl;
    }

    final isrc = song.isrc?.trim();
    if (isrc == null || isrc.isEmpty) {
      _debugLog.error('PLAY cannot resolve stream: song has no ISRC');
      return null;
    }

    final tidalId = await _findTidalTrackId(isrc);
    if (tidalId == null) {
      _debugLog.error('PLAY could not find Tidal track id for ISRC $isrc');
      return null;
    }
    _debugLog.info('PLAY resolved Tidal id=$tidalId');

    for (final base in _playbackBases) {
      _debugLog.info('PLAY trying resolver $base');
      final direct = await _resolveTrackManifest(base, tidalId);
      if (direct != null) {
        _debugLog.success('PLAY resolver returned direct stream URL');
        return direct;
      }

      final legacy = await _resolveLegacyTrack(base, tidalId);
      if (legacy != null) {
        _debugLog.success('PLAY legacy resolver returned direct stream URL');
        return legacy;
      }
    }

    _debugLog.error('PLAY all playback resolvers failed');
    return null;
  }

  Future<dynamic> _getJson(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      _debugLog.info('HTTP GET $uri');
      final request = await client.getUrl(uri).timeout(const Duration(seconds: 10));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set(HttpHeaders.userAgentHeader, 'Loopin/1.0');
        final response = await request.close().timeout(const Duration(seconds: 12));
      _debugLog.info('HTTP ${response.statusCode} ${response.reasonPhrase ?? ''} <- $uri');
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('HTTP ${response.statusCode}', uri: uri);
      }
      final body = await response.transform(const Utf8Decoder()).join();
      _debugLog.info('HTTP body (${body.length} chars): ${body.length > 4000 ? '${body.substring(0, 4000)}…' : body}');
      return jsonDecode(body);
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> _findTidalTrackId(String isrc) async {
    for (final base in _playbackBases) {
      try {
        final uri = Uri.parse(base).replace(
          path: '/search/',
          queryParameters: {'s': isrc, 'limit': '5'},
        );
        final decoded = await _getJson(uri);
        final items = _searchItems(decoded);

        for (final item in items) {
          final itemIsrc = _string(item, const ['isrc']);
          final id = _string(item, const ['id', 'trackId', 'track_id']);
          if (id.isNotEmpty && itemIsrc.toUpperCase() == isrc.toUpperCase()) {
            return id;
          }
        }

        if (items.length == 1) {
          final id = _string(items.first, const ['id', 'trackId', 'track_id']);
          if (id.isNotEmpty) return id;
        }
      } catch (error) {
        _debugLog.warning('TIDAL search failed on $base: $error');
      }
    }
    return null;
  }

  List<Map<String, dynamic>> _searchItems(dynamic decoded) {
    if (decoded is! Map) return const [];
    final root = Map<String, dynamic>.from(decoded);
    final data = root['data'];
    if (data is Map) {
      final items = Map<String, dynamic>.from(data)['items'];
      if (items is List) {
        return items.whereType<Map>().map(_map).toList();
      }
    }
    return _records(decoded);
  }

  Future<String?> _resolveTrackManifest(String base, String tidalId) async {
    try {
      final uri = Uri.parse(base).replace(
        path: '/trackManifests/',
        queryParameters: {
          'id': tidalId,
          'quality': 'LOSSLESS',
          'adaptive': 'false',
          'formats': 'FLAC',
        },
      );
      final decoded = await _getJson(uri);
      final manifestUri = _manifestUri(decoded);
      if (manifestUri == null) return null;
      return _directUrlFromManifest(await _getText(Uri.parse(manifestUri)));
    } catch (error) {
      _debugLog.warning('Manifest resolver failed on $base: $error');
      return null;
    }
  }

  Future<String?> _resolveLegacyTrack(String base, String tidalId) async {
    try {
      final uri = Uri.parse(base).replace(
        path: '/track/',
        queryParameters: {
          'id': tidalId,
          'quality': 'LOSSLESS',
          'country': 'US',
        },
      );
      final decoded = await _getJson(uri);
      if (decoded is! Map) return null;

      final root = Map<String, dynamic>.from(decoded);
      final data = root['data'] is Map ? Map<String, dynamic>.from(root['data']) : root;
      final direct = _string(data, const ['OriginalTrackUrl', 'originalTrackUrl', 'url']);
      if (_isHttpUrl(direct)) return direct;

      final manifest = _string(data, const ['manifest']);
      if (manifest.isEmpty) return null;
      return _directUrlFromManifest(_decodeBase64(manifest) ?? manifest);
    } catch (error) {
      _debugLog.warning('Legacy resolver failed on $base: $error');
      return null;
    }
  }

  Future<String> _getText(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      _debugLog.info('HTTP TEXT GET $uri');
      final request = await client.getUrl(uri).timeout(const Duration(seconds: 10));
      request.headers.set(HttpHeaders.userAgentHeader, 'Loopin/1.0');
      final response = await request.close().timeout(const Duration(seconds: 15));
      _debugLog.info('HTTP TEXT ${response.statusCode} ${response.reasonPhrase ?? ''} <- $uri');
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('HTTP ${response.statusCode}', uri: uri);
      }
      final body = await response.transform(const Utf8Decoder()).join();
      _debugLog.info('HTTP TEXT body (${body.length} chars): ${body.length > 4000 ? '${body.substring(0, 4000)}…' : body}');
      return body;
    } finally {
      client.close(force: true);
    }
  }

  String? _manifestUri(dynamic decoded) {
    if (decoded is! Map) return null;
    final root = Map<String, dynamic>.from(decoded);
    final data = root['data'];
    final nested = data is Map ? Map<String, dynamic>.from(data)['data'] : null;
    final nodes = [
      if (nested is Map) Map<String, dynamic>.from(nested),
      if (data is Map) Map<String, dynamic>.from(data),
      root,
    ];
    for (final node in nodes) {
      final attributes = node['attributes'];
      if (attributes is Map) {
        final uri = (attributes['uri'] ?? '').toString();
        if (_isHttpUrl(uri)) return uri;
      }
    }
    return null;
  }

  String? _directUrlFromManifest(String manifest) {
    if (manifest.trim().isEmpty || manifest.contains('<MPD')) return null;

    final candidates = <String>[manifest];
    final decoded = _decodeBase64(manifest.trim());
    if (decoded != null) candidates.add(decoded);

    for (final candidate in candidates) {
      try {
        final value = jsonDecode(candidate);
        if (value is Map && value['urls'] is List) {
          for (final item in value['urls'] as List) {
            final url = item.toString();
            if (_isHttpUrl(url)) return url;
          }
        }
      } catch (_) {}
    }

    final match = RegExp(r'https?://[^"\s]+').firstMatch(decoded ?? manifest);
    final url = match?.group(0);
    return url != null && _isHttpUrl(url) ? url : null;
  }

  String? _decodeBase64(String value) {
    try {
      return utf8.decode(base64.decode(value));
    } catch (_) {
      return null;
    }
  }

  List<Map<String, dynamic>> _records(dynamic value) {
    if (value is List) return value.whereType<Map>().map(_map).toList();
    if (value is Map) {
      for (final key in const ['tracks', 'results', 'data', 'items', 'songs']) {
        final child = value[key];
        if (child is List) return child.whereType<Map>().map(_map).toList();
        if (child is Map) {
          final nested = _records(child);
          if (nested.isNotEmpty) return nested;
        }
      }
    }
    return const [];
  }

  Map<String, dynamic> _map(Map value) => Map<String, dynamic>.from(value);

  Song? _songFromRecord(Map<String, dynamic> item) {
    final nestedTrack = _asMap(item['track']);
    final nested = <String, dynamic>{...?nestedTrack, ...item};

    final id = _string(nested, const ['id', 'trackId', 'track_id', 'tidalId', 'tidal_id']);
    final title = _string(nested, const ['title', 'name', 'trackName', 'track_name']);
    final artist = _artist(nested);
    final album = _album(nested);
    final imageUrl = _string(nested, const [
      'imageUrl', 'image_url', 'coverUrl', 'cover_url', 'artworkUrl',
      'artwork_url', 'cover', 'image', 'thumbnail', 'artwork'
    ]);
    final mediaUrl = _string(nested, const [
      'streamUrl', 'stream_url', 'audioUrl', 'audio_url', 'mediaUrl',
      'media_url', 'downloadUrl', 'download_url', 'url', 'sourceUrl',
      'source_url', 'playbackUrl', 'playback_url', 'stream', 'audio'
    ]);
    final isrc = _string(nested, const ['isrc']);

    if (title.isEmpty || id.isEmpty) return null;

    return Song(
      id: id,
      title: title,
      artist: artist.isEmpty ? 'Unknown Artist' : artist,
      album: album.isEmpty ? 'Loopin' : album,
      imageUrl: imageUrl,
      mediaUrl: mediaUrl,
      isrc: isrc.isEmpty ? null : isrc,
    );
  }

  String _artist(Map<String, dynamic> item) {
    final direct = _string(item, const [
      'artist', 'artistName', 'artist_name', 'artists', 'artistNames', 'artist_names'
    ]);
    if (direct.isNotEmpty) return direct;

    final artists = item['artists'] ?? item['artistNames'] ?? item['artist_names'];
    if (artists is List && artists.isNotEmpty) {
      return artists.map((artist) {
        if (artist is Map) return (artist['name'] ?? artist['title'] ?? '').toString();
        return artist.toString();
      }).where((value) => value.isNotEmpty).join(', ');
    }
    if (artists is Map) return (artists['name'] ?? artists['title'] ?? '').toString();
    return '';
  }

  String _album(Map<String, dynamic> item) {
    final direct = _string(item, const ['album', 'albumName', 'album_name', 'collectionName']);
    if (direct.isNotEmpty) return direct;
    final album = item['album'];
    if (album is Map) return (album['name'] ?? album['title'] ?? '').toString();
    return '';
  }

  Map<String, dynamic>? _asMap(dynamic value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    return null;
  }

  String _string(Map<String, dynamic> item, List<String> keys) {
    for (final key in keys) {
      final value = item[key];
      if (value == null) continue;
      if (value is String && value.trim().isNotEmpty) return value.trim();
      if (value is Map) {
        final nested = Map<String, dynamic>.from(value);
        for (final nestedKey in const ['url', 'href', 'src', 'value']) {
          final nestedValue = nested[nestedKey];
          if (nestedValue is String && nestedValue.trim().isNotEmpty) return nestedValue.trim();
        }
      }
    }
    return '';
  }

  bool _isHttpUrl(String value) {
    final uri = Uri.tryParse(value);
    return uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
  }
}
