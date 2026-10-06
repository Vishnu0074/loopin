import 'dart:math';
import '../models/song.dart';
import 'debug_log_service.dart';
import 'monochrome_api.dart';
import 'auth_service.dart';
import 'service_config_service.dart';
import 'track_normalizer.dart';

final _recommendationLog = LoopinDebugLogService.instance;

class RecommendationService {
  static final RecommendationService _instance = RecommendationService._internal();
  final MonochromeApi _api = MonochromeApi();
  final AuthService _backend = AuthService();
  final ServiceConfigService _services = ServiceConfigService();
  final Map<String, _Taste> _tasteByKey = {};
  final Map<String, DateTime> _recentlyPlayed = {};
  final Map<String, DateTime> _recentlyQueued = {};
  final Map<String, DateTime> _queuedFamilyKeys = {};
  final Map<String, int> _queueGeneratedCounts = {};
  final Map<String, int> _plays = {};
  final Map<String, int> _completions = {};
  final Map<String, int> _skips = {};
  final Set<String> _likedIds = {};

  factory RecommendationService() => _instance;
  RecommendationService._internal();

  void recordPlay(Song song) {
    _plays[song.id] = (_plays[song.id] ?? 0) + 1;
    _recentlyPlayed[song.id] = DateTime.now();
    final artist = _normalize(song.artist);
    final album = _normalize(song.album ?? '');
    if (artist.isNotEmpty) _tasteByKey['artist:' + artist] = (_tasteByKey['artist:' + artist] ?? _Taste()).boost();
    if (album.isNotEmpty) _tasteByKey['album:' + album] = (_tasteByKey['album:' + album] ?? _Taste()).boost(amount: .6);
    _sendEvent(song, 'play');
  }

  void recordCompletion(Song song) {
    _completions[song.id] = (_completions[song.id] ?? 0) + 1;
    final key = 'artist:' + _normalize(song.artist);
    _tasteByKey[key] = (_tasteByKey[key] ?? _Taste()).boost(amount: .35);
    _sendEvent(song, 'complete');
  }

  void recordSkip(Song song, {required Duration listened}) {
    if (listened < const Duration(seconds: 20)) _skips[song.id] = (_skips[song.id] ?? 0) + 1;
    _sendEvent(song, 'skip', position: listened.inSeconds.toDouble());
  }

  /// Records auto-generated songs added to the queue to learn algorithm weights
  /// and prevent repeating duplicates in subsequent queue generations.
  void recordQueueGenerated(Iterable<Song> songs) {
    final now = DateTime.now();
    for (final song in songs) {
      if (song.id.isEmpty) continue;
      _recentlyQueued[song.id] = now;
      final family = TrackNormalizer.trackFamilyKey(song);
      _queuedFamilyKeys[family] = now;
      _queueGeneratedCounts[song.id] = (_queueGeneratedCounts[song.id] ?? 0) + 1;

      // Gentle reinforcement to current session taste profile
      final artist = _normalize(song.artist);
      if (artist.isNotEmpty) {
        _tasteByKey['artist:' + artist] = (_tasteByKey['artist:' + artist] ?? _Taste()).boost(amount: 0.1);
      }
      _sendEvent(song, 'queue_generate');
    }
    _recommendationLog.info('Recorded ${songs.length} generated queue songs for algorithm learning');
  }

  Set<String> getRecentFamilyKeys({Duration maxAge = const Duration(hours: 3)}) {
    final cutoff = DateTime.now().subtract(maxAge);
    return _queuedFamilyKeys.entries
        .where((e) => e.value.isAfter(cutoff))
        .map((e) => e.key)
        .toSet();
  }

