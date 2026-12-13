import 'dart:convert';

import '../models/playlist.dart';
import '../models/song.dart';
import 'local_music_database.dart';

class LocalLibrarySnapshot {
  final List<Song> likedSongs;
  final List<Playlist> playlists;

  const LocalLibrarySnapshot({
    this.likedSongs = const [],
    this.playlists = const [],
  });
}

/// Local-first source of truth for lightweight music metadata.
///
/// Stored fields are deliberately compact: provider ID, title, subtitle/album,
/// artist, artwork URL, duration and playlist metadata. Never persist media
/// stream URLs, signed CDN URLs or downloaded YouTube audiovisual content.
class LocalMusicStore {
  static final LocalMusicStore _instance = LocalMusicStore._();
  factory LocalMusicStore() => _instance;
  LocalMusicStore._();

  final LocalMusicDatabase _database = LocalMusicDatabase();

  static const _likedKey = 'liked_songs_v1';
  static const _playlistsKey = 'playlists_v1';
  static const _homeSectionsKey = 'homepage_sections_v1';
  static const _historyKey = 'listening_history_v1';
  static const int historyLimit = 40;

  Map<String, dynamic> _songToLocalJson(Song song) => {
    'id': song.id,
    'title': song.title,
    'subtitle': song.album ?? song.artist,
    'artist': song.artist,
    'album': song.album,
    'cover_image': song.imageUrl,
    'duration_seconds': song.durationSeconds,
    'language': song.language,
    'genre': song.genre,
  };

  Song _songFromLocalJson(Map row) => Song(
    id: row['id']?.toString() ?? '',
    title: row['title']?.toString() ?? 'Unknown Title',
    artist: row['artist']?.toString() ?? 'Unknown Artist',
    album: row['album']?.toString() ?? row['subtitle']?.toString(),
    imageUrl: row['cover_image']?.toString() ?? '',
    mediaUrl: '',
    durationSeconds: (row['duration_seconds'] as num?)?.toInt(),
    language: row['language']?.toString(),
    genre: row['genre']?.toString(),
  );

  List<Song> _decodeSongs(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map>()
        .map(_songFromLocalJson)
        .where((song) => song.id.isNotEmpty)
        .toList(growable: false);
  }

  Future<List<Song>> likedSongs() async =>
      _decodeSongs(await _database.read(_likedKey));

  Future<void> saveLikedSongs(List<Song> songs) async {
    final unique = <String, Song>{};
    for (final song in songs) {
      if (song.id.isNotEmpty) unique.putIfAbsent(song.id, () => song);
    }
    await _database.write(
      _likedKey,
      jsonEncode(unique.values.map(_songToLocalJson).toList()),
    );
  }

  Future<bool> toggleLike(Song song) async {
    final current = await likedSongs();
    final liked = current.any((item) => item.id == song.id);
    final next = liked
        ? current.where((item) => item.id != song.id).toList()
        : [song, ...current];
    await saveLikedSongs(next);
    return !liked;
  }

  Future<void> setLiked(Song song, bool liked) async {
    final current = await likedSongs();
    final next = current.where((item) => item.id != song.id).toList();
    if (liked) next.insert(0, song);
    await saveLikedSongs(next);
  }

  Future<List<Playlist>> playlists() async {
    final raw = await _database.read(_playlistsKey);
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return decoded.whereType<Map>().map((row) => Playlist(
      id: (row['id'] as num?)?.toInt() ?? 0,
      name: row['name']?.toString() ?? 'Playlist',
      imageUrl: row['image_url']?.toString(),
      owner: row['owner']?.toString(),
      songCount: (row['song_count'] as num?)?.toInt() ?? 0,
      isPublic: row['is_public'] == true,
    )).toList(growable: false);
  }

