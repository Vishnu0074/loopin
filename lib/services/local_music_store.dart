import 'dart:async';
import 'dart:convert';
import 'app_storage.dart';

import '../models/playlist.dart';
import '../models/song.dart';
import 'local_music_database.dart';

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
  Future<void> _likeMutationJob = Future<void>.value();
  Future<void> _writeTail = Future<void>.value();

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final result = Completer<T>();
    _writeTail = _writeTail.then((_) async {
      try {
        result.complete(await operation());
      } catch (error, stackTrace) {
        result.completeError(error, stackTrace);
      }
    });
    return result.future;
  }

  static const _likedKey = 'liked_songs_v1';
  static const _playlistsKey = 'playlists_v1';
  static const _homeSectionsKey = 'homepage_sections_v1';
  static const _historyKey = 'listening_history_v1';
  static const _downloadsKey = 'downloaded_songs_v1';
  static const _remoteImportKey = 'remote_library_imported_v1';
  static const int historyLimit = 40;

  Map<String, dynamic> _songToLocalJson(Song song) => {
    'id': song.id,
    'title': song.title,
    'subtitle': song.subtitle ?? song.album ?? song.artist,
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
    album: row['album']?.toString(),
    subtitle: row['subtitle']?.toString(),
    imageUrl: Song.highQualityArtworkUrl(row['cover_image']?.toString()),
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

  Future<void> _writeLikedSongs(List<Song> songs) async {
    final unique = <String, Song>{};
    for (final song in songs) {
      if (song.id.isNotEmpty) unique.putIfAbsent(song.id, () => song);
    }
    await _database.write(
      _likedKey,
      jsonEncode(unique.values.map(_songToLocalJson).toList()),
    );
  }

  Future<void> saveLikedSongs(List<Song> songs) =>
      _serializeLikeMutation(() => _writeLikedSongs(songs));

  Future<void> mergeLikedSongs(List<Song> imported) =>
      _serializeLikeMutation(() async {
        final current = await likedSongs();
        final merged = <String, Song>{};
        for (final song in imported) {
          if (song.id.isNotEmpty) merged.putIfAbsent(song.id, () => song);
        }
        for (final song in current) {
          if (song.id.isNotEmpty) merged.putIfAbsent(song.id, () => song);
        }
        await _writeLikedSongs(merged.values.toList());
      });

  Future<T> _serializeLikeMutation<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    final next = _likeMutationJob.then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    _likeMutationJob = next.catchError((Object _) {});
    return completer.future;
  }

  Future<bool> toggleLike(Song song) =>
      _serializeLikeMutation(() async {
        final current = await likedSongs();
        final liked = current.any((item) => item.id == song.id);
        final next = liked
            ? current.where((item) => item.id != song.id).toList()
            : [song, ...current];
        await _writeLikedSongs(next);
        return !liked;
      });

  Future<void> setLiked(Song song, bool liked) =>
      _serializeLikeMutation(() async {
        final current = await likedSongs();
        final next = current.where((item) => item.id != song.id).toList();
        if (liked) next.insert(0, song);
        await _writeLikedSongs(next);
      });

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
      canEdit: row['can_edit'] == true || row['is_public'] != true,
    )).toList(growable: false);
  }

  Future<void> savePlaylists(List<Playlist> playlists) =>
      _serialize(() => _writePlaylists(playlists));

  Future<void> _writePlaylists(List<Playlist> playlists) async {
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
      'can_edit': p.canEdit,
    }).toList()));
  }

  Future<Playlist> createPlaylist(String name, {bool isPublic = false}) =>
      _serialize(() async {
        final normalizedName = name.trim();
        if (normalizedName.isEmpty) {
          throw ArgumentError.value(name, 'name', 'Playlist name cannot be empty.');
        }
        final current = await playlists();
        final id = -DateTime.now().microsecondsSinceEpoch;
        final playlist = Playlist(
          id: id,
          name: normalizedName,
          songCount: 0,
          isPublic: isPublic,
        );
        await _writePlaylists([playlist, ...current]);
        await _writePlaylistSongs(id, const []);
        return playlist;
      });

  Future<void> upsertPlaylist(Playlist playlist) =>
      _serialize(() async {
        final current = await playlists();
        await _writePlaylists([
          playlist,
          ...current.where((item) => item.id != playlist.id),
        ]);
      });

  Future<void> renamePlaylist(int playlistId, String name) =>
      _serialize(() async {
        final normalizedName = name.trim();
        if (normalizedName.isEmpty) {
          throw ArgumentError.value(name, 'name', 'Playlist name cannot be empty.');
        }
        final current = await playlists();
        final index = current.indexWhere((playlist) => playlist.id == playlistId);
        if (index < 0) throw StateError('Playlist not found.');
        final old = current[index];
        current[index] = Playlist(
          id: old.id,
          name: normalizedName,
          imageUrl: old.imageUrl,
          owner: old.owner,
          songCount: old.songCount,
          isPublic: old.isPublic,
          canEdit: old.canEdit,
        );
        await _writePlaylists(current);
      });

  Future<void> deletePlaylist(int playlistId) =>
      _serialize(() async {
        final current = await playlists();
        await _writePlaylists(
          current.where((playlist) => playlist.id != playlistId).toList(),
        );
        await _database.delete(_playlistSongsKey(playlistId));
      });

  String _playlistSongsKey(int playlistId) => 'playlist_songs_$playlistId';

  Future<List<Song>> playlistSongs(int playlistId) async =>
      _decodeSongs(await _database.read(_playlistSongsKey(playlistId)));

  Future<void> savePlaylistSongs(int playlistId, List<Song> songs) =>
      _serialize(() => _writePlaylistSongs(playlistId, songs));

  Future<void> updatePlaylistSongs(
    int playlistId,
    List<Song> Function(List<Song> current) update,
  ) => _serialize(() async {
    final current = await playlistSongs(playlistId);
    await _writePlaylistSongs(playlistId, update(current));
  });

  Future<void> _writePlaylistSongs(int playlistId, List<Song> songs) async {
    final unique = <String, Song>{};
    for (final song in songs) {
      if (song.id.isNotEmpty) unique.putIfAbsent(song.id, () => song);
    }
    final normalized = unique.values.toList(growable: false);
    await _database.write(
      _playlistSongsKey(playlistId),
      jsonEncode(normalized.map(_songToLocalJson).toList()),
    );
    final current = await playlists();
    final index = current.indexWhere((item) => item.id == playlistId);
    if (index >= 0) {
      final existing = current[index];
      await _writePlaylists(current.map((item) => item.id == playlistId
        ? Playlist(
            id: existing.id,
            name: existing.name,
            imageUrl: existing.imageUrl,
            owner: existing.owner,
            songCount: normalized.length,
            isPublic: existing.isPublic,
            canEdit: existing.canEdit,
          )
        : item).toList());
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
          (eventType == 'played' ? 1 : 0),
    });
    if (rows.length > historyLimit) rows.removeRange(historyLimit, rows.length);
    await _database.write(_historyKey, jsonEncode(rows));
  }


  Future<List<Song>> downloadedSongs() async {
    final raw = await _database.read(_downloadsKey);
    if (raw == null || raw.isEmpty) return const [];
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return decoded.whereType<Map>().map((row) {
      final song = _songFromLocalJson(row);
      return Song(
        id: row['source_song_id']?.toString() ??
            song.id.replaceFirst(RegExp(r'^local:'), ''),
        title: song.title,
        artist: song.artist,
        subtitle: song.subtitle,
        imageUrl: song.imageUrl,
        mediaUrl: row['local_uri']?.toString() ?? '',
        album: song.album,
        language: song.language,
        durationSeconds: song.durationSeconds,
        genre: song.genre,
      );
    }).where((song) => song.mediaUrl.startsWith('content://') ||
        song.mediaUrl.startsWith('file://')).toList(growable: false);
  }

  Future<Song?> downloadedSongFor(String sourceSongId) async {
    final songs = await downloadedSongs();
    for (final song in songs) {
      if (song.id == sourceSongId) return song;
    }
    return null;
  }

  Future<bool> hasDownloadedSong(String sourceSongId) async {
    final songs = await downloadedSongs();
    return songs.any((song) => song.id == sourceSongId);
  }

  Future<void> saveDownloadedSong(Song source, String localUri) async {
    if (!localUri.startsWith('content://') && !localUri.startsWith('file://')) {
      throw const FormatException('The downloaded file location is invalid.');
    }
    final current = await _database.read(_downloadsKey);
    final rows = current == null || current.isEmpty
        ? <Map<String, dynamic>>[]
        : (jsonDecode(current) as List)
            .whereType<Map>()
            .map((row) => Map<String, dynamic>.from(row))
            .toList();
    final localId = 'local:${source.id}';
    rows.removeWhere((row) => row['id'] == localId);
    rows.insert(0, {
      ..._songToLocalJson(source),
      'id': localId,
      'source_song_id': source.id,
      'local_uri': localUri,
      'downloaded_at': DateTime.now().toUtc().toIso8601String(),
    });
    await _database.write(_downloadsKey, jsonEncode(rows));
  }

  Future<Map<String, int>> storageBreakdown() async {
    int bytes(String? value) => value == null ? 0 : utf8.encode(value).length;
    final likes = await _database.read(_likedKey);
    final playlistData = await _database.read(_playlistsKey);
    var playlistBytes = bytes(playlistData);
    for (final playlist in await playlists()) {
      playlistBytes += bytes(await _database.read(_playlistSongsKey(playlist.id)));
    }
    final homepage = await _database.read(_homeSectionsKey);
    final history = await _database.read(_historyKey);
    final stats = await AppStorage().read(key: 'loopin_local_listening_tracking');
    return {
      'liked_songs': bytes(likes),
      'playlists': playlistBytes,
      'homepage_cache': bytes(homepage),
      'listening_history': bytes(history),
      'listening_stats': bytes(stats),
    };
  }

  Future<Map<String, dynamic>> exportBackup() async {
    final playlistRows = await playlists();
    final playlistDocuments = <String, String>{};
    for (final playlist in playlistRows) {
      final key = _playlistSongsKey(playlist.id);
      final value = await _database.read(key);
      if (value != null) playlistDocuments[key] = value;
    }
    return {
      'format': 'loopin_local_backup',
      'version': 1,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'documents': {
        _likedKey: await _database.read(_likedKey) ?? '[]',
        _playlistsKey: await _database.read(_playlistsKey) ?? '[]',
        _homeSectionsKey: await _database.read(_homeSectionsKey) ?? '{}',
        _historyKey: await _database.read(_historyKey) ?? '[]',
        _downloadsKey: await _database.read(_downloadsKey) ?? '[]',
        ...playlistDocuments,
      },
      'listening_stats': await AppStorage().read(
        key: 'loopin_local_listening_tracking',
      ) ?? '{}',
    };
  }

  Future<void> importBackup(Map<String, dynamic> backup) async {
    if (backup['format'] != 'loopin_local_backup' ||
        (backup['version'] as num?)?.toInt() != 1) {
      throw const FormatException('Unsupported Loopin backup file.');
    }
    final documents = backup['documents'];
    if (documents is! Map) {
      throw const FormatException('Backup does not contain local documents.');
    }
    for (final entry in documents.entries) {
      final key = entry.key.toString();
      final value = entry.value?.toString();
      if (value == null ||
          !(key == _likedKey ||
            key == _playlistsKey ||
            key == _homeSectionsKey ||
            key == _historyKey ||
            key == _downloadsKey ||
            key.startsWith('playlist_songs_'))) {
        continue;
      }
      await _database.write(key, value);
    }
    final stats = backup['listening_stats']?.toString();
    if (stats != null) {
      await AppStorage().write(
        key: 'loopin_local_listening_tracking',
        value: stats,
      );
    }
  }

  Future<void> clearHomepageCache() => _database.delete(_homeSectionsKey);

  Future<void> clearListeningHistory() => _database.delete(_historyKey);

  Future<bool> hasImportedRemoteLibrary() async =>
      (await _database.read(_remoteImportKey)) == '1';

  Future<void> markRemoteLibraryImported() =>
      _database.write(_remoteImportKey, '1');

  Future<void> importHistoryRows(List<Map<String, dynamic>> imported) async {
    final existing = await listeningHistory();
    final byId = <String, Map<String, dynamic>>{};
    for (final row in [...imported, ...existing]) {
      final id = row['song_id']?.toString() ?? row['id']?.toString() ?? '';
      if (id.isEmpty) continue;
      final normalized = <String, dynamic>{
        'id': id,
        'song_id': id,
        'title': row['title']?.toString() ?? '',
        'subtitle': row['subtitle']?.toString() ??
            row['album']?.toString() ?? row['artist']?.toString() ?? '',
        'artist': row['artist']?.toString() ?? 'Unknown Artist',
        'album': row['album']?.toString(),
        'cover_image': row['cover_image']?.toString() ??
            row['image_url']?.toString() ?? '',
        'duration_seconds': (row['duration_seconds'] as num?)?.toInt(),
        'language': row['language']?.toString(),
        'genre': row['genre']?.toString(),
        'played_at': row['played_at']?.toString() ??
            row['last_played_at']?.toString() ??
            DateTime.fromMillisecondsSinceEpoch(0).toUtc().toIso8601String(),
        'listened_seconds': (row['listened_seconds'] as num?)?.toInt() ?? 0,
        'play_count': (row['play_count'] as num?)?.toInt() ?? 0,
      };
      final previous = byId[id];
      if (previous == null) {
        byId[id] = normalized;
      } else {
        final oldTime = DateTime.tryParse(previous['played_at'].toString());
        final newTime = DateTime.tryParse(normalized['played_at'].toString());
        if (newTime != null && (oldTime == null || newTime.isAfter(oldTime))) {
          byId[id] = normalized;
        }
      }
    }
    final rows = byId.values.toList()
      ..sort((a, b) => (DateTime.tryParse(b['played_at'].toString()) ??
              DateTime.fromMillisecondsSinceEpoch(0))
          .compareTo(DateTime.tryParse(a['played_at'].toString()) ??
              DateTime.fromMillisecondsSinceEpoch(0)));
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