  Future<List<Song>> buildRecommendations(
    Song current, {
    Iterable<String> excludeIds = const [],
    Iterable<String> excludeFamilyKeys = const [],
    int limit = 30,
  }) async {
    final currentFamily = TrackNormalizer.trackFamilyKey(current);
    final cutoff = DateTime.now().subtract(const Duration(hours: 2));

    final excluded = <String>{
      ...excludeIds,
      current.id,
      ..._recentlyQueued.entries.where((e) => e.value.isAfter(cutoff)).map((e) => e.key),
    };

    final blockedFamilies = <String>{
      ...excludeFamilyKeys,
      currentFamily,
      ..._queuedFamilyKeys.entries.where((e) => e.value.isAfter(cutoff)).map((e) => e.key),
    };

    if (await _services.enabled('recommendations')) {
      try {
        final response = await _backend.post('/recommendations/next/', {
          'current': {
            'id': current.id,
            'title': current.title,
            'artist': current.artist,
            'album': current.album ?? '',
            'language': current.language ?? '',
            'duration': current.durationSeconds ?? 0,
            'tempo': current.tempo ?? 0,
          },
          'exclude_ids': excluded.toList(),
          'limit': max(30, limit),
        });
        final raw = response['recommendations'] as List? ?? const [];
        final remote = <Song>[];
        final seenRemoteFamilies = Set<String>.from(blockedFamilies);

        for (final item in raw.whereType<Map>()) {
          final s = Song(
            id: item['id']?.toString() ?? '',
            title: TrackNormalizer.unescapeHtml(item['title']?.toString() ?? ''),
            artist: TrackNormalizer.unescapeHtml(item['artist']?.toString() ?? 'Unknown Artist'),
            album: item['album'] != null ? TrackNormalizer.unescapeHtml(item['album'].toString()) : null,
            imageUrl: item['imageUrl']?.toString() ?? item['image_url']?.toString() ?? '',
            mediaUrl: '',
            language: item['language']?.toString(),
            durationSeconds: int.tryParse(item['duration']?.toString() ?? ''),
            tempo: double.tryParse(item['tempo']?.toString() ?? ''),
          );
          if (s.id.isEmpty || s.title.isEmpty || excluded.contains(s.id)) continue;
          final fam = TrackNormalizer.trackFamilyKey(s);
          if (seenRemoteFamilies.contains(fam)) continue;
          if (remote.any((existing) => TrackNormalizer.isDuplicate(existing, s))) continue;
          seenRemoteFamilies.add(fam);
          remote.add(s);
        }

        if (remote.isNotEmpty) {
          _recommendationLog.success('Backend recommendations: ' + remote.length.toString() + ' songs');
          return remote;
        }
      } catch (error) {
        _recommendationLog.warning('Backend recommendation request failed: ' + error.toString());
      }
    }

    final candidatePool = <Song>[];
    final candidateFamilies = Set<String>.from(blockedFamilies);

    void addCandidate(Song song) {
      if (song.id.isEmpty || song.title.isEmpty || excluded.contains(song.id)) return;
      final fam = TrackNormalizer.trackFamilyKey(song);
      if (candidateFamilies.contains(fam)) return;
      if (candidatePool.any((existing) => TrackNormalizer.isDuplicate(existing, song))) return;
      candidateFamilies.add(fam);
      candidatePool.add(song);
    }

    for (var page = 1; page <= 3; page++) {
      for (final query in <String>[
        current.artist,
        if ((current.album ?? '').trim().isNotEmpty) current.album!,
        if ((current.language ?? '').trim().isNotEmpty) current.language! + ' songs',
        TrackNormalizer.normalizeTitle(current.title) + ' ' + TrackNormalizer.primaryArtist(current.artist),
      ]) {
        try {
          final fetched = await _api.searchPage(query, page: page, limit: 20);
          for (final song in fetched) {
            addCandidate(song);
          }
        } catch (error) {
          _recommendationLog.warning('Fallback recommendation search failed: ' + error.toString());
        }
      }
    }

    final ranked = candidatePool
        .map((song) => _ScoredSong(song, _score(current, song)))
        .toList()
      ..sort((a, b) => b.score.compareTo(a.score));

    final result = <Song>[];
    final artists = <String, int>{};
    final selectedFamilies = Set<String>.from(blockedFamilies);

    for (final item in ranked) {
      final song = item.song;
      final family = TrackNormalizer.trackFamilyKey(song);
      if (selectedFamilies.contains(family)) continue;
      if (result.any((existing) => TrackNormalizer.isDuplicate(existing, song))) continue;

      final artist = _normalize(TrackNormalizer.primaryArtist(song.artist));
      if (artist.isNotEmpty && (artists[artist] ?? 0) >= 2) continue;

      result.add(song);
      selectedFamilies.add(family);
      if (artist.isNotEmpty) {
        artists[artist] = (artists[artist] ?? 0) + 1;
      }
      if (result.length >= limit) break;
    }
    return result;
  }

