import '../models/song.dart';
import 'debug_log_service.dart';
import 'monochrome_api.dart';
import 'youtube_music_service.dart';

class SmartSearchPage {
  const SmartSearchPage({
    required this.songs,
    required this.entities,
    required this.videoIdsBySongId,
    this.continuationToken,
    this.usedFallback = false,
  });

  final List<Song> songs;
  final List<YouTubeMusicEntity> entities;
  final Map<String, String> videoIdsBySongId;
  final String? continuationToken;
  final bool usedFallback;
}

abstract interface class MusicSearchProvider {
  Future<SmartSearchPage> search(
    String query, {
    int page = 1,
    String? continuationToken,
  });

  Future<SmartSearchPage> browse(
    YouTubeMusicEntity entity, {
    int page = 1,
    String? continuationToken,
  });

  Future<List<String>> suggestions(String query);

  Future<List<Song>> discover({int limit = 12});
}

/// Combines YouTube Music discovery metadata with playable catalog tracks.
/// YouTube video IDs are never passed to the playback service.
class SmartSearchService implements MusicSearchProvider {
  SmartSearchService({
    YouTubeMusicService? youtubeMusic,
    MonochromeApi? catalog,
  }) : _youtubeMusic = youtubeMusic ?? YouTubeMusicService(),
       _catalog = catalog ?? MonochromeApi();

  final YouTubeMusicService _youtubeMusic;
  final MonochromeApi _catalog;
  final _log = LoopinDebugLogService.instance;

  @override
  Future<SmartSearchPage> search(
    String query, {
    int page = 1,
    String? continuationToken,
  }) async {
    final catalogFuture = _catalog.searchPage(query, page: page);
    var usedFallback = false;
    final discoveryFuture = _youtubeMusic
        .search(query, continuationToken: continuationToken)
        .then<YouTubeMusicSearchPage?>((page) => page, onError: (
          Object error,
          StackTrace stackTrace,
        ) {
          usedFallback = true;
          _log.warning(
            'YouTube Music search failed; using catalog results: $error',
          );
          return null;
        });
    final discovery = await discoveryFuture;
    final catalogSongs = await catalogFuture;
    final ranked = _rank(catalogSongs, discovery?.tracks ?? const []);
    return SmartSearchPage(
      songs: ranked.songs,
      entities: discovery?.entities ?? const [],
      videoIdsBySongId: ranked.videoIdsBySongId,
      continuationToken: discovery?.continuationToken,
      usedFallback: usedFallback || ranked.usedFallback,
    );
  }

  @override
  Future<SmartSearchPage> browse(
    YouTubeMusicEntity entity, {
    int page = 1,
    String? continuationToken,
  }) async {
    final query = [entity.title, entity.subtitle]
        .where((part) => part.trim().isNotEmpty)
        .join(' ')
        .trim();
    final catalogFuture = _catalog.searchPage(query, page: page);
    var usedFallback = false;
    final discoveryFuture = _youtubeMusic
        .browse(entity.browseId, continuationToken: continuationToken)
        .then<YouTubeMusicSearchPage?>((page) => page, onError: (
          Object error,
          StackTrace stackTrace,
        ) {
          usedFallback = true;
          _log.warning(
            'YouTube Music browse failed; using catalog results: $error',
          );
          return null;
        });
    final discovery = await discoveryFuture;
    final catalogSongs = await catalogFuture;
    final ranked = _rank(catalogSongs, discovery?.tracks ?? const []);
    return SmartSearchPage(
      songs: ranked.songs,
      entities: discovery?.entities ?? const [],
      videoIdsBySongId: ranked.videoIdsBySongId,
      continuationToken: discovery?.continuationToken,
      usedFallback: usedFallback,
    );
  }