  Future<void> savePlaylists(List<Playlist> playlists) async {
    final unique = <int, Playlist>{};
    for (final playlist in playlists) {
      unique[playlist.id] = playlist;
    }
    await _database.write(_playlistsKey, jsonEncode(unique.values.map((p) => {
      'id': p.id,
      'name': p.name,
      'image_url': p.imageUrl,
      'owner': p.owner,
      'song_count': p.songCount,
      'is_public': p.isPublic,
    }).toList()));
  }

  Future<Playlist> createPlaylist(String name, {bool isPublic = false}) async {
    final current = await playlists();
    final playlist = Playlist(
      id: -DateTime.now().microsecondsSinceEpoch,
      name: name.trim(),
      songCount: 0,
      isPublic: isPublic,
    );
    await savePlaylists([playlist, ...current]);
    await savePlaylistSongs(playlist.id, const []);
    return playlist;
  }

  Future<void> upsertPlaylist(Playlist playlist) async {
    final current = await playlists();
    await savePlaylists([
      playlist,
      ...current.where((item) => item.id != playlist.id),
    ]);
  }

  String _playlistSongsKey(int playlistId) => 'playlist_songs_$playlistId';

  Future<List<Song>> playlistSongs(int playlistId) async =>
      _decodeSongs(await _database.read(_playlistSongsKey(playlistId)));

  Future<void> savePlaylistSongs(int playlistId, List<Song> songs) async {
    await _database.write(
      _playlistSongsKey(playlistId),
      jsonEncode(songs.map(_songToLocalJson).toList()),
    );
    final current = await playlists();
    final index = current.indexWhere((item) => item.id == playlistId);
    if (index >= 0) {
      final existing = current[index];
      await upsertPlaylist(Playlist(
        id: existing.id,
        name: existing.name,
        imageUrl: existing.imageUrl,
        owner: existing.owner,
        songCount: songs.length,
        isPublic: existing.isPublic,
      ));
    }
  }

  Future<Map<String, List<Song>>> homepageSections() async {
    final raw = await _database.read(_homeSectionsKey);
    if (raw == null || raw.isEmpty) return {};
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return {};
    return decoded.map((key, value) => MapEntry(
      key.toString(),
      value is List ? _decodeSongs(jsonEncode(value)) : <Song>[],
    ));
  }

  Future<void> saveHomepageSections(Map<String, List<Song>> sections) async {
    final compact = <String, dynamic>{};
    sections.forEach((key, songs) {
      compact[key] = songs.map(_songToLocalJson).toList();
    });
    await _database.write(_homeSectionsKey, jsonEncode(compact));
  }

  Future<void> saveHomepageSection(String key, List<Song> songs) async {
    final sections = await homepageSections();
    sections[key] = songs;
    await saveHomepageSections(sections);
  }

  Future<void> recordHistory(
    Song song, {
    required int listenedSeconds,
    required String eventType,
  }) async {
    if (song.id.isEmpty) return;
    final raw = await _database.read(_historyKey);
    final rows = <Map<String, dynamic>>[];
    if (raw != null && raw.isNotEmpty) {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        rows.addAll(decoded.whereType<Map>().map(
          (row) => Map<String, dynamic>.from(row),
        ));
      }
    }
    final now = DateTime.now().toUtc();
    final index = rows.indexWhere((row) => row['song_id'] == song.id);
    final previous = index >= 0 ? rows.removeAt(index) : <String, dynamic>{};
    rows.insert(0, {
      ..._songToLocalJson(song),
      'song_id': song.id,
      'played_at': now.toIso8601String(),
      'listened_seconds': ((previous['listened_seconds'] as num?)?.toInt() ?? 0) + listenedSeconds,
      'play_count': (previous['play_count'] as num? ?? 0).toInt() +
          (eventType == 'played' || eventType == 'complete' ? 1 : 0),
    });
    if (rows.length > historyLimit) rows.removeRange(historyLimit, rows.length);
    await _database.write(_historyKey, jsonEncode(rows));
  }

  Future<List<Map<String, dynamic>>> listeningHistory() async {
    final raw = await _database.read(_historyKey);
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return decoded.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .take(historyLimit)
        .toList(growable: false);
  }
}
