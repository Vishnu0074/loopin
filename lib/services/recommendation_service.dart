import 'dart:async';
import '../models/song.dart';
import 'debug_log_service.dart';
import 'auth_service.dart';
import 'local_data_service.dart';
import 'realtime_player_service.dart';
import 'service_config_service.dart';
import 'track_normalizer.dart';
import 'stats_service.dart';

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

  Future<List<Song>> loadDiscoverFeed({int limit = 36}) => buildRecommendations(
    const Song(id: '', title: '', artist: '', imageUrl: '', mediaUrl: ''),
    limit: limit,
    endpoint: '/recommendations/discover/',
  );

  Future<List<Song>> loadPersonalMix({int limit = 25}) => buildRecommendations(
    const Song(id: '', title: '', artist: '', imageUrl: '', mediaUrl: ''),
    limit: limit,
    endpoint: '/recommendations/mix/',
  );

  Future<List<Song>> loadRepeatPlaylist({int limit = 25}) => buildRecommendations(
    const Song(id: '', title: '', artist: '', imageUrl: '', mediaUrl: ''),
    limit: limit,
    endpoint: '/recommendations/repeat/',
  );

  Future<List<Song>> buildRecommendations(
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

    // Keep the request bounded during long listening sessions. Django also
    // blocks recently generated songs from listening history, so the complete
    // lifetime queue does not need to be sent on every refill request.
    if (queue.length > 120) {
      queue.removeRange(0, queue.length - 120);
    }

    final payload = {
      'current': _songPayload(current),
      'queue': queue.map(_songPayload).toList(),
      'candidates': candidates.map(_songPayload).toList(),
      'limit': limit.clamp(1, 50).toInt(),
    };
    _recommendationLog.record('recommendation.request', {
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
      // A stale/expired access token must not leave guest playback with an
      // empty queue. Retry this public endpoint without credentials; valid
      // tokens still use the personalized authenticated response above.
      if (error.statusCode != 401) rethrow;
      _recommendationLog.warning(
        'Recommendation auth expired; retrying public discovery without credentials.',
      );
      response = await _backend.post(
        endpoint,
        payload,
        authenticated: false,
      );
    }

    final raw = (response['queue'] ?? response['recommendations']) as List? ?? const [];
    final result = <Song>[];

    for (final item in raw.whereType<Map>()) {
      final rawAlbum = item['album']?.toString();
      final song = Song(
        id: item['id']?.toString() ?? '',
        title: TrackNormalizer.unescapeHtml(item['title']?.toString() ?? ''),
        artist: TrackNormalizer.unescapeHtml(
          item['artist']?.toString() ?? 'Unknown Artist',
        ),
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

    _recommendationLog.record('recommendation.response', {
      'endpoint': endpoint,
      'response_count': result.length,
      'requested_limit': limit.clamp(1, 50).toInt(),
      'response_tracks': result.take(50).map((song) => {
        'id': song.id,
        'title': song.title,
        'artist': song.artist,
        'album': song.album,
        'language': song.language,
        'genre': song.genre,
      }).toList(),
    });
    _recommendationLog.success('Backend filtered queue: ${result.length} songs');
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

  void clearLocalPersonalData() {
    _likedIds.clear();
    unawaited(LocalDataService().saveLikedSongs(const []));
  }

  void setLikeLocally(String songId, bool liked) {
    if (liked) {
      _likedIds.add(songId);
    } else {
      _likedIds.remove(songId);
    }
  }

  Future<void> syncLike(Song song, bool liked) async {
    await RealtimePlayerService().initializeMode();
    if (RealtimePlayerService().standaloneMode) {
      final current = await LocalDataService().loadLikedSongs();
      final updated = liked
          ? [song, ...current.where((s) => s.id != song.id)]
          : current.where((s) => s.id != song.id).toList();
      await LocalDataService().saveLikedSongs(updated);
      setLikeLocally(song.id, liked);
      return;
    }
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
      final current = await LocalDataService().loadLikedSongs();
      final updated = serverLiked
          ? [song, ...current.where((s) => s.id != song.id)]
          : current.where((s) => s.id != song.id).toList();
      await LocalDataService().saveLikedSongs(updated);
    } catch (error) {
      throw StateError(error.toString());
    }
  }

  Future<bool> toggleLike(Song song) async {
    await RealtimePlayerService().initializeMode();
    if (RealtimePlayerService().standaloneMode) {
      final liked = await LocalDataService().toggleLike(song);
      setLikeLocally(song.id, liked);
      return liked;
    }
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
    final localIds = await LocalDataService().loadLikedIds();
    _likedIds
      ..clear()
      ..addAll(localIds);
    await RealtimePlayerService().initializeMode();
    if (RealtimePlayerService().standaloneMode) {
      return Set<String>.from(_likedIds);
    }
    try {
      final songs = await loadLikedSongs();
      _likedIds
        ..clear()
        ..addAll(songs.map((s) => s.id));
    } catch (_) {}
    return Set<String>.from(_likedIds);
  }

  Future<List<Song>> loadLikedSongs() async {
    await RealtimePlayerService().initializeMode();
    if (RealtimePlayerService().standaloneMode) {
      return LocalDataService().loadLikedSongs();
    }
    try {
      final response = await _backend.get('/listening/likes/');
      final songs = (response['likes'] as List? ?? const []).whereType<Map>().map((item) => Song(
        id: item['song_id']?.toString() ?? '', title: item['title']?.toString() ?? '',
        artist: item['artist']?.toString() ?? 'Unknown Artist', album: item['album']?.toString(),
        imageUrl: item['image_url']?.toString() ?? '', mediaUrl: '',
      )).where((song) => song.id.isNotEmpty).toList();
      await LocalDataService().saveLikedSongs(songs);
      return songs;
    } catch (_) {
      return LocalDataService().loadLikedSongs();
    }
  }

  Future<void> recordLike(Song song) => toggleLike(song).then((_) {});

}
