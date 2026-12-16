import '../models/song.dart';
import 'playback_cache_plan.dart';

/// Web playback keeps streaming. File caching is only available on IO platforms.
class PlaybackCacheService {
  Future<void> ensureReady() async {}

  String? readyPath(String songId) => null;

  Future<PlaybackCacheRun> prefetch({
    required List<Song> songs,
    required Set<String> pinnedIds,
    required Future<String?> Function(Song song) refreshUrl,
    required void Function(Song song, String path) onReady,
  }) async {
    return PlaybackCacheRun.completed;
  }

  Future<int> cachedBytes() async => 0;

  Future<void> clearAll() async {}

  void dispose() {}
}
