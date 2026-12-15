import 'dart:convert';

import 'song.dart';

class PlaybackQueueSnapshot {
  const PlaybackQueueSnapshot({
    required this.queue,
    required this.pendingCandidates,
    required this.currentIndex,
    required this.position,
    required this.poolMode,
  });

  final List<Song> queue;
  final List<Song> pendingCandidates;
  final int currentIndex;
  final Duration position;
  final bool poolMode;

  String encode() => jsonEncode({
    'version': 1,
    'queue': queue.map(_songToJson).toList(),
    'pending_candidates': pendingCandidates.map(_songToJson).toList(),
    'current_index': currentIndex,
    'position_ms': position.inMilliseconds,
    'pool_mode': poolMode,
  });

  static PlaybackQueueSnapshot? decode(String raw, {String? proxyToken}) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map || decoded['version'] != 1) return null;
      final queue = _songsFromJson(decoded['queue'], proxyToken);
      if (queue.isEmpty) return null;
      final pending = _songsFromJson(
        decoded['pending_candidates'],
        proxyToken,
      );
      final rawIndex = decoded['current_index'];
      final index = rawIndex is num ? rawIndex.toInt() : 0;
      final rawPosition = decoded['position_ms'];
      final positionMs = rawPosition is num ? rawPosition.toInt() : 0;
      return PlaybackQueueSnapshot(
        queue: queue,
        pendingCandidates: pending,
        currentIndex: index.clamp(0, queue.length - 1),
        position: Duration(milliseconds: positionMs < 0 ? 0 : positionMs),
        poolMode: decoded['pool_mode'] == true,
      );
    } catch (_) {
      return null;
    }
  }

  static List<Song> _songsFromJson(Object? value, String? proxyToken) {
    if (value is! List) return const [];
    return value.whereType<Map>().map((item) {
      final data = Map<String, dynamic>.from(item);
      final savedUrl = data['media_url']?.toString() ?? '';
      final song = Song.fromJson(data);
      final uri = Uri.tryParse(savedUrl);
      if (uri == null || !uri.path.contains('/catalog/music/stream/')) {
        return song;
      }
      if (proxyToken == null || proxyToken.isEmpty) return song;
      final query = Map<String, String>.from(uri.queryParameters)
        ..remove('token')
        ..['token'] = proxyToken;
      return _copyWithMediaUrl(song, uri.replace(queryParameters: query).toString());
    }).where((song) => song.id.trim().isNotEmpty).toList(growable: false);
  }

  static Map<String, dynamic> _songToJson(Song song) {
    final data = song.toJson();
    final uri = Uri.tryParse(song.mediaUrl);
    if (uri != null && uri.path.contains('/catalog/music/stream/')) {
      final query = Map<String, String>.from(uri.queryParameters)
        ..remove('token');
      data['media_url'] = uri.replace(queryParameters: query).toString();
    } else if (uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https')) {
      // Provider stream URLs are temporary credentials. Keep provider IDs and
      // metadata in the snapshot, then resolve a fresh URL during restoration.
      data['media_url'] = '';
    }
    return data;
  }

  static Song _copyWithMediaUrl(Song song, String mediaUrl) => Song(
    id: song.id,
    title: song.title,
    artist: song.artist,
    album: song.album,
    imageUrl: song.imageUrl,
    mediaUrl: mediaUrl,
    isrc: song.isrc,
    language: song.language,
    durationSeconds: song.durationSeconds,
    tempo: song.tempo,
    genre: song.genre,
    lyricsId: song.lyricsId,
  );
}