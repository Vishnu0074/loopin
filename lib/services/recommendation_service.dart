import 'dart:math';
import '../models/song.dart';
import 'debug_log_service.dart';
import 'monochrome_api.dart';
import 'auth_service.dart';
import 'service_config_service.dart';

final _recommendationLog = LoopinDebugLogService.instance;

class RecommendationService {
  static final RecommendationService _instance = RecommendationService._internal();
  final MonochromeApi _api = MonochromeApi();
  final AuthService _backend = AuthService();
  final ServiceConfigService _services = ServiceConfigService();
  final Map<String, _Taste> _tasteByKey = {};
  final Map<String, DateTime> _recentlyPlayed = {};
  final Map<String, int> _plays = {};
  final Map<String, int> _completions = {};
  final Map<String, int> _skips = {};

  factory RecommendationService() => _instance;
  RecommendationService._internal();

  void recordPlay(Song song) {
    _plays[song.id] = (_plays[song.id] ?? 0) + 1;
    _recentlyPlayed[song.id] = DateTime.now();
    final artist = _normalize(song.artist);
    final album = _normalize(song.album ?? '');
    if (artist.isNotEmpty) {
      _tasteByKey['artist:$artist'] = (_tasteByKey['artist:$artist'] ?? _Taste()).boost();
    }
    if (album.isNotEmpty) {
      _tasteByKey['album:$album'] = (_tasteByKey['album:$album'] ?? _Taste()).boost(amount: .6);
    }
    _recommendationLog.info('RECOMMENDER play: "${song.title}" artist="${song.artist}" plays=${_plays[song.id]}');
    _sendEvent(song,'play');
  }

  void recordCompletion(Song song) {
    _completions[song.id] = (_completions[song.id] ?? 0) + 1;
    final artist = _normalize(song.artist);
    if (artist.isNotEmpty) {
      _tasteByKey['artist:$artist'] = (_tasteByKey['artist:$artist'] ?? _Taste()).boost(amount: .35);
    }
    _recommendationLog.info('RECOMMENDER completion: "${song.title}" completionCount=${_completions[song.id]}');
    _sendEvent(song,'complete');
  }

  void recordSkip(Song song, {required Duration listened}) {
    if (listened < const Duration(seconds: 20)) {
      _skips[song.id] = (_skips[song.id] ?? 0) + 1;
    }
    _recommendationLog.info('RECOMMENDER skip: "${song.title}" listened=${listened.inSeconds}s skips=${_skips[song.id] ?? 0}');
    _sendEvent(song,'skip',position:listened.inSeconds.toDouble());
  }

  Future<List<Song>> buildRecommendations(
    Song current, {
    Iterable<String> excludeIds = const [],
    int limit = 6,
  }) async {
    final excluded = {...excludeIds, current.id};
    final candidates = <Song>{};
    final queries = <String>[
      current.artist,
      if ((current.album ?? '').trim().isNotEmpty) current.album!,
      '${current.title} ${current.artist}',
    ];

    for (final query in queries.take(3)) {
      try {
        final results = await _api.search(query);
        candidates.addAll(results);
      } catch (error) {
        _recommendationLog.warning('RECOMMENDER candidate search failed for "${query}": ${error}');
      }
    }

    if (await _services.enabled('recommendations')) {
      try {
        final payload = candidates.where((song)=>!excluded.contains(song.id)).map((song)=>{'id':song.id,'title':song.title,'artist':song.artist,'album':song.album ?? ''}).toList();
        final response = await _backend.post('/recommendations/next/', {
          'current': {
            'id': current.id,
            'title': current.title,
            'artist': current.artist,
            'album': current.album ?? '',
          },
          'candidates': payload,
          'limit': limit,
        });
        final rankedIds = (response['recommendations'] as List? ?? const []).map((e)=>e['id'].toString()).toList();
        final byId = {for(final song in candidates) song.id:song};
        final remote = rankedIds.map((id)=>byId[id]).whereType<Song>().where((song)=>!excluded.contains(song.id)).take(limit).toList();
        if(remote.isNotEmpty) return remote;
      } catch(error) { _recommendationLog.warning('RECOMMENDER backend ranking unavailable: $error'); }
    }

    final ranked = candidates
        .where((song) => !excluded.contains(song.id))
        .map((song) => _ScoredSong(song, _score(current, song)))
        .toList()
      ..sort((a, b) => b.score.compareTo(a.score));

    final selected = <Song>[];
    for (final item in ranked) {
      if (selected.length >= limit) break;
      selected.add(item.song);
    }

    _recommendationLog.success(
      'RECOMMENDER generated ${selected.length} next song(s) for "${current.title}" from ${candidates.length} candidate(s)',
    );
    return selected;
  }

  Future<void> _sendEvent(Song song,String type,{double position=0}) async {
    if (!await _services.enabled('listening_sync')) return;
    try {
      await _backend.post('/listening/events/', {
        'song_id':song.id,'title':song.title,'artist':song.artist,'album':song.album??'',
        'event_type':type,'position_seconds':position,'duration_seconds':0
      });
    } catch (_) {}
  }

  Future<void> recordLike(Song song)=>_sendEventAsync(song,'like');
  Future<void> recordDislike(Song song)=>_sendEventAsync(song,'dislike');
  Future<Map<String,dynamic>> _sendEventAsync(Song song,String type)async{if(!await _services.enabled('listening_sync'))return {};try{return await _backend.post('/listening/events/',{'song_id':song.id,'title':song.title,'artist':song.artist,'album':song.album??'','event_type':type});}catch(_){return {};}}

  double _score(Song current, Song candidate) {
    final currentArtist = _normalize(current.artist);
    final candidateArtist = _normalize(candidate.artist);
    final currentAlbum = _normalize(current.album ?? '');
    final candidateAlbum = _normalize(candidate.album ?? '');
    var score = 0.0;

    if (currentArtist.isNotEmpty && currentArtist == candidateArtist) {
      score += 48;
    } else if (_sharesToken(currentArtist, candidateArtist)) {
      score += 18;
    }
    if (currentAlbum.isNotEmpty && currentAlbum == candidateAlbum) score += 32;

    final artistTaste = _tasteByKey['artist:$candidateArtist'];
    if (artistTaste != null) score += artistTaste.value * 24;
    final albumTaste = _tasteByKey['album:$candidateAlbum'];
    if (albumTaste != null) score += albumTaste.value * 10;

    final plays = _plays[candidate.id] ?? 0;
    final completions = _completions[candidate.id] ?? 0;
    final skips = _skips[candidate.id] ?? 0;
    score += min(plays, 5) * 4;
    score += min(completions, 5) * 6;
    score -= min(skips, 4) * 14;

    final recent = _recentlyPlayed[candidate.id];
    if (recent != null) {
      final age = DateTime.now().difference(recent);
      if (age < const Duration(hours: 1)) {
        score -= 80;
      } else if (age < const Duration(days: 1)) {
        score -= 35;
      }
    }

    score += candidate.id.hashCode.remainder(7) / 10.0;
    return score;
  }

  bool _sharesToken(String a, String b) {
    if (a.isEmpty || b.isEmpty) return false;
    final left = a.split(RegExp(r'\s+')).where((e) => e.length > 2).toSet();
    final right = b.split(RegExp(r'\s+')).where((e) => e.length > 2).toSet();
    return left.intersection(right).isNotEmpty;
  }

  String _normalize(String value) {
    return value.toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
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
