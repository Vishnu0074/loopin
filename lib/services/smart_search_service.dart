import '../models/song.dart';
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

/// YouTube Music is the single catalogue and discovery source.
///
/// Search results are returned directly as normalized Loopin songs. There is
/// no secondary catalogue matching, provider fallback, or JioSaavn lookup.
class SmartSearchService implements MusicSearchProvider {
  SmartSearchService({YouTubeMusicService? youtubeMusic})
      : _youtubeMusic = youtubeMusic ?? YouTubeMusicService();

  final YouTubeMusicService _youtubeMusic;

  @override
  Future<SmartSearchPage> search(
    String query, {
    int page = 1,
    String? continuationToken,
  }) async {
    final result = await _youtubeMusic.search(
      query,
      continuationToken: continuationToken,
    );
    return _page(result);
  }

  @override
  Future<SmartSearchPage> browse(
    YouTubeMusicEntity entity, {
    int page = 1,
    String? continuationToken,
  }) async {
    final result = await _youtubeMusic.browse(
      entity.browseId,
      continuationToken: continuationToken,
    );
    return _page(result);
  }

  SmartSearchPage _page(YouTubeMusicSearchPage result) {
    final ids = <String, String>{};
    for (final song in result.tracks) {
      if (song.id.startsWith('ytm:')) {
        ids[song.id] = song.id.substring(4);
      }
    }
    return SmartSearchPage(
      songs: result.tracks,
      entities: result.entities,
      videoIdsBySongId: ids,
      continuationToken: result.continuationToken,
    );
  }

  @override
  Future<List<String>> suggestions(String query) =>
      _youtubeMusic.searchSuggestions(query);

  @override
  Future<List<Song>> discover({int limit = 12}) async {
    final home = await _youtubeMusic.browse('FEmusic_home');
    return home.tracks.take(limit).toList(growable: false);
  }
}