  Future<void> _sendEvent(Song song, String type, {double position = 0}) async {
    if (!await _services.enabled('listening_sync')) return;
    try {
      await _backend.post('/listening/events/', {
        'song_id': song.id, 'title': song.title, 'artist': song.artist,
        'album': song.album ?? '', 'event_type': type,
        'position_seconds': position, 'duration_seconds': song.durationSeconds ?? 0,
        'metadata': {'image_url': song.imageUrl, 'language': song.language ?? '', 'tempo': song.tempo ?? 0},
      });
    } catch (_) {}
  }

  bool isLiked(String songId) => _likedIds.contains(songId);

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

  Future<void> recordDislike(Song song) async {
    if (!await _services.enabled('listening_sync')) throw StateError(await _services.message('listening_sync'));
    await _backend.post('/listening/events/', {
      'song_id': song.id, 'title': song.title, 'artist': song.artist,
      'album': song.album ?? '', 'event_type': 'dislike',
      'position_seconds': 0, 'duration_seconds': song.durationSeconds ?? 0,
      'metadata': {'image_url': song.imageUrl},
    });
  }

  double _score(Song current, Song candidate) {
    final currentArtist = _normalize(current.artist);
    final candidateArtist = _normalize(candidate.artist);
    final currentLanguage = _normalize(current.language ?? '');
    final candidateLanguage = _normalize(candidate.language ?? '');
    var score = 0.0;
    if (currentLanguage.isNotEmpty && candidateLanguage == currentLanguage) score += 25;
    if (currentArtist == candidateArtist) score += 6;
    if (_likedIds.contains(candidate.id)) score += 50;
    score += (_tasteByKey['artist:' + candidateArtist]?.value ?? 0) * 18;
    score += (_tasteByKey['album:' + _normalize(candidate.album ?? '')]?.value ?? 0) * 4;
    final currentTempo = current.tempo ?? 0;
    final candidateTempo = candidate.tempo ?? 0;
    if (currentTempo > 0 && candidateTempo > 0) {
      score += max(0, 18 - (currentTempo - candidateTempo).abs() * .35);
    } else if (current.durationSeconds != null && candidate.durationSeconds != null) {
      score += max(0, 12 - (current.durationSeconds! - candidate.durationSeconds!).abs() * .08);
    }
    score += min(_plays[candidate.id] ?? 0, 5) * 4;
    score += min(_completions[candidate.id] ?? 0, 5) * 6;
    score -= min(_skips[candidate.id] ?? 0, 4) * 18;
    final recent = _recentlyPlayed[candidate.id];
    if (recent != null) {
      final age = DateTime.now().difference(recent);
      if (age < const Duration(hours: 1)) score -= 80;
      else if (age < const Duration(days: 1)) score -= 35;
    }
    final recentQueued = _recentlyQueued[candidate.id];
    if (recentQueued != null) {
      final queueAge = DateTime.now().difference(recentQueued);
      if (queueAge < const Duration(hours: 1)) score -= 75;
      else if (queueAge < const Duration(hours: 3)) score -= 35;
    }
    final queuedCount = _queueGeneratedCounts[candidate.id] ?? 0;
    if (queuedCount > 0) score -= min(queuedCount * 15, 60);

    return score + candidate.id.hashCode.remainder(17) / 10.0;
  }

  String _normalize(String value) => TrackNormalizer.unescapeHtml(value)
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

class _Taste {
  double value = 0;
  _Taste boost({double amount = 1}) {
    value = min(5, value + amount);
    return this;
  }
}

class _ScoredSong {
  final Song song;
  final double score;
  const _ScoredSong(this.song, this.score);
}
