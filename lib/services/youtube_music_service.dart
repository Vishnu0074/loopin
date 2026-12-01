import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../models/song.dart';
import 'debug_log_service.dart';

/// Unofficial YouTube Music client used only by the optional V2
/// recommendation engine. Keep this isolated because the endpoints are
/// undocumented and may change independently of Loopin's normal provider.
class YouTubeMusicService {
  YouTubeMusicService._();
  static final YouTubeMusicService _instance = YouTubeMusicService._();
  factory YouTubeMusicService() => _instance;

  static const _host = 'music.youtube.com';
  static const _apiKey = 'AIzaSyC9XL3ZjWddXya6X74dJoCTL-WEYFDNX30';
  static const _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:120.0) Gecko/20100101 Firefox/120.0';

  YouTubeMusicService._() : _client = http.Client();

  /// Injectable transport for deterministic cold-start regression tests.
  YouTubeMusicService.forTesting(http.Client client) : _client = client;

  final http.Client _client;
  final YoutubeExplode _streamResolver = YoutubeExplode();
  final _log = LoopinDebugLogService.instance;
  Map<String, String>? _headers;
  Map<String, dynamic>? _context;
  Future<void>? _initialization;

  /// Coalesce cold-start initialization so concurrent search/player requests
  /// share one visitor/config bootstrap instead of racing each other.
  Future<void> _initialize() {
    if (_headers != null && _context != null) return Future<void>.value();
    return _initialization ??= _initializeOnce().catchError((Object error) {
      _initialization = null;
      Error.throwWithStackTrace(error, StackTrace.current);
    });
  }

  Future<void> _initializeOnce() async {
    final now = DateTime.now();
    final date =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final headers = <String, String>{
      'User-Agent': _userAgent,
      'Accept': '*/*',
      'Content-Type': 'application/json',
      'Origin': 'https://music.youtube.com',
      'Cookie': 'CONSENT=YES+1',
    };
    try {
      final response = await _client
          .get(Uri.https(_host, '/'), headers: headers)
          .timeout(const Duration(seconds: 12));
      if (response.statusCode == 200) {
        final match = RegExp(r'ytcfg\.set\s*\(\s*(\{.*?\})\s*\)\s*;', dotAll: true)
            .firstMatch(response.body);
        if (match != null) {
          final config = jsonDecode(match.group(1)!) as Map;
          final visitorId = config['VISITOR_DATA']?.toString();
          if (visitorId != null && visitorId.isNotEmpty) {
            headers['X-Goog-Visitor-Id'] = visitorId;
          }
        }
      }
    } catch (error) {
      _log.warning('YouTube Music visitor ID initialization failed: $error');
    }
    _headers = headers;
    _context = {
      'context': {
        'client': {
          'clientName': 'WEB_REMIX',
          'clientVersion': '1.$date.01.00',
          'hl': 'en',
          'gl': 'IN',
        },
        'user': <String, dynamic>{},
      },
    };
  }

  Future<Map<String, dynamic>> _request(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    await _initialize();
    final uri = Uri.https(
      _host,
      '/youtubei/v1/$endpoint',
      {'alt': 'json', 'key': _apiKey},
    );
    final response = await _client
        .post(uri, headers: _headers, body: jsonEncode(body))
        .timeout(const Duration(seconds: 18));
    if (response.statusCode != 200) {
      throw StateError('YouTube Music $endpoint returned HTTP ${response.statusCode}.');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw const FormatException('Unexpected YouTube Music response.');
    }
    return Map<String, dynamic>.from(decoded);
  }

  Map<String, dynamic> _contextBody() {
    final context = _context;
    if (context == null) {
      throw StateError('YouTube Music client was not initialized before request construction.');
    }
    return Map<String, dynamic>.from(context);
  }

  Future<List<Song>> recommendationsFor(
    Song current, {
    int limit = 50,
  }) async {
    // Map spreads are evaluated before _request() is invoked. Initialize here
    // first or a cold-start recommendation request dereferences null context.
    await _initialize();
    final query = '${current.title} ${current.artist}'.trim();
    final searchResponse = await _request('search', {
      ..._contextBody(),
      'query': query,
      // Restrict seed lookup to song results instead of mixing artist,
      // album and playlist cards into the seed candidates.
      'params': 'EgWKAQIIAWoMEA4QChADEAQQCRAF',
    });
    final searchItems = _searchSongs(searchResponse);
    if (searchItems.isEmpty) {
      throw StateError('YouTube Music could not find the current song.');
    }

    final seed = _bestSeed(searchItems, current);
    final seedId = seed['videoId']!;
    final nextResponse = await _request('next', {
      ..._contextBody(),
      'videoId': seedId,
      'playlistId': 'RDAMVM$seedId',
      'enablePersistentPlaylistPanel': true,
      'isAudioOnly': true,
      'tunerSettingValue': 'AUTOMIX_SETTING_NORMAL',
      'params': 'wAEB',
    });

    final seen = <String>{seedId};
    final songs = <Song>[];
    for (final wrapper in _mapsWithKey(nextResponse, 'playlistPanelVideoRenderer')) {
      final rawRenderer = wrapper['playlistPanelVideoRenderer'];
      if (rawRenderer is! Map) continue;
      final renderer = Map<String, dynamic>.from(rawRenderer);
      final videoId = _string(renderer['videoId']);
      if (videoId.isEmpty || !seen.add(videoId)) continue;
      final title = _rendererText(renderer['title']);
      if (title.isEmpty) continue;
      final artist = _runsText(renderer['longBylineText']).isNotEmpty
          ? _runsText(renderer['longBylineText'])
          : _runsText(renderer['shortBylineText']);
      final image = _thumbnailUrl(renderer['thumbnail']);
      final duration = _parseDuration(_rendererText(renderer['lengthText']));
      songs.add(Song(
        id: 'ytm:$videoId',
        title: title,
        artist: artist.isEmpty ? 'Unknown Artist' : artist,
        album: null,
        imageUrl: image,
        mediaUrl: '',
        durationSeconds: duration,
        language: null,
        genre: 'YouTube Music',
      ));
      if (songs.length >= limit) break;
    }

    if (songs.isEmpty) {
      throw StateError('YouTube Music returned an empty radio queue.');
    }
    return songs;
  }

  Future<String?> resolveStream(String videoId) async {
    // The player fallback constructs its context before _request() can run.
    await _initialize();
    // Prefer the maintained stream-manifest resolver for URL/signature
    // extraction. The lightweight player-response parser below remains a
    // fallback for clients where the manifest resolver cannot return a stream.
    try {
      final manifest = await _streamResolver.videos.streams.getManifest(
        videoId,
        ytClients: [
          YoutubeApiClient.ios,
          YoutubeApiClient.androidVr,
        ],
      );
      if (manifest.audioOnly.isNotEmpty) {
        final stream = manifest.audioOnly.withHighestBitrate();
        return stream.url.toString();
      }
    } catch (error) {
      _log.warning('YouTube stream manifest resolution failed for $videoId: $error');
    }

    final response = await _request('player', {
      ..._contextBody(),
      'videoId': videoId,
      'contentCheckOk': true,
      'racyCheckOk': true,
    });
    final playability = response['playabilityStatus'];
    if (playability is Map &&
        playability['status'] != null &&
        playability['status'] != 'OK') {
      _log.warning('YouTube Music cannot play $videoId: ${playability['status']}');
      return null;
    }
    final streamingData = response['streamingData'];
    if (streamingData is! Map) return null;

    final formats = <Map<String, dynamic>>[];
    for (final key in ['adaptiveFormats', 'formats']) {
      final raw = streamingData[key];
      if (raw is List) {
        formats.addAll(raw.whereType<Map>().map(
          (item) => Map<String, dynamic>.from(item),
        ));
      }
    }
    formats.removeWhere((format) =>
        !_string(format['mimeType']).toLowerCase().startsWith('audio/'));
    formats.sort((a, b) =>
        (_int(b['bitrate']) ?? 0).compareTo(_int(a['bitrate']) ?? 0));

    for (final format in formats) {
      final direct = _directFormatUrl(format);
      if (direct != null) return direct;
    }
    _log.warning(
      'YouTube Music stream for $videoId requires signature deciphering or has no direct audio URL.',
    );
    return null;
  }

  List<Map<String, String>> _searchSongs(Map<String, dynamic> response) {
    final results = <Map<String, String>>[];
    final seen = <String>{};
    for (final renderer in _mapsWithKey(response, 'musicResponsiveListItemRenderer')) {
      final item = renderer['musicResponsiveListItemRenderer'];
      if (item is! Map) continue;
      final data = Map<String, dynamic>.from(item);
      final playlistData = data['playlistItemData'];
      var videoId = playlistData is Map ? _string(playlistData['videoId']) : '';
      if (videoId.isEmpty) {
        final watch = _firstMap(data, 'watchEndpoint');
        videoId = _string(watch?['videoId']);
      }
      if (videoId.isEmpty || !seen.add(videoId)) continue;
      final columns = data['flexColumns'];
      final title = columns is List && columns.isNotEmpty
          ? _columnText(columns[0])
          : '';
      if (title.isEmpty) continue;
      final subtitle = columns is List && columns.length > 1
          ? _columnText(columns[1])
          : '';
      final artist = subtitle
          .split('•')
          .first
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final image = _thumbnailUrl(data['thumbnail']);
      results.add({
        'videoId': videoId,
        'title': title,
        'artist': artist,
        'image': image,
      });
    }
    return results;
  }

  Map<String, String> _bestSeed(List<Map<String, String>> items, Song current) {
    final targetTitle = _normalize(current.title);
    final targetArtist = _normalize(current.artist);
    var best = items.first;
    var bestScore = -1;
    for (final item in items) {
      final title = _normalize(item['title'] ?? '');
      final artist = _normalize(item['artist'] ?? '');
      var score = 0;
      if (title == targetTitle) score += 5;
      if (title.contains(targetTitle) || targetTitle.contains(title)) score += 2;
      if (artist.contains(targetArtist) || targetArtist.contains(artist)) score += 3;
      if (score > bestScore) {
        best = item;
        bestScore = score;
      }
    }
    return best;
  }

  String _normalize(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

  String _columnText(dynamic column) {
    if (column is! Map) return '';
    final renderer = column['musicResponsiveListItemFlexColumnRenderer'];
    if (renderer is! Map) return '';
    return _runsText(renderer['text']);
  }

  String _runsText(dynamic value) {
    if (value is! Map) return '';
    final runs = value['runs'];
    if (runs is List) {
      return runs.whereType<Map>().map((run) => _string(run['text'])).join();
    }
    return _string(value['simpleText']);
  }

  String _rendererText(dynamic value) {
    if (value is! Map) return _string(value);
    return _runsText(value).isNotEmpty ? _runsText(value) : _string(value['simpleText']);
  }

  String _thumbnailUrl(dynamic thumbnail) {
    if (thumbnail is! Map) return '';
    final musicThumbnail = thumbnail['musicThumbnailRenderer'];
    final data = musicThumbnail is Map ? musicThumbnail['thumbnail'] : thumbnail;
    if (data is! Map || data['thumbnails'] is! List) return '';
    final thumbnails = (data['thumbnails'] as List).whereType<Map>().toList();
    if (thumbnails.isEmpty) return '';
    return _string(thumbnails.last['url']);
  }

  String? _directFormatUrl(Map<String, dynamic> format) {
    final direct = _string(format['url']);
    if (direct.startsWith('https://') || direct.startsWith('http://')) {
      return direct;
    }
    final cipher = _string(format['signatureCipher']).isNotEmpty
        ? _string(format['signatureCipher'])
        : _string(format['cipher']);
    if (cipher.isEmpty) return null;
    final values = Uri.splitQueryString(cipher);
    final url = values['url'];
    if (url == null || url.isEmpty) return null;
    final signature = values['sig'] ?? values['signature'];
    if (signature == null || signature.isEmpty) {
      // The encrypted 's' parameter requires YouTube's rotating player-JS
      // signature algorithm. Do not pass an invalid URL to just_audio.
      return null;
    }
    final signatureParameter = values['sp']?.isNotEmpty == true
        ? values['sp']!
        : 'signature';
    final uri = Uri.parse(url);
    return uri.replace(queryParameters: {
      ...uri.queryParameters,
      signatureParameter: signature,
    }).toString();
  }

  int? _parseDuration(String value) {
    final parts = value.split(':').map(int.tryParse).toList();
    if (parts.isEmpty || parts.any((part) => part == null)) return null;
    var seconds = 0;
    for (final part in parts) {
      seconds = seconds * 60 + part!;
    }
    return seconds;
  }

  int? _int(dynamic value) => int.tryParse(value?.toString() ?? '');
  String _string(dynamic value) => value?.toString().trim() ?? '';

  Map<String, dynamic>? _firstMap(dynamic node, String key) {
    for (final item in _mapsWithKey(node, key)) {
      final value = item[key];
      if (value is Map) return Map<String, dynamic>.from(value);
    }
    return null;
  }

  Iterable<Map<String, dynamic>> _mapsWithKey(dynamic node, String key) sync* {
    if (node is Map) {
      if (node.containsKey(key)) yield Map<String, dynamic>.from(node);
      for (final value in node.values) {
        yield* _mapsWithKey(value, key);
      }
    } else if (node is List) {
      for (final value in node) {
        yield* _mapsWithKey(value, key);
      }
    }
  }
}
