import 'dart:async';

import '../models/song.dart';
import 'debug_log_service.dart';
import 'local_music_store.dart';
import 'stats_service.dart';
import 'youtube_music_catalog.dart';

final _recommendationLog = LoopinDebugLogService.instance;

bool _isBlockedRecommendationAlbum(String? album) =>
    (album ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim() ==
    'top trending love songs';

class RecommendationService {
  static final RecommendationService _instance =
      RecommendationService._internal();
  factory RecommendationService() => _instance;
  RecommendationService._internal();

  final LocalMusicStore _local = LocalMusicStore();
  final YouTubeMusicCatalog _youtube = YouTubeMusicCatalog();
  final Set<String> _likedIds = {};

  void recordPlay(Song song) {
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

  void recordQueueGenerated(Iterable<Song> songs) {
    final batch = songs.where((song) => song.id.isNotEmpty).toList();
    _recommendationLog.record('recommendation.generated_batch', {
      'count': batch.length,
      'tracks': batch.take(50).map((song) => {
        'id': song.id,
        'title': song.title,
        'artist': song.artist,
        'album': song.album,
      }).toList(),
    });
    _recommendationLog.info(
      'Generated local/YouTube Music candidate batch (${batch.length})',
    );
  }

  Future<List<Song>> loadDiscoverFeed({int limit = 36}) async {
    final cached = await _cachedDiscoveryPool();
    if (cached.isNotEmpty) return cached.take(limit).toList();
    try {
      return await _youtube.searchPage('trending music India', limit: limit);
    } catch (_) {
      return const [];
    }
  }

  Future<List<Song>> loadPersonalMix({int limit = 25}) async {
    final liked = await _local.likedSongs();
    final history = await _historySongs();
    final pool = _deduplicate([
      ...liked,
      ...history,
      ...(await _cachedDiscoveryPool()),
    ]);
    return pool.take(limit).toList();
  }

  Future<List<Song>> loadRepeatPlaylist({int limit = 25}) async {
    final stats = await StatsService().getCombinedStats();
    final top = (stats['top_songs'] as List? ?? const [])
        .whereType<Map>()
        .map((row) => Song(
          id: row['song_id']?.toString() ?? '',
          title: row['title']?.toString() ?? '',
          artist: row['artist']?.toString() ?? 'Unknown Artist',
          imageUrl: Song.highQualityArtworkUrl(row['image_url']?.toString()),
          mediaUrl: '',
        ))
        .where((song) => song.id.isNotEmpty && song.title.isNotEmpty)
        .toList();
    final liked = await _local.likedSongs();
    return _deduplicate([...top, ...liked]).take(limit).toList();
  }

  /// Recommendations use local history/library context and YouTube Music radio.
  /// Django is not required. If YouTube is unavailable, cached metadata is
  /// used as a fallback; playback still needs a live stream or local file.
  Future<List<Song>> buildRecommendations(
    Song current, {
    int limit = 30,
    Iterable<Song> currentQueue = const [],
    Iterable<Song> candidates = const [],
    String endpoint = '/recommendations/next/',
  }) async {
    final requestedLimit = limit.clamp(1, 50).toInt();
    final seenIds = currentQueue.map((song) => song.id).toSet();
    final seenKeys = currentQueue.map(_trackKey).toSet();
    if (current.id.isNotEmpty) {
      seenIds.add(current.id);
      seenKeys.add(_trackKey(current));
    }

    final result = <Song>[];
    void appendUnique(Iterable<Song> songs) {
      if (result.length >= requestedLimit) return;
      for (final song in songs) {
        if (song.id.isEmpty ||
            song.title.isEmpty ||
            _isBlockedRecommendationAlbum(song.album) ||
            !seenIds.add(song.id) ||
            !seenKeys.add(_trackKey(song))) {
          continue;
        }
        result.add(song);
        if (result.length >= requestedLimit) return;
      }
    }

    // Consume the local metadata pool first so queue refills remain immediate
    // and useful when the device has no network connection.
    appendUnique(candidates);
    appendUnique(await _cachedDiscoveryPool());

    if (result.length < requestedLimit && current.id.isNotEmpty) {
      try {
        final radio = await _youtube.recommendationsFor(
          current,
          limit: requestedLimit,
        );
        appendUnique(radio);
      } catch (error) {
        _recommendationLog.warning(
          'YouTube Music radio unavailable; retaining cached local candidates: $error',
        );
      }
    }

    if (result.length < requestedLimit) {
      try {
        final query = current.id.isEmpty
            ? 'trending music India'
            : '${current.artist} ${current.title}'.trim();
        appendUnique(await _youtube.searchPage(query, limit: requestedLimit));
      } catch (_) {}
    }

    _recommendationLog.record('recommendation.local_response', {
      'seed': current.id,
      'requested': requestedLimit,
      'returned': result.length,
      'source': 'youtube_music_and_local_cache',
    });
    return result;
  }

  Future<List<Song>> _cachedDiscoveryPool() async {
    final sections = await _local.homepageSections();
    final songs = <Song>[];
    for (final section in sections.values) {
      songs.addAll(section);
    }
    songs.addAll(await _local.likedSongs());
    songs.addAll(await _historySongs());
    return _deduplicate(songs);
  }

  Future<List<Song>> _historySongs() async {
    final rows = await _local.listeningHistory();
    return rows.map((row) => Song(
      id: row['song_id']?.toString() ?? row['id']?.toString() ?? '',
      title: row['title']?.toString() ?? '',
      artist: row['artist']?.toString() ?? 'Unknown Artist',
      album: row['album']?.toString(),
      imageUrl: Song.highQualityArtworkUrl(row['cover_image']?.toString()),
      mediaUrl: '',
      durationSeconds: (row['duration_seconds'] as num?)?.toInt(),
      language: row['language']?.toString(),
      genre: row['genre']?.toString(),
    )).where((song) => song.id.isNotEmpty && song.title.isNotEmpty).toList();
  }

  List<Song> _deduplicate(Iterable<Song> songs) {
    final result = <Song>[];
    final ids = <String>{};
    final keys = <String>{};
    for (final song in songs) {
      if (song.id.isEmpty ||
          song.title.isEmpty ||
          _isBlockedRecommendationAlbum(song.album) ||
          !ids.add(song.id) ||
          !keys.add(_trackKey(song))) {
        continue;
      }
      result.add(song);
    }
    return result;
  }

  String _trackKey(Song song) {
    String clean(String value) => value
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return '${clean(song.title)}|${clean(song.artist)}';
  }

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
    await _local.setLiked(song, liked);
    setLikeLocally(song.id, liked);
  }

  Future<bool> toggleLike(Song song) async {
    final liked = await _local.toggleLike(song);
    setLikeLocally(song.id, liked);
    return liked;
  }

  Future<Set<String>> loadLikedIds() async {
    final songs = await _local.likedSongs();
    _likedIds
      ..clear()
      ..addAll(songs.map((song) => song.id));
    return Set<String>.from(_likedIds);
  }

  Future<List<Song>> loadLikedSongs() async => _local.likedSongs();

  Future<void> recordLike(Song song) async {
    await toggleLike(song);
  }
}