  @override
  Future<List<String>> suggestions(String query) async {
    final clean = query.trim();
    if (clean.isEmpty) return const [];
    try {
      final suggestions = await _youtubeMusic.searchSuggestions(clean);
      if (suggestions.isNotEmpty) return suggestions;
    } catch (error) {
      _log.warning(
        'YouTube Music suggestions failed; using catalog suggestions: $error',
      );
    }

    final songs = await _catalog.searchPage(clean, limit: 6);
    final values = <String>[];
    final seen = <String>{};
    for (final song in songs) {
      for (final value in [song.title, song.artist]) {
        final suggestion = value.trim();
        if (suggestion.isNotEmpty &&
            seen.add(suggestion.toLowerCase())) {
          values.add(suggestion);
        }
      }
      if (values.length >= 8) break;
    }
    return values;
  }

  @override
  Future<List<Song>> discover({int limit = 12}) async {
    final home = await _youtubeMusic.browse('FEmusic_home');
    final tracks = home.tracks.take(limit).toList();
    final resolved = await Future.wait(
      tracks.map((track) async {
        final query = '${track.title} ${track.artist}'.trim();
        final candidates = await _catalog.searchPage(query, limit: 5);
        return _rank(candidates, [track])
            .songs
            .where((song) => _matchScore(track, song) > 0)
            .firstOrNull;
      }),
    );
    final seen = <String>{};
    return resolved
        .whereType<Song>()
        .where((song) => seen.add(song.id))
        .toList();
  }

  _RankedTracks _rank(List<Song> catalog, List<Song> discovery) {
    final unmatched = <Song>[];
    final seenIds = <String>{};
    final seenMetadata = <String>{};
    for (final song in catalog) {
      final metadataKey =
          '${_normalize(song.title)}\u0000${_normalize(song.artist)}';
      if (seenIds.add(song.id) && seenMetadata.add(metadataKey)) {
        unmatched.add(song);
      }
    }
    final songs = <Song>[];
    final videoIds = <String, String>{};

    for (final track in discovery) {
      var bestIndex = -1;
      var bestScore = 0;
      for (var index = 0; index < unmatched.length; index++) {
        final score = _matchScore(track, unmatched[index]);
        if (score > bestScore) {
          bestScore = score;
          bestIndex = index;
        }
      }
      if (bestIndex < 0) continue;

      final playable = unmatched.removeAt(bestIndex);
      songs.add(playable);
      videoIds[playable.id] = track.id.substring('ytm:'.length);
    }
    // Keep YouTube Music's ordering and result set authoritative whenever
    // at least one discovery track can be mapped to a playable catalog song.
    // Appending the rest of the catalog here makes a successful YouTube search
    // look like a catalog (JioSaavn/Monochrome) search again.
    final usedFallback = songs.isEmpty;
    if (usedFallback) {
      songs.addAll(unmatched);
    }
    return _RankedTracks(songs, videoIds, usedFallback: usedFallback);
  }

  int _matchScore(Song discovery, Song catalog) {
    final targetTitle = _normalize(discovery.title);
    final candidateTitle = _normalize(catalog.title);
    if (targetTitle.isEmpty || candidateTitle.isEmpty) return 0;

    var score = 0;
    if (targetTitle == candidateTitle) {
      score += 4;
    } else if (targetTitle.contains(candidateTitle) ||
        candidateTitle.contains(targetTitle)) {
      score += 2;
    } else {
      return 0;
    }
    final targetArtist = _normalize(discovery.artist);
    final candidateArtist = _normalize(catalog.artist);
    if (targetArtist.isNotEmpty &&
        candidateArtist.isNotEmpty &&
        (targetArtist == candidateArtist ||
            targetArtist.contains(candidateArtist) ||
            candidateArtist.contains(targetArtist))) {
      score += 3;
    }
    return score;
  }

  String _normalize(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

class _RankedTracks {
  const _RankedTracks(
    this.songs,
    this.videoIdsBySongId, {
    required this.usedFallback,
  });

  final List<Song> songs;
  final Map<String, String> videoIdsBySongId;
  final bool usedFallback;
}

extension<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
