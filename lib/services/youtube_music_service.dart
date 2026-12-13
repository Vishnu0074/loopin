import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../models/song.dart';
import 'debug_log_service.dart';

enum YouTubeMusicEntityType { artist, album, playlist }

class YouTubeMusicEntity {
  const YouTubeMusicEntity({
    required this.title,
    required this.subtitle,
    required this.imageUrl,
    required this.browseId,
    required this.type,
  });

  final String title;
  final String subtitle;
  final String imageUrl;
  final String browseId;
  final YouTubeMusicEntityType type;
}

class YouTubeMusicSearchPage {
  const YouTubeMusicSearchPage({
    this.tracks = const [],
    this.entities = const [],
    this.continuationToken,
  });

  final List<Song> tracks;
  final List<YouTubeMusicEntity> entities;
  final String? continuationToken;
}

/// Isolated WEB_REMIX client for optional recommendation and smart-search
/// features. Its undocumented endpoints may change independently of Loopin.
class YouTubeMusicService {
  static final YouTubeMusicService _instance = YouTubeMusicService._();
  factory YouTubeMusicService() => _instance;

  static const _host = 'music.youtube.com';
  static const _apiKey = 'AIzaSyC9XL3ZjWddXya6X74dJoCTL-WEYFDNX30';
  static const _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:120.0) Gecko/20100101 Firefox/120.0';

  YouTubeMusicService._()
      : _client = http.Client(),
        _streamResolverOverride = null;

  /// Injectable transport and stream resolver for deterministic tests.
  YouTubeMusicService.forTesting(
    http.Client client, {
    Future<String?> Function(String videoId)? streamResolver,
  }) : _client = client,
       _streamResolverOverride = streamResolver;

  final http.Client _client;
  final Future<String?> Function(String videoId)? _streamResolverOverride;
  final YoutubeExplode _streamResolver = YoutubeExplode();
  final Map<String, Future<String?>> _streamResolutionJobs = {};
  final Map<String, DateTime> _streamFailureUntil = {};
  final Map<String, DateTime> _lyricsMissUntil = {};
  DateTime? _botVerificationCooldownUntil;
  final _log = LoopinDebugLogService.instance;
  Map<String, String>? _headers;
  Map<String, dynamic>? _context;
  Future<void>? _initialization;

  /// Coalesce cold-start initialization so concurrent search/player requests
  /// share one visitor/config bootstrap instead of racing each other.
  Future<void> _initialize() {
    if (_headers != null && _context != null) return Future<void>.value();
    return _initialization ??= _initializeOnce().catchError((Object error, StackTrace stackTrace) {
      _initialization = null;
      Error.throwWithStackTrace(error, stackTrace);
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
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 18),
  }) async {
    await _initialize();
    final uri = Uri.https(
      _host,
      '/youtubei/v1/$endpoint',
      {'alt': 'json', 'key': _apiKey},
    );
    final response = await _client
        .post(uri, headers: _headers, body: jsonEncode(body))
        .timeout(timeout);
    if (response.statusCode != 200) {
      throw StateError('YouTube Music $endpoint returned HTTP ${response.statusCode}.');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw const FormatException('Unexpected YouTube Music response.');
    }
    return Map<String, dynamic>.from(decoded);
  }

  Future<YouTubeMusicSearchPage> search(
    String query, {
    String? continuationToken,
  }) async {
    await _initialize();
    final response = await _request('search', {
      ..._contextBody(),
      'query': query,
      if (continuationToken != null) 'continuation': continuationToken,
    });
    return YouTubeMusicSearchPage(
      tracks: _parseSearchTracks(response),
      entities: _parseSearchEntities(response),
      continuationToken: _continuationToken(response),
    );
  }

  Future<YouTubeMusicSearchPage> browse(
    String browseId, {
    String? continuationToken,
  }) async {
    await _initialize();
    final response = await _request('browse', {
      ..._contextBody(),
      if (continuationToken == null) 'browseId': browseId,
      if (continuationToken != null) 'continuation': continuationToken,
    });
    return YouTubeMusicSearchPage(
      tracks: _parseSearchTracks(response),
      entities: _parseSearchEntities(response),
      continuationToken: _continuationToken(response),
    );
  }

  Future<List<String>> searchSuggestions(String query) async {
    final clean = query.trim();
    if (clean.isEmpty) return const [];
    await _initialize();
    final response = await _request('music/get_search_suggestions', {
      ..._contextBody(),
      'input': clean,
    });
    final suggestions = <String>[];
    final seen = <String>{};
    for (final key in [
      'searchSuggestionRenderer',
      'musicSearchSuggestionRenderer',
    ]) {
      for (final wrapper in _mapsWithKey(response, key)) {
        final renderer = wrapper[key];
        if (renderer is! Map) continue;
        final data = Map<String, dynamic>.from(renderer);
        final text = _rendererText(data['suggestion']).isNotEmpty
            ? _rendererText(data['suggestion'])
            : _runsText(
                _firstMap(data, 'searchEndpoint')?['query'],
              );
        final suggestion = text.trim();
        if (suggestion.isNotEmpty &&
            suggestion.toLowerCase() != clean.toLowerCase() &&
            seen.add(suggestion.toLowerCase())) {
          suggestions.add(suggestion);
        }
      }
    }
    return suggestions;
  }

  Future<String?> fetchLyrics(String videoId) async {
    final cleanId = videoId.trim();
    if (cleanId.isEmpty) return null;
    final missUntil = _lyricsMissUntil[cleanId];
    if (missUntil != null) {
      if (DateTime.now().isBefore(missUntil)) return null;
      _lyricsMissUntil.remove(cleanId);
    }

    await _initialize();
    late final Map<String, dynamic> response;
    try {
      response = await _request('lyrics', {
        ..._contextBody(),
        'videoId': cleanId,
      });
    } catch (error) {
      // A missing lyrics resource is normal for many YouTube Music tracks.
      // Treat 404 as an empty result so LRCLIB/other fallbacks can run quietly.
      if (error.toString().contains('HTTP 404')) {
        _lyricsMissUntil[cleanId] =
            DateTime.now().add(const Duration(minutes: 30));
        _log.info('YouTube Music has no lyrics resource for $cleanId; using fallback providers.');
        return null;
      }
      rethrow;
    }

    for (final key in ['lyrics', 'lyricsText', 'plainLyrics', 'description']) {
      final value = response[key];
      final text = value is Map ? _rendererText(value) : _string(value);
      if (text.trim().isNotEmpty) return text.trim();
    }
    for (final key in ['lyricsDescription', 'lyricsContent']) {
      for (final wrapper in _mapsWithKey(response, key)) {
        final value = wrapper[key];
        final text = value is Map ? _rendererText(value) : _string(value);
        if (text.trim().isNotEmpty) return text.trim();
      }
    }
    _lyricsMissUntil[cleanId] =
        DateTime.now().add(const Duration(minutes: 30));
    return null;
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

  /// Resolves a fresh stream once per video ID. Concurrent callers share the
  /// same request, and provider failures are briefly cooled down to prevent
  /// repeated manifest attempts for the same unavailable track.
  Future<String?> resolveStream(String videoId) {
    final cleanId = videoId.trim();
    if (cleanId.length != 11 ||
        cleanId.contains(RegExp(r'[^A-Za-z0-9_-]'))) {
      _log.warning('YouTube stream resolution skipped: invalid video ID.');
      return Future<String?>.value(null);
    }

    // Bot verification is provider/session-wide, not specific to one song.
    // Stop retrying every queue item while the provider blocks this client.
    final providerCooldown = _botVerificationCooldownUntil;
    if (providerCooldown != null) {
      if (DateTime.now().isBefore(providerCooldown)) {
        return Future<String?>.value(null);
      }
      _botVerificationCooldownUntil = null;
    }

    final failureUntil = _streamFailureUntil[cleanId];
    if (failureUntil != null) {
      if (DateTime.now().isBefore(failureUntil)) {
        return Future<String?>.value(null);
      }
      _streamFailureUntil.remove(cleanId);
    }

    final active = _streamResolutionJobs[cleanId];
    if (active != null) return active;

    final job = _resolveStreamOnce(cleanId);
    _streamResolutionJobs[cleanId] = job;
    return job.whenComplete(() {
      if (identical(_streamResolutionJobs[cleanId], job)) {
        _streamResolutionJobs.remove(cleanId);
      }
    });
  }

  Future<String?> _resolveStreamOnce(String videoId) async {
    final injectedResolver = _streamResolverOverride;
    if (injectedResolver != null) {
      try {
        final url = await injectedResolver(videoId)
            .timeout(const Duration(seconds: 8));
        if (url == null || url.isEmpty) {
          _rememberStreamFailure(videoId, const Duration(seconds: 20));
        }
        return url;
      } catch (error) {
        final message = error.toString().toLowerCase();
        final botVerification = message.contains('sign in to confirm') ||
            message.contains('not a bot');
        if (botVerification) {
          _botVerificationCooldownUntil =
              DateTime.now().add(const Duration(minutes: 2));
        }
        _rememberStreamFailure(
          videoId,
          botVerification
              ? const Duration(minutes: 2)
              : const Duration(seconds: 20),
        );
        return null;
      }
    }

    await _initialize();
    // Bot-verification and unplayable responses cannot be fixed by immediately
    // issuing a second player request, so stop instead of doubling latency.
    try {
      final manifest = await _streamResolver.videos.streams.getManifest(
        videoId,
        ytClients: [
          YoutubeApiClient.ios,
          YoutubeApiClient.androidVr,
        ],
      ).timeout(const Duration(seconds: 8));
      if (manifest.audioOnly.isNotEmpty) {
        final stream = manifest.audioOnly.withHighestBitrate();
        _streamFailureUntil.remove(videoId);
        return stream.url.toString();
      }
    } catch (error) {
      final message = error.toString().toLowerCase();
      final botVerification = message.contains('sign in to confirm') ||
          message.contains('not a bot');
      final unplayable = message.contains('videounplayableexception') ||
          message.contains('unplayable');
      if (botVerification || unplayable || error is TimeoutException) {
        if (botVerification) {
          _botVerificationCooldownUntil =
              DateTime.now().add(const Duration(minutes: 2));
        }
        final cooldown = botVerification
            ? const Duration(minutes: 2)
            : unplayable
                ? const Duration(minutes: 5)
                : const Duration(seconds: 20);
        _rememberStreamFailure(videoId, cooldown);
        _log.warning(
          botVerification
              ? 'YouTube requires bot verification; pausing stream requests temporarily.'
              : unplayable
                  ? 'YouTube marked ' + videoId + ' unplayable; skipping fallback request.'
                  : 'YouTube stream manifest timed out for ' + videoId + '; retry will be delayed.',
        );
        return null;
      }
      _log.warning('YouTube stream manifest resolution failed for ' + videoId + ': ' + error.toString());
    }

    try {
      final response = await _request(
        'player',
        {
          ..._contextBody(),
          'videoId': videoId,
          'contentCheckOk': true,
          'racyCheckOk': true,
        },
        timeout: const Duration(seconds: 8),
      );
      final playability = response['playabilityStatus'];
      if (playability is Map &&
          playability['status'] != null &&
          playability['status'] != 'OK') {
        _rememberStreamFailure(videoId, const Duration(minutes: 2));
        _log.warning(
          'YouTube Music cannot play ' + videoId + ': ' +
              playability['status'].toString(),
        );
        return null;
      }
      final streamingData = response['streamingData'];
      if (streamingData is! Map) {
        _rememberStreamFailure(videoId, const Duration(seconds: 20));
        return null;
      }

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
        if (direct != null) {
          _streamFailureUntil.remove(videoId);
          return direct;
        }
      }
      _rememberStreamFailure(videoId, const Duration(seconds: 20));
      _log.warning(
        'YouTube Music stream for ' + videoId + ' has no directly playable audio URL.',
      );
      return null;
    } catch (error) {
      _rememberStreamFailure(videoId, const Duration(seconds: 20));
      _log.warning('YouTube player fallback failed for ' + videoId + ': ' + error.toString());
      return null;
    }
  }

  void _rememberStreamFailure(String videoId, Duration cooldown) {
    _streamFailureUntil[videoId] = DateTime.now().add(cooldown);
  }
  List<Map<String, String>> _searchSongs(Map<String, dynamic> response) {
    final results = <Map<String, String>>[];
    for (final track in _parseSearchTracks(response)) {
      results.add({
        'videoId': track.id.substring('ytm:'.length),
        'title': track.title,
        'artist': track.artist,
        'image': track.imageUrl,
      });
    }
    return results;
  }

  List<Song> _parseSearchTracks(Map<String, dynamic> response) {
    final tracks = <Song>[];
    final seen = <String>{};
    for (final wrapper in _mapsWithKey(
      response,
      'musicResponsiveListItemRenderer',
    )) {
      final item = wrapper['musicResponsiveListItemRenderer'];
      if (item is! Map) continue;
      final data = Map<String, dynamic>.from(item);
      final playlistData = data['playlistItemData'];
      var videoId = playlistData is Map
          ? _string(playlistData['videoId'])
          : '';
      if (videoId.isEmpty) {
        videoId = _string(_firstMap(data, 'watchEndpoint')?['videoId']);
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
      final duration = data['fixedColumns'] is List &&
              (data['fixedColumns'] as List).isNotEmpty
          ? _columnText((data['fixedColumns'] as List).first)
          : '';
      tracks.add(
        Song(
          id: 'ytm:$videoId',
          title: title,
          artist: artist.isEmpty ? 'Unknown Artist' : artist,
          album: null,
          imageUrl: image,
          mediaUrl: '',
          durationSeconds: _parseDuration(duration),
          genre: 'YouTube Music',
        ),
      );
    }
    return tracks;
  }

  List<YouTubeMusicEntity> _parseSearchEntities(
    Map<String, dynamic> response,
  ) {
    final entities = <YouTubeMusicEntity>[];
    final seen = <String>{};
    for (final wrapper in _mapsWithKey(response, 'musicTwoRowItemRenderer')) {
      final item = wrapper['musicTwoRowItemRenderer'];
      if (item is! Map) continue;
      final data = Map<String, dynamic>.from(item);
      final endpoint = _firstMap(data, 'browseEndpoint');
      final browseId = _string(endpoint?['browseId']);
      final title = _rendererText(data['title']);
      if (browseId.isEmpty || title.isEmpty || !seen.add(browseId)) continue;

      final entity = _entityFromData(data, browseId, title);
      if (entity != null) entities.add(entity);
    }

    for (final wrapper in _mapsWithKey(
      response,
      'musicResponsiveListItemRenderer',
    )) {
      final item = wrapper['musicResponsiveListItemRenderer'];
      if (item is! Map) continue;
      final data = Map<String, dynamic>.from(item);
      final playlistData = data['playlistItemData'];
      final videoId = playlistData is Map
          ? _string(playlistData['videoId'])
          : _string(_firstMap(data, 'watchEndpoint')?['videoId']);
      if (videoId.isNotEmpty) continue;
      final endpoint = _firstMap(data, 'browseEndpoint');
      final browseId = _string(endpoint?['browseId']);
      if (browseId.isEmpty || !seen.add(browseId)) continue;
      final columns = data['flexColumns'];
      final title = columns is List && columns.isNotEmpty
          ? _columnText(columns[0])
          : '';
      if (title.isEmpty) continue;
      final subtitle = columns is List && columns.length > 1
          ? _columnText(columns[1])
          : '';
      final entity = _entityFromData(
        data,
        browseId,
        title,
        subtitle: subtitle,
      );
      if (entity != null) entities.add(entity);
    }
    return entities;
  }

  YouTubeMusicEntity? _entityFromData(
    Map<String, dynamic> data,
    String browseId,
    String title, {
    String? subtitle,
  }) {
    final pageType = _string(
      _firstMap(data, 'browseEndpointContextMusicConfig')?['pageType'],
    ).toUpperCase();
    final type = pageType.contains('ARTIST') || browseId.startsWith('UC')
        ? YouTubeMusicEntityType.artist
        : pageType.contains('PLAYLIST') ||
              browseId.startsWith('VL') ||
              browseId.startsWith('PL')
        ? YouTubeMusicEntityType.playlist
        : YouTubeMusicEntityType.album;
    return YouTubeMusicEntity(
      title: title,
      subtitle: subtitle ?? _rendererText(data['subtitle']),
      imageUrl: _thumbnailUrl(data['thumbnailRenderer'] ?? data['thumbnail']),
      browseId: browseId,
      type: type,
    );
  }

  String? _continuationToken(Map<String, dynamic> response) {
    for (final key in ['nextContinuationData', 'continuationCommand']) {
      for (final wrapper in _mapsWithKey(response, key)) {
        final value = wrapper[key];
        if (value is Map) {
          final token = _string(value['continuation'] ?? value['token']);
          if (token.isNotEmpty) return token;
        }
      }
    }
    return null;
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
).hasMatch(cleanId)) {
      _log.warning('YouTube stream resolution skipped: invalid video ID.');
      return Future<String?>.value(null);
    }

    // Bot verification is provider/session-wide, not specific to one song.
    // Stop retrying every queue item while the provider is blocking this client.
    final providerCooldown = _botVerificationCooldownUntil;
    if (providerCooldown != null) {
      if (DateTime.now().isBefore(providerCooldown)) {
        return Future<String?>.value(null);
      }
      _botVerificationCooldownUntil = null;
    }

    final failureUntil = _streamFailureUntil[cleanId];
    if (failureUntil != null) {
      if (DateTime.now().isBefore(failureUntil)) {
        return Future<String?>.value(null);
      }
      _streamFailureUntil.remove(cleanId);
    }

    final active = _streamResolutionJobs[cleanId];
    if (active != null) return active;

    final job = _resolveStreamOnce(cleanId);
    _streamResolutionJobs[cleanId] = job;
    return job.whenComplete(() {
      if (identical(_streamResolutionJobs[cleanId], job)) {
        _streamResolutionJobs.remove(cleanId);
      }
    });
  }

  Future<String?> _resolveStreamOnce(String videoId) async {
    final injectedResolver = _streamResolverOverride;
    if (injectedResolver != null) {
      try {
        final url = await injectedResolver(videoId)
            .timeout(const Duration(seconds: 8));
        if (url == null || url.isEmpty) {
          _rememberStreamFailure(videoId, const Duration(seconds: 20));
        }
        return url;
      } catch (error) {
        final message = error.toString().toLowerCase();
        final botVerification = message.contains('sign in to confirm') ||
            message.contains('not a bot');
        if (botVerification) {
          _botVerificationCooldownUntil =
              DateTime.now().add(const Duration(minutes: 2));
        }
        _rememberStreamFailure(
          videoId,
          botVerification ? const Duration(minutes: 2) : const Duration(seconds: 20),
        );
        return null;
      }
    }

    await _initialize();
    // The direct manifest resolver is bounded. A bot-verification or
    // unplayable response is not repaired by immediately issuing another
    // player request, so those failures stop here instead of doubling latency.
    try {
      final manifest = await _streamResolver.videos.streams.getManifest(
        videoId,
        ytClients: [
          YoutubeApiClient.ios,
          YoutubeApiClient.androidVr,
        ],
      ).timeout(const Duration(seconds: 8));
      if (manifest.audioOnly.isNotEmpty) {
        final stream = manifest.audioOnly.withHighestBitrate();
        _streamFailureUntil.remove(videoId);
        return stream.url.toString();
      }
    } catch (error) {
      final message = error.toString().toLowerCase();
      final botVerification = message.contains('sign in to confirm') ||
          message.contains('not a bot');
      final unplayable = message.contains('videounplayableexception') ||
          message.contains('unplayable');
      if (botVerification || unplayable || error is TimeoutException) {
        if (botVerification) {
          _botVerificationCooldownUntil =
              DateTime.now().add(const Duration(minutes: 2));
        }
        final cooldown = botVerification
            ? const Duration(minutes: 2)
            : unplayable
                ? const Duration(minutes: 5)
                : const Duration(seconds: 20);
        _rememberStreamFailure(videoId, cooldown);
        _log.warning(
          botVerification
              ? 'YouTube requires bot verification for $videoId; stream resolution paused temporarily.'
              : unplayable
                  ? 'YouTube marked $videoId unplayable; skipping fallback request.'
                  : 'YouTube stream manifest timed out for $videoId; retry will be delayed.',
        );
        return null;
      }
      _log.warning('YouTube stream manifest resolution failed for $videoId: $error');
    }

    try {
      final response = await _request(
        'player',
        {
          ..._contextBody(),
          'videoId': videoId,
          'contentCheckOk': true,
          'racyCheckOk': true,
        },
        timeout: const Duration(seconds: 8),
      );
      final playability = response['playabilityStatus'];
      if (playability is Map &&
          playability['status'] != null &&
          playability['status'] != 'OK') {
        _rememberStreamFailure(videoId, const Duration(minutes: 2));
        _log.warning('YouTube Music cannot play $videoId: ${playability['status']}');
        return null;
      }
      final streamingData = response['streamingData'];
      if (streamingData is! Map) {
        _rememberStreamFailure(videoId, const Duration(seconds: 20));
        return null;
      }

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
        if (direct != null) {
          _streamFailureUntil.remove(videoId);
          return direct;
        }
      }
      _rememberStreamFailure(videoId, const Duration(seconds: 20));
      _log.warning(
        'YouTube Music stream for $videoId has no directly playable audio URL.',
      );
      return null;
    } catch (error) {
      _rememberStreamFailure(videoId, const Duration(seconds: 20));
      _log.warning('YouTube player fallback failed for $videoId: $error');
      return null;
    }
  }

  void _rememberStreamFailure(String videoId, Duration cooldown) {
    _streamFailureUntil[videoId] = DateTime.now().add(cooldown);
  }

  List<Map<String, String>> _searchSongs(Map<String, dynamic> response) {
    final results = <Map<String, String>>[];
    for (final track in _parseSearchTracks(response)) {
      results.add({
        'videoId': track.id.substring('ytm:'.length),
        'title': track.title,
        'artist': track.artist,
        'image': track.imageUrl,
      });
    }
    return results;
  }

  List<Song> _parseSearchTracks(Map<String, dynamic> response) {
    final tracks = <Song>[];
    final seen = <String>{};
    for (final wrapper in _mapsWithKey(
      response,
      'musicResponsiveListItemRenderer',
    )) {
      final item = wrapper['musicResponsiveListItemRenderer'];
      if (item is! Map) continue;
      final data = Map<String, dynamic>.from(item);
      final playlistData = data['playlistItemData'];
      var videoId = playlistData is Map
          ? _string(playlistData['videoId'])
          : '';
      if (videoId.isEmpty) {
        videoId = _string(_firstMap(data, 'watchEndpoint')?['videoId']);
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
      final duration = data['fixedColumns'] is List &&
              (data['fixedColumns'] as List).isNotEmpty
          ? _columnText((data['fixedColumns'] as List).first)
          : '';
      tracks.add(
        Song(
          id: 'ytm:$videoId',
          title: title,
          artist: artist.isEmpty ? 'Unknown Artist' : artist,
          album: null,
          imageUrl: image,
          mediaUrl: '',
          durationSeconds: _parseDuration(duration),
          genre: 'YouTube Music',
        ),
      );
    }
    return tracks;
  }

  List<YouTubeMusicEntity> _parseSearchEntities(
    Map<String, dynamic> response,
  ) {
    final entities = <YouTubeMusicEntity>[];
    final seen = <String>{};
    for (final wrapper in _mapsWithKey(response, 'musicTwoRowItemRenderer')) {
      final item = wrapper['musicTwoRowItemRenderer'];
      if (item is! Map) continue;
      final data = Map<String, dynamic>.from(item);
      final endpoint = _firstMap(data, 'browseEndpoint');
      final browseId = _string(endpoint?['browseId']);
      final title = _rendererText(data['title']);
      if (browseId.isEmpty || title.isEmpty || !seen.add(browseId)) continue;

      final entity = _entityFromData(data, browseId, title);
      if (entity != null) entities.add(entity);
    }

    for (final wrapper in _mapsWithKey(
      response,
      'musicResponsiveListItemRenderer',
    )) {
      final item = wrapper['musicResponsiveListItemRenderer'];
      if (item is! Map) continue;
      final data = Map<String, dynamic>.from(item);
      final playlistData = data['playlistItemData'];
      final videoId = playlistData is Map
          ? _string(playlistData['videoId'])
          : _string(_firstMap(data, 'watchEndpoint')?['videoId']);
      if (videoId.isNotEmpty) continue;
      final endpoint = _firstMap(data, 'browseEndpoint');
      final browseId = _string(endpoint?['browseId']);
      if (browseId.isEmpty || !seen.add(browseId)) continue;
      final columns = data['flexColumns'];
      final title = columns is List && columns.isNotEmpty
          ? _columnText(columns[0])
          : '';
      if (title.isEmpty) continue;
      final subtitle = columns is List && columns.length > 1
          ? _columnText(columns[1])
          : '';
      final entity = _entityFromData(
        data,
        browseId,
        title,
        subtitle: subtitle,
      );
      if (entity != null) entities.add(entity);
    }
    return entities;
  }

  YouTubeMusicEntity? _entityFromData(
    Map<String, dynamic> data,
    String browseId,
    String title, {
    String? subtitle,
  }) {
    final pageType = _string(
      _firstMap(data, 'browseEndpointContextMusicConfig')?['pageType'],
    ).toUpperCase();
    final type = pageType.contains('ARTIST') || browseId.startsWith('UC')
        ? YouTubeMusicEntityType.artist
        : pageType.contains('PLAYLIST') ||
              browseId.startsWith('VL') ||
              browseId.startsWith('PL')
        ? YouTubeMusicEntityType.playlist
        : YouTubeMusicEntityType.album;
    return YouTubeMusicEntity(
      title: title,
      subtitle: subtitle ?? _rendererText(data['subtitle']),
      imageUrl: _thumbnailUrl(data['thumbnailRenderer'] ?? data['thumbnail']),
      browseId: browseId,
      type: type,
    );
  }

  String? _continuationToken(Map<String, dynamic> response) {
    for (final key in ['nextContinuationData', 'continuationCommand']) {
      for (final wrapper in _mapsWithKey(response, key)) {
        final value = wrapper[key];
        if (value is Map) {
          final token = _string(value['continuation'] ?? value['token']);
          if (token.isNotEmpty) return token;
        }
      }
    }
    return null;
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
