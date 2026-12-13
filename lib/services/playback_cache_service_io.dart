import '../models/song.dart';
import 'playback_cache_plan.dart';

/// YouTube stream URLs are ephemeral and must not be copied into an offline
/// media cache. Keep the cache interface for queue compatibility, but cache
/// metadata/queue snapshots only. User-owned local files remain playable
/// through the normal local-file path.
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

  void dispose() {}
}
