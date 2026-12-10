import 'dart:async';
import '../models/song.dart';
import 'debug_log_service.dart';
import 'auth_service.dart';
import 'service_config_service.dart';
import 'track_normalizer.dart';
import 'stats_service.dart';
import 'youtube_music_service.dart';

final _recommendationLog = LoopinDebugLogService.instance;

bool _isBlockedRecommendationAlbum(String? album) =>
    (album ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim() ==
    'top trending love songs';

class RecommendationService {
  static final RecommendationService _instance = RecommendationService._internal();
  final AuthService _backend = AuthService();
  final ServiceConfigService _services = ServiceConfigService();
  final Set<String> _likedIds = {};

  factory RecommendationService() => _instance;
  RecommendationService._internal();

  void recordPlay(Song song) {
    // A track start is not proof that the listener actually played the song.
    // The listening tracker submits `played` only after 120 seconds listened.
    _recommendationLog.record('listening.track_started', {
      'song_id': song.id,
      'title': song.title,
    });
  }

  void recordCompletion(Song song, {String? sessionId}) {
    unawaited(StatsService().recordPlaybackMarker(
      song,
      'complete',
      positionSeconds: song.durationSeconds?.toDouble() ?? 0,
      sessionId: sessionId,
    ));
  }

  void recordSkip(Song song, {required Duration listened, String? sessionId}) {
    unawaited(StatsService().recordPlaybackMarker(
      song,
      'skip',
      positionSeconds: listened.inSeconds.toDouble(),
      sessionId: sessionId,
    ));
  }

  /// The backend now owns recommendation filtering. Flutter only reports which
  /// songs are currently in the local playback queue and consumes the already
  /// filtered queue returned by Django.
  void recordQueueGenerated(Iterable<Song> songs) {
    final batch = songs.where((song) => song.id.isNotEmpty).toList();
    // Generated candidates are recommendation telemetry, not listening
    // events. Keep local diagnostics without polluting /listening/events/.
    _recommendationLog.record('recommendation.generated_batch', {
      'count': batch.length,
      'tracks': batch.take(50).map((song) => {
        'id': song.id,
        'title': song.title,
        'artist': song.artist,
        'album': song.album,
      }).toList(),
    });
    _recommendationLog.info('Generated queue locally; no listening events submitted (${batch.length})');
  }

  Future<List<Song>> _loadSharedRecommendations(
    String endpoint,
    Map<String, dynamic> payload, {
    bool authenticated = true,
  }) async {
    final response = await _backend.post(
      endpoint,
      payload,
      authenticated: authenticated,
    );
    final raw = response['queue'] as List? ?? const [];
    return raw.whereType<Map>().map((item) {
      final data = Map<String, dynamic>.from(item);
      return Song(
        id: data['id']?.toString() ?? '',
        title: TrackNormalizer.unescapeHtml(data['title']?.toString() ?? ''),
        artist: TrackNormalizer.unescapeHtml(data['artist']?.toString() ?? 'Unknown Artist'),
        album: data['album']?.toString(),
        imageUrl: data['imageUrl']?.toString() ?? data['image_url']?.toString() ?? '',
        mediaUrl: data['media_url']?.toString() ?? '',
        durationSeconds: int.tryParse(data['duration']?.toString() ?? ''),
        language: data['language']?.toString(),
        genre: data['genre']?.toString(),
      );
    }).where((song) => song.id.isNotEmpty && song.title.isNotEmpty).toList();
  }

  /// Discover is served by the shared Cloudflare recommendation API.
  Future<List<Song>> loadDiscoverFeed({int limit = 36}) =>
      _loadSharedRecommendations(
        '/recommendations/youtube/discover/',
        {'query': 'popular songs India', 'limit': limit.clamp(1, 50).toInt()},
        authenticated: false,
      );

  /// Mix is generated server-side from the authenticated user's liked songs.
  Future<List<Song>> loadPersonalMix({int limit = 25}) =>
      _loadSharedRecommendations(
        '/recommendations/youtube/mix/',
        {'limit': limit.clamp(1, 50).toInt()},
      );

  /// Repeat uses the user's next most recent liked track as its radio seed.
  Future<List<Song>> loadRepeatPlaylist({int limit = 25}) =>
      _loadSharedRecommendations(
        '/recommendations/youtube/repeat/',
        {'limit': limit.clamp(1, 50).toInt()},
      );

  /// Public recommendation entry point used by the app. Always delegates to
  /// YouTube Music V2; the legacy backend implementation is retained below
  /// under [buildLegacyRecommendations] for future integration work only.
  Future<List<Song>> buildRecommendations(
    Song current, {
    int limit = 30,
    Iterable<Song> currentQueue = const [],
    Iterable<Song> candidates = const [],
    String endpoint = '/recommendations/next/',
  }) async {
    if (current.id.isEmpty || current.title.trim().isEmpty) {
      return loadDiscoverFeed(limit: limit);
    }
    final generated = await YouTubeMusicService().recommendationsFor(
      current,
      limit: limit.clamp(1, 50).toInt(),
    );
    final excluded = currentQueue.map((song) => song.id).toSet()
      ..add(current.id);
    final seen = <String>{};
    return generated.where((song) =>
      song.id.isNotEmpty && !excluded.contains(song.id) && seen.add(song.id)
    ).take(limit.clamp(1, 50).toInt()).toList();
  }

  /// Preserved legacy implementation. It is intentionally not called by any
  /// active recommendation flow and can be re-integrated independently later.
  @Deprecated('Use buildRecommendations (YouTube V2) for active app flows.')
  Future<List<Song>> buildLegacyRecommendations(
    Song current, {
    int limit = 30,
    Iterable<Song> currentQueue = const [],
    Iterable<Song> candidates = const [],
    String endpoint = '/recommendations/next/',
  }) async {
    if (!await _services.enabled('recommendations')) return const [];

    final queue = <Song>[];
    final seenIds = <String>{};

    for (final song in currentQueue) {
      if (song.id.isEmpty || seenIds.contains(song.id) ||
          _isBlockedRecommendationAlbum(song.album)) {
        continue;
      }
      seenIds.add(song.id);
      queue.add(song);
    }

    if (queue.length > 120) {
      queue.removeRange(0, queue.length - 120);
    }

    final payload = {
      'current': _songPayload(current),
      'queue': queue.map(_songPayload).toList(),
      'candidates': candidates.map(_songPayload).toList(),
      'limit': limit.clamp(1, 50).toInt(),
    };
    _recommendationLog.record('recommendation.legacy_request', {
      'endpoint': endpoint,
      'current_track': _songPayload(current),
      'current_queue_count': queue.length,
      'supplied_candidate_count': candidates.length,
      'requested_limit': limit.clamp(1, 50).toInt(),
    });

    Map<String, dynamic> response;
    try {
      response = await _backend.post(endpoint, payload);
    } on AuthException catch (error) {
      if (error.statusCode != 401) rethrow;
      response = await _backend.post(endpoint, payload, authenticated: false);
    }

    final raw = (response['queue'] ?? response['recommendations']) as List? ?? const [];
    final result = <Song>[];
    for (final item in raw.whereType<Map>()) {
      final rawAlbum = item['album']?.toString();
      final song = Song(
        id: item['id']?.toString() ?? '',
        title: TrackNormalizer.unescapeHtml(item['title']?.toString() ?? ''),
        artist: TrackNormalizer.unescapeHtml(item['artist']?.toString() ?? 'Unknown Artist'),
        album: rawAlbum != null ? TrackNormalizer.unescapeHtml(rawAlbum) : null,
        imageUrl: item['imageUrl']?.toString() ?? item['image_url']?.toString() ?? '',
        mediaUrl: item['media_url']?.toString() ?? '',
        language: item['language']?.toString(),
        durationSeconds: int.tryParse(item['duration']?.toString() ?? ''),
        tempo: double.tryParse(item['tempo']?.toString() ?? ''),
        genre: item['genre']?.toString() ?? item['category']?.toString(),
      );
      if (song.id.isNotEmpty && song.title.isNotEmpty &&
          !_isBlockedRecommendationAlbum(song.album)) {
        result.add(song);
      }
    }
    return result;
  }

  Map<String, dynamic> _songPayload(Song song) => {
    'id': song.id,
    'title': song.title,
    'artist': song.artist,
    'album': song.album ?? '',
    'language': song.language ?? '',
    'duration': song.durationSeconds ?? 0,
    'tempo': song.tempo ?? 0,
    'genre': song.genre ?? '',
  };

  bool isLiked(String songId) => _likedIds.contains(songId);

  void clearLocalPersonalData() => _likedIds.clear();

  void setLikeLocally(String songId, bool liked) {
    if (liked) {
      _likedIds.add(songId);
    } else {
      _likedIds.remove(songId);
    }
  }

  Future<void> syncLike(Song song, bool liked) async {
    if (!await _services.enabled('listening_sync')) {
      throw StateError(await _services.message('listening_sync'));
    }
    try {
      final response = await _backend.post('/listening/likes/', {
        'song_id': song.id, 'title': song.title, 'artist': song.artist,
        'album': song.album ?? '', 'image_url': song.imageUrl,
        'metadata': {'language': song.language ?? '', 'genre': song.genre ?? '', 'tempo': song.tempo ?? 0},
      });
      final serverLiked = response['liked'] == true;
      if (serverLiked != liked) {
        throw StateError('The server returned an unexpected like state.');
      }
      setLikeLocally(song.id, serverLiked);
    } catch (error) {
      throw StateError(error.toString());
    }
  }

  Future<bool> toggleLike(Song song) async {
    final liked = !isLiked(song.id);
    setLikeLocally(song.id, liked);
    try {
      await syncLike(song, liked);
      return liked;
    } catch (error) {
      setLikeLocally(song.id, !liked);
      throw StateError(error.toString());
    }
  }

  Future<Set<String>> loadLikedIds() async {
    try {
      final response = await _backend.get('/listening/likes/');
      final ids = (response['likes'] as List? ?? const []).whereType<Map>()
          .map((item) => item['song_id']?.toString() ?? '')
          .where((id) => id.isNotEmpty).toSet();
      _likedIds..clear()..addAll(ids);
    } catch (_) {}
    return Set<String>.from(_likedIds);
  }

  Future<List<Song>> loadLikedSongs() async {
    final response = await _backend.get('/listening/likes/');
    return (response['likes'] as List? ?? const []).whereType<Map>().map((item) => Song(
      id: item['song_id']?.toString() ?? '', title: item['title']?.toString() ?? '',
      artist: item['artist']?.toString() ?? 'Unknown Artist', album: item['album']?.toString(),
      imageUrl: item['image_url']?.toString() ?? '', mediaUrl: '',
    )).where((song) => song.id.isNotEmpty).toList();
  }

  Future<void> recordLike(Song song) => toggleLike(song).then((_) {});

}
