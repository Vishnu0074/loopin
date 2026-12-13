import 'dart:convert';

import '../models/song.dart';

/// How many upcoming tracks to inspect for an existing local audio download.
const int playbackCacheLookahead = 3;

/// Leave the next track on its current source when playback is about to
/// advance, so a cache swap cannot land in the middle of the transition.
const Duration playbackCacheSwapGap = Duration(seconds: 3);

enum PlaybackCacheRun { completed, incomplete, aborted }

/// The next-track look-ahead window. Only already-downloaded, user-owned files
/// can be promoted to local playback; provider streams are not downloaded.
List<Song> upcomingSongsToCache(List<Song> queue, int? currentIndex) {
  if (queue.isEmpty || currentIndex == null) return const [];
  if (currentIndex < 0 || currentIndex >= queue.length) return const [];
  return queue
      .skip(currentIndex + 1)
      .where((song) => song.id.trim().isNotEmpty)
      .take(playbackCacheLookahead)
      .toList(growable: false);
}

/// A cached file can replace a queued network source only while that track
/// is still ahead of the playhead and the player is not about to cross into it.
bool shouldPromoteCachedTrack({
  required int trackIndex,
  required int currentIndex,
  Duration? duration,
  Duration position = Duration.zero,
}) {
  if (trackIndex <= currentIndex) return false;
  if (trackIndex == currentIndex + 1 &&
      duration != null &&
      duration > Duration.zero &&
      duration - position <= playbackCacheSwapGap) {
    return false;
  }
  return true;
}

/// Stable, filesystem-safe name for one song's cached audio.
String cacheFileNameFor(String songId) {
  var hash = 0x811c9dc5;
  for (final unit in utf8.encode(songId)) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  final safe = songId.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  final prefix = safe.length <= 48 ? safe : safe.substring(0, 48);
  return '${prefix}_${hash.toRadixString(16)}.audio';
}
