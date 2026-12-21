import 'dart:convert';

import '../models/playlist.dart';
import '../models/song.dart';
import 'app_storage.dart';
import 'playback_cache_service.dart';

class StorageUsageSummary {
  final int audioCacheBytes;
  final int downloadedSongsBytes;
  final int downloadedSongsCount;
  final int libraryBytes;
  final int historyBytes;
  final int historyCount;
  final int likedCount;
  final int playlistCount;
  final int homeAndStatsBytes;

  const StorageUsageSummary({
    required this.audioCacheBytes,
    required this.downloadedSongsBytes,
    required this.downloadedSongsCount,
    required this.libraryBytes,
    required this.historyBytes,
    required this.historyCount,
    required this.likedCount,
    required this.playlistCount,
    required this.homeAndStatsBytes,
  });

  int get totalBytes =>
      audioCacheBytes +
      downloadedSongsBytes +
      libraryBytes +
      historyBytes +
      homeAndStatsBytes;
}

/// Manages local persistence for liked songs, playlists, 30-song listening
/// history, homepage cache, and storage usage/clearing.
class LocalDataService {
  LocalDataService._();
  static final LocalDataService _instance = LocalDataService._();
  factory LocalDataService() => _instance;

  static const int maxHistoryItems = 30;
  static const String likedSongsKey = 'loopin_local_liked_songs_v1';
  static const String playlistsKey = 'loopin_local_playlists_v1';
  static const String publicPlaylistsKey = 'loopin_local_public_playlists_v1';
  static const String listeningHistoryKey = 'loopin_local_listening_history_v1';
  static const int maxRecommendationHistoryItems = 200;
  static const String recommendationHistoryKey =
      'loopin_local_recommendation_history_v1';
  static const String downloadedSongsKey = 'loopin_downloaded_songs_v1';

  // Existing cache keys used by Home, RecentListeningSection, and StatsService.
  static const String homeRecentHistoryKey = 'home_recent_history_v1';
  static const String homeStatsCacheKey = 'home_cached_stats_v1';
  static const String homePreferencesCacheKey = 'home_cached_preferences_v1';
  static const String homeSearchHistoryKey = 'home_search_history';
  static const String cachedListeningStatsKey = 'loopin_cached_listening_stats';
  static const String localListeningTrackingKey =
      'loopin_local_listening_tracking';

  final AppStorage _storage = AppStorage();
  final PlaybackCacheService _playbackCache = PlaybackCacheService();

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  // ---------------------------------------------------------------------------
  // Liked Songs
  // ---------------------------------------------------------------------------

  Map<String, dynamic> _minimalSongJson(Song song) => {
    'id': song.id,
    'title': song.title,
    'artist': song.artist,
    if (song.album != null && song.album!.isNotEmpty) 'album': song.album,
    'image_url': song.imageUrl,
  };

  Song _songFromJson(Map<String, dynamic> map) => Song(
    id: (map['id'] ?? map['song_id'])?.toString() ?? '',
    title: map['title']?.toString() ?? 'Unknown Title',
    artist: map['artist']?.toString() ?? 'Unknown Artist',
    album: map['album']?.toString(),
    imageUrl: map['image_url']?.toString() ?? '',
    mediaUrl: '',
  );

