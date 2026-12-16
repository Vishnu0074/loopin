import '../models/playlist.dart';
import '../models/song.dart';
import 'auth_service.dart';
import 'local_data_service.dart';
import 'realtime_player_service.dart';
import 'stats_service.dart';

class PlaylistService {
  final AuthService _api = AuthService();
  final LocalDataService _local = LocalDataService();

  Future<bool> _isStandalone() async {
    await RealtimePlayerService().initializeMode();
    return RealtimePlayerService().standaloneMode;
  }

  Future<List<Playlist>> list() async {
    if (await _isStandalone()) {
      final own = await _local.loadPlaylists();
      final pub = await _local.loadPublicPlaylists();
      return [...own, ...pub];
    }
    try {
      final d = await _api.get('/playlists/');
      final own = (d['playlists'] as List? ?? const [])
          .whereType<Map>()
          .map((x) => Playlist.fromJson(Map<String, dynamic>.from(x)))
          .toList();
      final pub = (d['public_playlists'] as List? ?? const [])
          .whereType<Map>()
          .map((x) => Playlist.fromJson(Map<String, dynamic>.from(x)))
          .toList();
      await _local.cacheRemotePlaylists(own, pub);
      return [...own, ...pub];
    } catch (_) {
      final own = await _local.loadPlaylists();
      final pub = await _local.loadPublicPlaylists();
      return [...own, ...pub];
    }
  }

  Future<List<Playlist>> publicList() async {
    if (await _isStandalone()) {
      return _local.loadPublicPlaylists();
    }
    try {
      final d = await _api.get('/playlists/');
      final pub = (d['public_playlists'] as List? ?? const [])
          .whereType<Map>()
          .map((x) => Playlist.fromJson(Map<String, dynamic>.from(x)))
          .toList();
      await _local.savePublicPlaylists(pub);
      return pub;
    } catch (_) {
      return _local.loadPublicPlaylists();
    }
  }

  Future<Playlist> create(String name, {bool isPublic = false}) async {
    if (await _isStandalone()) {
      return _local.createPlaylist(name, isPublic: isPublic);
    }
    final d = await _api.post('/playlists/', {
      'name': name,
      'is_public': isPublic,
    });
    final playlist = Playlist.fromJson(d);
    await _local.cachePlaylistDetail({
      'id': playlist.id,
      'name': playlist.name,
      'is_public': playlist.isPublic,
      'image_url': playlist.imageUrl,
      'owner': playlist.owner,
      'songs': const [],
    });
    return playlist;
  }

  Future<Map<String, dynamic>> detail(int id) async {
    if (await _isStandalone() || id < 0) {
      return _local.playlistDetail(id);
    }
    try {
      final data = await _api.get('/playlists/$id/');
      await _local.cachePlaylistDetail(data);
      return data;
    } catch (_) {
      return _local.playlistDetail(id);
    }
  }

  Future<void> setVisibility(int id, {required bool isPublic}) async {
    await _local.setPlaylistVisibility(id, isPublic);
    if (await _isStandalone() || id < 0) return;
    await _api.patch('/playlists/$id/', {'is_public': isPublic});
  }

  Future<void> addSong(int id, Song s) async {
    await _local.addSongToPlaylist(id, s);
    if (await _isStandalone() || id < 0) return;
    await _api.post('/playlists/$id/songs/', {
      'song_id': s.id,
      'title': s.title,
      'artist': s.artist,
      'album': s.album ?? '',
      'image_url': s.imageUrl,
    });
  }

  Future<void> removeSong(int id, String songId) async {
    await _local.removeSongFromPlaylist(id, songId);
    if (await _isStandalone() || id < 0) return;
    await _api.delete(
      '/playlists/$id/songs/?song_id=${Uri.encodeComponent(songId)}',
    );
  }

  Future<void> reorder(int id, List<String> ids) async {
    await _local.reorderPlaylist(id, ids);
    if (await _isStandalone() || id < 0) return;
    await _api.patch('/playlists/$id/reorder/', {'song_ids': ids});
  }

