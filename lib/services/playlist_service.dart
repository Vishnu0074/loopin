import '../models/song.dart';
import '../models/playlist.dart';
import 'auth_service.dart';
import 'local_music_store.dart';
import 'stats_service.dart';

/// User library operations are local-first and do not require an API session.
/// Cloud synchronization can be layered on later without blocking local reads.
class PlaylistService {
  final AuthService _api = AuthService();
  final LocalMusicStore _local = LocalMusicStore();

  Future<List<Playlist>> list() => _local.playlists();

  Future<List<Playlist>> publicList() async {
    final cached = (await _local.playlists())
        .where((playlist) => playlist.isPublic)
        .toList();
    try {
      final data = await _api.get('/playlists/');
      final remote = (data['public_playlists'] as List? ?? const [])
          .whereType<Map>()
          .map((row) => Playlist.fromJson(Map<String, dynamic>.from(row)))
          .toList();
      await _local.savePlaylists([...cached, ...remote]);
      return remote;
    } catch (_) {
      return cached;
    }
  }

  Future<Playlist> create(String name, {bool isPublic = false}) =>
      _local.createPlaylist(name, isPublic: isPublic);

  Future<Map<String, dynamic>> detail(int id) async {
    final matches = (await _local.playlists())
        .where((item) => item.id == id)
        .toList();
    if (matches.isEmpty) throw StateError('Playlist not found locally.');
    final playlist = matches.first;
    final songs = await _local.playlistSongs(id);
    return {
      'id': playlist.id,
      'name': playlist.name,
      'song_count': songs.length,
      'image_url': playlist.imageUrl,
      'is_public': playlist.isPublic,
      'can_edit': true,
      'songs': [
        for (var index = 0; index < songs.length; index++)
          {
            'id': index + 1,
            'song_id': songs[index].id,
            'title': songs[index].title,
            'artist': songs[index].artist,
            'album': songs[index].album,
            'image_url': songs[index].imageUrl,
            'position': index,
          },
      ],
    };
  }

  Future<void> setVisibility(int id, {required bool isPublic}) async {
    final matches = (await _local.playlists())
        .where((item) => item.id == id)
        .toList();
    if (matches.isEmpty) return;
    final current = matches.first;
    await _local.upsertPlaylist(Playlist(
      id: current.id,
      name: current.name,
      imageUrl: current.imageUrl,
      owner: current.owner,
      songCount: current.songCount,
      isPublic: isPublic,
    ));
  }

  Future<void> addSong(int id, Song song) async {
    final songs = await _local.playlistSongs(id);
    if (songs.any((item) => item.id == song.id)) return;
    await _local.savePlaylistSongs(id, [...songs, song]);
  }

  Future<void> removeSong(int id, String songId) async {
    final songs = await _local.playlistSongs(id);
    await _local.savePlaylistSongs(
      id,
      songs.where((song) => song.id != songId).toList(),
    );
  }

  Future<void> reorder(int id, List<String> ids) async {
    final songs = await _local.playlistSongs(id);
    final byId = {for (final song in songs) song.id: song};
    final ordered = <Song>[
      for (final songId in ids)
        if (byId.containsKey(songId)) byId.remove(songId)!,
      ...byId.values,
    ];
    await _local.savePlaylistSongs(id, ordered);
  }

  Future<Map<String, dynamic>> sources() async => {
    'sources': const [],
    'offline': true,
  };

  Future<List<Song>> likedSongs() => _local.likedSongs();

  Future<Map<String, dynamic>> historyPage({
    int page = 1,
    int pageSize = 20,
  }) async {
    final all = await _local.listeningHistory();
    final start = ((page - 1) * pageSize).clamp(0, all.length).toInt();
    final end = (start + pageSize).clamp(0, all.length).toInt();
    return {
      'items': all.sublist(start, end).map((row) => {
        'song_id': row['song_id'],
        'title': row['title'],
        'artist': row['artist'],
        'album': row['album'],
        'image_url': row['cover_image'],
        'metadata': {
          'duration_seconds': row['duration_seconds'],
          'language': row['language'],
        },
        'play_count': row['play_count'],
        'last_played_at': row['played_at'],
      }).toList(),
      'has_next': end < all.length,
      'count': all.length,
    };
  }

  Future<bool> toggleLike(Song song) => _local.toggleLike(song);

  Future<Map<String, dynamic>> getOrCreatePool() async {
    final playlists = await _local.playlists();
    final existing = playlists.where(
      (item) => item.name.trim().toLowerCase() == 'loopin pool',
    );
    final playlist = existing.isNotEmpty
        ? existing.first
        : await _local.createPlaylist('Loopin Pool');
    return detail(playlist.id);
  }

  Future<Map<String, dynamic>> poolDetail(int id) => detail(id);

  Future<void> addPoolSong(int id, Song song) => addSong(id, song);

  Future<void> removePoolSong(int id, String songId) => removeSong(id, songId);

  Future<List<Song>> mostReplayed({int limit = 8}) async {
    final data = await stats();
    return (data['top_songs'] as List? ?? const [])
        .whereType<Map>()
        .take(limit)
        .map((row) => Song(
          id: row['song_id']?.toString() ?? '',
          title: row['title']?.toString() ?? 'Unknown Title',
          artist: row['artist']?.toString() ?? 'Unknown Artist',
          imageUrl: row['image_url']?.toString() ?? '',
          mediaUrl: '',
        ))
        .where((song) => song.id.isNotEmpty)
        .toList();
  }

  Future<Map<String, dynamic>> stats() => StatsService().getCombinedStats();
}