  Future<List<Song>> loadLikedSongs() async {
    try {
      final raw = await _storage.read(key: likedSongsKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((item) => _songFromJson(Map<String, dynamic>.from(item)))
          .where((song) => song.id.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<Set<String>> loadLikedIds() async {
    final songs = await loadLikedSongs();
    return songs.map((s) => s.id).toSet();
  }

  Future<void> saveLikedSongs(List<Song> songs) async {
    final seen = <String>{};
    final payload = <Map<String, dynamic>>[];
    for (final song in songs) {
      if (song.id.isEmpty || !seen.add(song.id)) continue;
      payload.add(_minimalSongJson(song));
    }
    await _storage.write(key: likedSongsKey, value: jsonEncode(payload));
  }

  Future<bool> toggleLike(Song song) async {
    final current = await loadLikedSongs();
    final wasLiked = current.any((item) => item.id == song.id);
    final updated = wasLiked
        ? current.where((item) => item.id != song.id).toList()
        : [song, ...current];
    await saveLikedSongs(updated);
    return !wasLiked;
  }

  // ---------------------------------------------------------------------------
  // Playlists & Public Playlists
  // ---------------------------------------------------------------------------

  Future<List<Map<String, dynamic>>> _readRawPlaylists() async {
    try {
      final raw = await _storage.read(key: playlistsKey);
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _writeRawPlaylists(List<Map<String, dynamic>> items) async {
    await _storage.write(key: playlistsKey, value: jsonEncode(items));
  }

  Playlist _playlistFromRaw(Map<String, dynamic> row) {
    final songs = (row['songs'] as List? ?? const []);
    final firstImage = songs.whereType<Map>().isNotEmpty
        ? songs.whereType<Map>().first['image_url']?.toString()
        : null;
    return Playlist(
      id: int.tryParse(row['id']?.toString() ?? '') ?? 0,
      name: row['name']?.toString() ?? 'Playlist',
      imageUrl: row['image_url']?.toString() ?? firstImage,
      owner: row['owner']?.toString(),
      songCount: songs.isNotEmpty
          ? songs.length
          : (int.tryParse(row['song_count']?.toString() ?? '') ?? 0),
      isPublic: row['is_public'] == true,
    );
  }

  Future<List<Playlist>> loadPlaylists() async {
    final raw = await _readRawPlaylists();
    return raw.map(_playlistFromRaw).toList();
  }

  Future<List<Playlist>> loadPublicPlaylists() async {
    try {
      final raw = await _storage.read(key: publicPlaylistsKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((e) => _playlistFromRaw(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> savePublicPlaylists(List<Playlist> playlists) async {
    final payload = playlists
        .map(
          (p) => {
            'id': p.id,
            'name': p.name,
            'image_url': p.imageUrl,
            'owner': p.owner,
            'song_count': p.songCount,
            'is_public': p.isPublic,
          },
        )
        .toList();
    await _storage.write(key: publicPlaylistsKey, value: jsonEncode(payload));
  }

  Future<void> cacheRemotePlaylists(
    List<Playlist> own,
    List<Playlist> pub,
  ) async {
    final existing = await _readRawPlaylists();
    final existingById = {
      for (final row in existing)
        int.tryParse(row['id']?.toString() ?? '') ?? 0: row,
    };
    final merged = <Map<String, dynamic>>[];
    for (final p in own) {
      final prev = existingById[p.id];
      merged.add({
        'id': p.id,
        'name': p.name,
        'image_url': p.imageUrl,
        'owner': p.owner,
        'song_count': p.songCount,
        'is_public': p.isPublic,
        'songs': prev?['songs'] ?? const [],
      });
    }
    // Preserve any locally created playlists (negative IDs) not yet synced.
    for (final row in existing) {
      final id = int.tryParse(row['id']?.toString() ?? '') ?? 0;
      if (id < 0 && !own.any((p) => p.id == id)) {
        merged.add(row);
      }
    }
    await _writeRawPlaylists(merged);
    await savePublicPlaylists(pub);
  }

  Future<void> cachePlaylistDetail(Map<String, dynamic> detail) async {
    final id = int.tryParse(detail['id']?.toString() ?? '') ?? 0;
    if (id == 0) return;
    final existing = await _readRawPlaylists();
    final rawSongs = (detail['songs'] as List? ?? const [])
        .whereType<Map>()
        .map((s) => Map<String, dynamic>.from(s))
        .toList();
    final normalized = {
      'id': id,
      'name': detail['name']?.toString() ?? 'Playlist',
      'image_url': detail['image_url']?.toString(),
      'owner': detail['owner']?.toString(),
      'song_count': rawSongs.length,
      'is_public': detail['is_public'] == true,
      'songs': rawSongs,
    };
    final idx = existing.indexWhere(
      (r) => (int.tryParse(r['id']?.toString() ?? '') ?? 0) == id,
    );
    if (idx >= 0) {
      existing[idx] = normalized;
    } else {
      existing.insert(0, normalized);
    }
    await _writeRawPlaylists(existing);
  }

  Future<Playlist> createPlaylist(String name, {bool isPublic = false}) async {
    final existing = await _readRawPlaylists();
    var nextId = -1;
    for (final row in existing) {
      final id = int.tryParse(row['id']?.toString() ?? '') ?? 0;
      if (id <= nextId) nextId = id - 1;
    }
    final row = <String, dynamic>{
      'id': nextId,
      'name': name,
      'is_public': isPublic,
      'song_count': 0,
      'songs': <Map<String, dynamic>>[],
    };
    existing.insert(0, row);
    await _writeRawPlaylists(existing);
    return _playlistFromRaw(row);
  }

  Future<Map<String, dynamic>> playlistDetail(int id) async {
    final existing = await _readRawPlaylists();
    final match = existing.cast<Map<String, dynamic>?>().firstWhere(
      (r) => (int.tryParse(r?['id']?.toString() ?? '') ?? 0) == id,
      orElse: () => null,
    );
    if (match != null) {
      final songs = (match['songs'] as List? ?? const [])
          .whereType<Map>()
          .map((s) => Map<String, dynamic>.from(s))
          .toList();
      return {
        'id': id,
        'name': match['name'] ?? 'Playlist',
        'is_public': match['is_public'] == true,
        'image_url': match['image_url'],
        'owner': match['owner'],
        'song_count': songs.length,
        'songs': songs,
      };
    }
    final pub = await loadPublicPlaylists();
    final pubMatch = pub.cast<Playlist?>().firstWhere(
      (p) => p?.id == id,
      orElse: () => null,
    );
    if (pubMatch != null) {
      return {
        'id': pubMatch.id,
        'name': pubMatch.name,
        'is_public': pubMatch.isPublic,
        'image_url': pubMatch.imageUrl,
        'owner': pubMatch.owner,
        'song_count': pubMatch.songCount,
        'songs': const <Map<String, dynamic>>[],
      };
    }
    return {
      'id': id,
      'name': 'Playlist',
      'is_public': false,
      'song_count': 0,
      'songs': const <Map<String, dynamic>>[],
    };
  }

  Future<void> setPlaylistVisibility(int id, bool isPublic) async {
    final existing = await _readRawPlaylists();
    final idx = existing.indexWhere(
      (r) => (int.tryParse(r['id']?.toString() ?? '') ?? 0) == id,
    );
    if (idx < 0) return;
    existing[idx]['is_public'] = isPublic;
    await _writeRawPlaylists(existing);
  }

  Future<void> addSongToPlaylist(int id, Song song) async {
    final existing = await _readRawPlaylists();
    final idx = existing.indexWhere(
      (r) => (int.tryParse(r['id']?.toString() ?? '') ?? 0) == id,
    );
    if (idx < 0) return;
    final songs = (existing[idx]['songs'] as List? ?? const [])
        .whereType<Map>()
        .map((s) => Map<String, dynamic>.from(s))
        .toList();
    if (songs.any((s) => s['song_id']?.toString() == song.id)) return;
    songs.add({
      'id': DateTime.now().microsecondsSinceEpoch,
      'song_id': song.id,
      'title': song.title,
      'artist': song.artist,
      if (song.album != null && song.album!.isNotEmpty) 'album': song.album,
      'image_url': song.imageUrl,
      'position': songs.length,
    });
    existing[idx]['songs'] = songs;
    existing[idx]['song_count'] = songs.length;
    if ((existing[idx]['image_url']?.toString().isEmpty ?? true) &&
        song.imageUrl.isNotEmpty) {
      existing[idx]['image_url'] = song.imageUrl;
    }
    await _writeRawPlaylists(existing);
  }

  Future<void> removeSongFromPlaylist(int id, String songId) async {
    final existing = await _readRawPlaylists();
    final idx = existing.indexWhere(
      (r) => (int.tryParse(r['id']?.toString() ?? '') ?? 0) == id,
    );
    if (idx < 0) return;
    final songs = (existing[idx]['songs'] as List? ?? const [])
        .whereType<Map>()
        .map((s) => Map<String, dynamic>.from(s))
        .where((s) => s['song_id']?.toString() != songId)
        .toList();
    for (var i = 0; i < songs.length; i++) {
      songs[i]['position'] = i;
    }
    existing[idx]['songs'] = songs;
    existing[idx]['song_count'] = songs.length;
    await _writeRawPlaylists(existing);
  }

  Future<void> reorderPlaylist(int id, List<String> songIds) async {
    final existing = await _readRawPlaylists();
    final idx = existing.indexWhere(
      (r) => (int.tryParse(r['id']?.toString() ?? '') ?? 0) == id,
    );
    if (idx < 0) return;
    final songs = (existing[idx]['songs'] as List? ?? const [])
        .whereType<Map>()
        .map((s) => Map<String, dynamic>.from(s))
        .toList();
    final byId = {for (final s in songs) s['song_id']?.toString() ?? '': s};
    final reordered = <Map<String, dynamic>>[];
    for (final songId in songIds) {
      final item = byId.remove(songId);
      if (item != null) reordered.add(item);
    }
    reordered.addAll(byId.values);
    for (var i = 0; i < reordered.length; i++) {
      reordered[i]['position'] = i;
    }
    existing[idx]['songs'] = reordered;
    await _writeRawPlaylists(existing);
  }

  Future<Map<String, dynamic>> getOrCreatePool() async {
    final existing = await _readRawPlaylists();
    for (final row in existing) {
      if (row['name']?.toString().trim().toLowerCase() == 'loopin pool') {
        final id = int.tryParse(row['id']?.toString() ?? '') ?? 0;
        return playlistDetail(id);
      }
    }
    final created = await createPlaylist('Loopin Pool', isPublic: false);
    return playlistDetail(created.id);
  }

  // ---------------------------------------------------------------------------
  // Listening History (capped at 30 songs, only required fields)
  // ---------------------------------------------------------------------------

  Map<String, dynamic> _minimalHistoryEntry(Song song, {String? playedAt}) => {
    'song_id': song.id,
    'title': song.title,
    'artist': song.artist,
    if (song.album != null && song.album!.isNotEmpty) 'album': song.album,
    'image_url': song.imageUrl,
    'played_at': playedAt ?? DateTime.now().toIso8601String(),
  };

  Future<List<Map<String, dynamic>>> loadListeningHistory() async {
    try {
      final raw = await _storage.read(key: listeningHistoryKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .take(maxHistoryItems)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> recordListeningHistory(Song song) async {
    if (song.id.isEmpty) return;
    final current = await loadListeningHistory();
    final updated = <Map<String, dynamic>>[
      _minimalHistoryEntry(song),
      ...current.where((item) => item['song_id']?.toString() != song.id),
    ];
    if (updated.length > maxHistoryItems) {
      updated.removeRange(maxHistoryItems, updated.length);
    }
    await _storage.write(
      key: listeningHistoryKey,
      value: jsonEncode(updated),
    );
  }

  /// Recommendation exposure is tracked separately from the visible 30-song
  /// listening history so a newly generated radio queue does not repeat across
  /// app launches. Entries contain metadata only; stream URLs are never stored.
  Future<List<Map<String, dynamic>>> loadRecommendationHistory() async {
    try {
      final raw = await _storage.read(key: recommendationHistoryKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((entry) => Map<String, dynamic>.from(entry))
          .take(maxRecommendationHistoryItems)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> recordRecommendationExposure(Iterable<Song> songs) async {
    final additions = songs
        .where((song) => song.id.trim().isNotEmpty)
        .toList();
    if (additions.isEmpty) return;

    final current = await loadRecommendationHistory();
    final addedIds = additions.map((song) => song.id).toSet();
    final now = DateTime.now().toIso8601String();
    final updated = <Map<String, dynamic>>[
      for (final song in additions)
        {
          'song_id': song.id,
          'title': song.title,
          'artist': song.artist,
          if (song.album != null && song.album!.isNotEmpty)
            'album': song.album,
          'recommended_at': now,
        },
      ...current.where(
        (entry) => !addedIds.contains(entry['song_id']?.toString()),
      ),
    ];
    await _storage.write(
      key: recommendationHistoryKey,
      value: jsonEncode(updated.take(maxRecommendationHistoryItems).toList()),
    );
  }

  Future<void> cacheListeningHistory(List<Map<String, dynamic>> rows) async {
    final seen = <String>{};
    final compact = <Map<String, dynamic>>[];
    for (final row in rows) {
      final songId = row['song_id']?.toString() ?? '';
      if (songId.isEmpty || !seen.add(songId)) continue;
      final album = row['album']?.toString().trim() ?? '';
      final metadata = row['metadata'] is Map ? row['metadata'] as Map : null;
      final imageUrl =
          row['image_url']?.toString() ??
          metadata?['image_url']?.toString() ??
          '';
      compact.add({
        'song_id': songId,
        'title': row['title']?.toString() ?? 'Unknown track',
        'artist': row['artist']?.toString() ?? 'Unknown artist',
        if (album.isNotEmpty) 'album': album,
        'image_url': imageUrl,
        if (row['played_at'] != null)
          'played_at': row['played_at'].toString(),
      });
      if (compact.length >= maxHistoryItems) break;
    }
    await _storage.write(
      key: listeningHistoryKey,
      value: jsonEncode(compact),
    );
  }

  Future<Map<String, dynamic>> historyPage({
    int page = 1,
    int pageSize = 20,
  }) async {
    final all = await loadListeningHistory();
    final safePage = page < 1 ? 1 : page;
    final start = (safePage - 1) * pageSize;
    if (start >= all.length) {
      return {'items': const <Map<String, dynamic>>[], 'has_next': false};
    }
    final end = (start + pageSize).clamp(0, all.length);
    return {
      'items': all.sublist(start, end),
      'has_next': end < all.length,
    };
  }

  // ---------------------------------------------------------------------------
  // Storage Usage & Clearing
  // ---------------------------------------------------------------------------

  Future<int> _keyBytes(String key) async {
    try {
      final value = await _storage.read(key: key);
      if (value == null || value.isEmpty) return 0;
      return utf8.encode(value).length;
    } catch (_) {
      return 0;
    }
  }

  Future<int> _sumKeyBytes(List<String> keys) async {
    final sizes = await Future.wait(keys.map(_keyBytes));
    var total = 0;
    for (final s in sizes) {
      total += s;
    }
    return total;
  }

  Future<(int, int)> _downloadedSongsStats() async {
    try {
      final raw = await _storage.read(key: downloadedSongsKey);
      if (raw == null || raw.isEmpty) return (0, 0);
      final decoded = jsonDecode(raw);
      if (decoded is! List) return (0, 0);
      var bytes = utf8.encode(raw).length;
      var count = 0;
      for (final row in decoded.whereType<Map>()) {
        count++;
        final b = row['bytes'];
        if (b is num) bytes += b.toInt();
      }
      return (bytes, count);
    } catch (_) {
      return (0, 0);
    }
  }

  Future<StorageUsageSummary> getStorageUsage() async {
    final results = await Future.wait([
      _playbackCache.cachedBytes(),
      _downloadedSongsStats(),
      _sumKeyBytes([likedSongsKey, playlistsKey, publicPlaylistsKey]),
      _sumKeyBytes([
        listeningHistoryKey,
        homeRecentHistoryKey,
        recommendationHistoryKey,
      ]),
      _sumKeyBytes([
        homeStatsCacheKey,
        homePreferencesCacheKey,
        homeSearchHistoryKey,
        cachedListeningStatsKey,
        localListeningTrackingKey,
      ]),
      loadListeningHistory(),
      loadLikedSongs(),
      loadPlaylists(),
    ]);

    final downloadStats = results[1] as (int, int);

    return StorageUsageSummary(
      audioCacheBytes: results[0] as int,
      downloadedSongsBytes: downloadStats.$1,
      downloadedSongsCount: downloadStats.$2,
      libraryBytes: results[2] as int,
      historyBytes: results[3] as int,
      homeAndStatsBytes: results[4] as int,
      historyCount: (results[5] as List).length,
      likedCount: (results[6] as List).length,
      playlistCount: (results[7] as List).length,
    );
  }

  Future<void> clearAudioCache() => _playbackCache.clearAll();

  Future<void> clearDownloadedSongsData() =>
      _storage.delete(key: downloadedSongsKey);

  Future<void> clearLibraryData() async {
    await Future.wait([
      _storage.delete(key: likedSongsKey),
      _storage.delete(key: playlistsKey),
      _storage.delete(key: publicPlaylistsKey),
    ]);
  }

  Future<void> clearHistoryData() async {
    await Future.wait([
      _storage.delete(key: listeningHistoryKey),
      _storage.delete(key: homeRecentHistoryKey),
      _storage.delete(key: recommendationHistoryKey),
    ]);
  }

  Future<void> clearHomeAndStatsData() async {
    await Future.wait([
      _storage.delete(key: homeStatsCacheKey),
      _storage.delete(key: homePreferencesCacheKey),
      _storage.delete(key: homeSearchHistoryKey),
      _storage.delete(key: cachedListeningStatsKey),
      _storage.delete(key: localListeningTrackingKey),
    ]);
  }

  Future<void> clearAllData() async {
    await Future.wait([
      clearAudioCache(),
      clearDownloadedSongsData(),
      clearLibraryData(),
      clearHistoryData(),
      clearHomeAndStatsData(),
    ]);
  }
}