  Future<Map<String, dynamic>> sources() async {
    if (await _isStandalone()) return const {};
    return _api.get('/playlists/sources/');
  }

  Future<List<Song>> likedSongs() async {
    if (await _isStandalone()) {
      return _local.loadLikedSongs();
    }
    try {
      final data = await _api.get('/listening/likes/');
      final songs = (data['likes'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (row) => Song(
              id: row['song_id']?.toString() ?? '',
              title: row['title']?.toString() ?? '',
              artist: row['artist']?.toString() ?? 'Unknown Artist',
              album: row['album']?.toString(),
              imageUrl: row['image_url']?.toString() ?? '',
              mediaUrl: '',
            ),
          )
          .where((song) => song.id.isNotEmpty)
          .toList();
      await _local.saveLikedSongs(songs);
      return songs;
    } catch (_) {
      return _local.loadLikedSongs();
    }
  }

  Future<Map<String, dynamic>> historyPage({
    int page = 1,
    int pageSize = 20,
  }) async {
    if (await _isStandalone()) {
      return _local.historyPage(page: page, pageSize: pageSize);
    }
    try {
      final data = await _api.get(
        '/listening/history/?page=$page&page_size=$pageSize',
      );
      if (page == 1) {
        final rows = (data['items'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        await _local.cacheListeningHistory(rows);
      }
      return data;
    } catch (_) {
      return _local.historyPage(page: page, pageSize: pageSize);
    }
  }

  Future<bool> toggleLike(Song song) async {
    if (await _isStandalone()) {
      return _local.toggleLike(song);
    }
    final result = await _api.post('/listening/likes/', {
      'song_id': song.id,
      'title': song.title,
      'artist': song.artist,
      'album': song.album ?? '',
      'image_url': song.imageUrl,
    });
    final liked = result['liked'] == true;
    final current = await _local.loadLikedSongs();
    final updated = liked
        ? [song, ...current.where((s) => s.id != song.id)]
        : current.where((s) => s.id != song.id).toList();
    await _local.saveLikedSongs(updated);
    return liked;
  }

  Future<Map<String, dynamic>> getOrCreatePool() async {
    if (await _isStandalone()) {
      return _local.getOrCreatePool();
    }
    try {
      final data = await _api.get('/playlists/');
      final playlists = (data['playlists'] as List? ?? const [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row));
      final existing = playlists.where(
        (row) =>
            row['name']?.toString().trim().toLowerCase() == 'loopin pool',
      );
      if (existing.isNotEmpty) {
        return detail((existing.first['id'] as num).toInt());
      }
      final created = await _api.post('/playlists/', {
        'name': 'Loopin Pool',
        'is_public': false,
      });
      final id = (created['id'] as num).toInt();
      return detail(id);
    } catch (_) {
      return _local.getOrCreatePool();
    }
  }

  Future<Map<String, dynamic>> poolDetail(int id) => detail(id);

  Future<void> addPoolSong(int id, Song song) => addSong(id, song);

  Future<void> removePoolSong(int id, String songId) => removeSong(id, songId);

  Future<List<Song>> mostReplayed({int limit = 8}) async {
    Map<String, dynamic> data;
    if (await _isStandalone()) {
      data = await StatsService().getCombinedStats();
    } else {
      try {
        data = await _api.get('/listening/stats/');
      } catch (_) {
        data = await StatsService().getCombinedStats();
      }
    }
    final rows = (data['top_songs'] as List? ?? const [])
        .whereType<Map>()
        .take(limit);
    return rows
        .map(
          (row) => Song(
            id: row['song_id']?.toString() ?? '',
            title: row['title']?.toString() ?? 'Unknown Title',
            artist: row['artist']?.toString() ?? 'Unknown Artist',
            imageUrl: row['image_url']?.toString() ?? '',
            mediaUrl: '',
          ),
        )
        .where((song) => song.id.isNotEmpty)
        .toList();
  }

  Future<Map<String, dynamic>> stats() => StatsService().getCombinedStats();
}
