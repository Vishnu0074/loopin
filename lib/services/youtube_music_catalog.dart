import '../models/song.dart';
import 'youtube_music_service.dart';

/// Normalized catalogue facade used by Loopin screens and playback services.
///
/// YouTube Music IDs are stored as `ytm:<videoId>`. A YouTube video ID is
/// never treated as a playable URL; playback resolves a fresh stream on demand.
class YouTubeMusicCatalog {
  YouTubeMusicCatalog({YouTubeMusicService? service})
      : _service = service ?? YouTubeMusicService();

  final YouTubeMusicService _service;
  final Map<String, String?> _continuations = {};
  static final Map<String, String> _canonicalIds = {};

  static String canonicalIdFor(Song song) =>
      _canonicalIds[song.id] ?? song.id;

  bool get isStreamProviderCoolingDown => _service.isStreamProviderCoolingDown;

  /// Whether another continuation page is available for [query].
  bool hasMoreSearchResults(String query) {
    final token = _continuations[query.trim()];
    return token != null && token.isNotEmpty;
  }

  Future<List<Song>> searchPage(
    String query, {
    int page = 1,
    int limit = 20,
  }) async {
    final clean = query.trim();
    if (clean.isEmpty) return const [];
    final token = page <= 1 ? null : _continuations[clean];
    if (page > 1 && (token == null || token.isEmpty)) return const [];

    final result = await _service.search(
      clean,
      continuationToken: token,
    );
    _continuations[clean] = result.continuationToken;
    return result.tracks.take(limit).toList(growable: false);
  }

  Future<List<Song>> search(
    String query, {
    int pages = 1,
    int limit = 20,
  }) async {
    final clean = query.trim();
    if (clean.isEmpty) return const [];
    final songs = <Song>[];
    final seen = <String>{};
    String? continuation;
    for (var page = 0; page < pages && songs.length < limit; page++) {
      final result = await _service.search(
        clean,
        continuationToken: continuation,
      );
      continuation = result.continuationToken;
      for (final song in result.tracks) {
        if (seen.add(song.id)) songs.add(song);
        if (songs.length >= limit) break;
      }
      if (continuation == null || continuation.isEmpty) break;
    }
    return songs;
  }

  Future<String?> resolveStream(
    Song song, {
    String quality = 'auto',
  }) async {
    var videoId = _videoId(song.id);
    if (videoId == null) {
      final candidates = await search(
        '${song.title} ${song.artist}'.trim(),
        pages: 1,
        limit: 8,
      );
      final match = _bestMatch(song, candidates);
      if (match == null) return null;
      videoId = _videoId(match.id);
      if (videoId != null) _canonicalIds[song.id] = match.id;
    }
    if (videoId == null) return null;
    _canonicalIds.putIfAbsent(song.id, () => 'ytm:$videoId');
    // The resolver selects the highest bitrate currently exposed by YouTube.
    // A user quality preference cannot force a format YouTube does not offer.
    return _service.resolveStream(videoId);
  }

  Future<List<String>> suggestions(String query) =>
      _service.searchSuggestions(query);

  Future<List<Song>> recommendationsFor(Song seed, {int limit = 50}) =>
      _service.recommendationsFor(seed, limit: limit);

  String? _videoId(String id) {
    final value = id.trim();
    if (value.startsWith('ytm:')) {
      final videoId = value.substring(4).trim();
      return videoId.isEmpty ? null : videoId;
    }
    // All Loopin YouTube IDs must be explicitly namespaced. Unprefixed IDs
    // may belong to the retired catalogue and must be resolved by metadata.
    return null;
  }

  Song? _bestMatch(Song target, List<Song> candidates) {
    if (candidates.isEmpty) return null;
    final title = _normalize(target.title);
    final artist = _normalize(target.artist);
    Song? best;
    var bestScore = 0;
    for (final candidate in candidates) {
      final candidateTitle = _normalize(candidate.title);
      final candidateArtist = _normalize(candidate.artist);
      var score = 0;
      if (title.isNotEmpty && candidateTitle == title) {
        score += 5;
      } else if (title.isNotEmpty &&
          (candidateTitle.contains(title) || title.contains(candidateTitle))) {
        score += 2;
      }
      if (artist.isNotEmpty &&
          (candidateArtist == artist ||
              candidateArtist.contains(artist) ||
              artist.contains(candidateArtist))) {
        score += 4;
      }
      if (score > bestScore) {
        best = candidate;
        bestScore = score;
      }
    }
    return bestScore >= 5 ? best : null;
  }

  String _normalize(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}
