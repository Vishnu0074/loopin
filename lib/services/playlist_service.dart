import 'dart:async';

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
  Future<void>? _remoteImportJob;
  Future<void> _playlistMutationJob = Future<void>.value();

  Future<T> _serializePlaylistMutation<T>(
    Future<T> Function() action,
  ) {
    final completer = Completer<T>();
    final next = _playlistMutationJob.then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    _playlistMutationJob = next.catchError((Object _) {});
    return completer.future;
  }

  Future<List<Playlist>> list() => _local.playlists();

  /// One-time import for users upgrading from the old server-backed library.
  /// The UI loads local data first; this migration runs afterward and is never
  /// required for offline startup.
  Future<void> importRemoteLibraryOnce() async {
    final active = _remoteImportJob;
    if (active != null) {
      await active;
      return;
    }
    final job = _importRemoteLibraryOnce();
    _remoteImportJob = job;
    try {
      await job;
    } finally {
      _remoteImportJob = null;
    }
  }

  Future<void> _importRemoteLibraryOnce() async {
    if (await _local.hasImportedRemoteLibrary()) return;
    final token = await _api.accessToken();
    if (token == null || token.isEmpty) return;

    final data = await _api.get('/playlists/');
    final ownRows = (data['playlists'] as List? ?? const [])
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
    final publicRows = (data['public_playlists'] as List? ?? const [])
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
    final imported = [...ownRows, ...publicRows]
        .map(Playlist.fromJson)
        .toList();
    await _serializePlaylistMutation(() async {
      final existing = await _local.playlists();
      await _local.savePlaylists([...existing, ...imported]);
    });

    for (final row in ownRows) {
      final id = (row['id'] as num?)?.toInt();
      if (id == null) continue;
      try {
        final detail = await _api.get('/playlists/$id/');
        final songs = (detail['songs'] as List? ?? const [])
            .whereType<Map>()
            .map((item) {
              final metadata = item['metadata'] is Map
                  ? Map<String, dynamic>.from(item['metadata'] as Map)
                  : <String, dynamic>{};
              return Song(
                id: item['song_id']?.toString() ??
                    item['id']?.toString() ?? '',
                title: item['title']?.toString() ?? '',
                artist: item['artist']?.toString() ?? 'Unknown Artist',
                album: item['album']?.toString(),
                subtitle: item['subtitle']?.toString(),
                imageUrl: item['image_url']?.toString() ??
                    item['cover_image']?.toString() ?? '',
                mediaUrl: '',
                durationSeconds:
                    (metadata['duration_seconds'] as num?)?.toInt(),
                language: metadata['language']?.toString(),
                genre: metadata['genre']?.toString(),
              );
            })
            .where((song) => song.id.isNotEmpty)
            .toList();
        await _serializePlaylistMutation(() async {
          final existingSongs = await _local.playlistSongs(id);
          if (existingSongs.isEmpty) {
            await _serializePlaylistMutation(() async {
          final current = await _local.playlistSongs(id);
          if (current.isEmpty) {
            await _local.savePlaylistSongs(id, songs);
          } else {
            songs = current;
          }
        });
          }
        });
      } catch (_) {
        // Keep the playlist metadata; details can be fetched when opened.
      }
    }

    final likesResponse = await _api.get('/listening/likes/');
    final importedLikes = (likesResponse['likes'] as List? ?? const [])
        .whereType<Map>()
        .map((row) => Song(
          id: row['song_id']?.toString() ?? '',
          title: row['title']?.toString() ?? '',
          artist: row['artist']?.toString() ?? 'Unknown Artist',
          album: row['album']?.toString(),
          imageUrl: row['image_url']?.toString() ?? '',
          mediaUrl: '',
        ))
        .where((song) => song.id.isNotEmpty)
        .toList();
    await _local.mergeLikedSongs(importedLikes);

    try {
      final remoteStats = await _api.get('/listening/stats/');
      await StatsService().importRemoteStatsSnapshot(remoteStats);
    } catch (_) {}

    try {
      final historyResponse =
          await _api.get('/listening/history/?page=1&page_size=40');
      final historyRows = (historyResponse['items'] ??
              historyResponse['results'] ??
              const [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      await _local.importHistoryRows(historyRows);
    } catch (_) {}

    await _local.markRemoteLibraryImported();
  }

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
      await _serializePlaylistMutation(() async {
        final current = await _local.playlists();
        await _local.savePlaylists([...current, ...remote]);
      });
      return remote;
    } catch (_) {
      return cached;
    }
  }

  Future<Playlist> create(String name, {bool isPublic = false}) =>
      _serializePlaylistMutation(
        () => _local.createPlaylist(name, isPublic: isPublic),
      );

  Future<Map<String, dynamic>> detail(int id) async {
    final matches = (await _local.playlists())
        .where((item) => item.id == id)
        .toList();
    if (matches.isEmpty) throw StateError('Playlist not found locally.');
    final playlist = matches.first;
    var songs = await _local.playlistSongs(id);
    if (songs.isEmpty && id > 0) {
      try {
        final remote = await _api.get('/playlists/$id/');
        songs = (remote['songs'] as List? ?? const [])
            .whereType<Map>()
            .map((item) {
              final metadata = item['metadata'] is Map
                  ? Map<String, dynamic>.from(item['metadata'] as Map)
                  : <String, dynamic>{};
              return Song(
                id: item['song_id']?.toString() ?? item['id']?.toString() ?? '',
                title: item['title']?.toString() ?? '',
                artist: item['artist']?.toString() ?? 'Unknown Artist',
                album: item['album']?.toString(),
                imageUrl: item['image_url']?.toString() ?? '',
                mediaUrl: '',
                durationSeconds: (metadata['duration_seconds'] as num?)?.toInt(),
                language: metadata['language']?.toString(),
                genre: metadata['genre']?.toString(),
              );
            })
            .where((song) => song.id.isNotEmpty)
            .toList();
        await _local.savePlaylistSongs(id, songs);
      } catch (_) {}
    }
    return {
      'id': playlist.id,
      'name': playlist.name,
      'song_count': songs.length,
      'image_url': playlist.imageUrl,
      'is_public': playlist.isPublic,
      'can_edit': playlist.canEdit,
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

  Future<void> setVisibility(int id, {required bool isPublic}) =>
      _serializePlaylistMutation(() async {
        final matches = (await _local.playlists())
            .where((item) => item.id == id)
            .toList();
        if (matches.isEmpty) return;
        final current = matches.first;
        if (!current.canEdit) {
          throw StateError('This playlist cannot be edited on this device.');
        }
        await _local.upsertPlaylist(Playlist(
          id: current.id,
          name: current.name,
          imageUrl: current.imageUrl,
          owner: current.owner,
          songCount: current.songCount,
          isPublic: isPublic,
          canEdit: current.canEdit,
        ));
      });

  Future<void> renamePlaylist(int id, String name) =>
      _serializePlaylistMutation(() async {
        final playlist = (await _local.playlists())
            .where((item) => item.id == id)
            .toList();
        if (playlist.isEmpty || !playlist.first.canEdit) {
          throw StateError('This playlist cannot be edited on this device.');
        }
        final normalized = name.trim();
        if (normalized.isEmpty) {
          throw ArgumentError('Playlist name cannot be empty.');
        }
        await _local.renamePlaylist(id, normalized);
      });

  Future<void> deletePlaylist(int id) =>
      _serializePlaylistMutation(() async {
        final playlist = (await _local.playlists())
            .where((item) => item.id == id)
            .toList();
        if (playlist.isEmpty || !playlist.first.canEdit) {
          throw StateError('This playlist cannot be deleted on this device.');
        }
        await _local.deletePlaylist(id);
      });

  Future<Set<int>> playlistIdsContainingSong(String songId) async {
    if (songId.isEmpty) return <int>{};
    final playlists = await _local.playlists();
    final matches = <int>{};
    for (final playlist in playlists) {
      final songs = await _local.playlistSongs(playlist.id);
      if (songs.any((song) => song.id == songId)) {
        matches.add(playlist.id);
      }
    }
    return matches;
  }

  Future<bool> addSongIfAbsent(int id, Song song) =>
      _serializePlaylistMutation(() async {
        final playlist = (await _local.playlists())
            .where((item) => item.id == id)
            .toList();
        if (playlist.isEmpty) throw StateError('Playlist not found.');
        if (!playlist.first.canEdit) {
          throw StateError('This playlist cannot be edited on this device.');
        }
        final songs = await _local.playlistSongs(id);
        if (songs.any((item) => item.id == song.id)) return false;
        await _local.savePlaylistSongs(id, [...songs, song]);
        return true;
      });

  Future<void> addSong(int id, Song song) async {
    await addSongIfAbsent(id, song);
  }

  Future<void> removeSong(int id, String songId) =>
      _serializePlaylistMutation(() async {
        final playlist = (await _local.playlists())
            .where((item) => item.id == id)
            .toList();
        if (playlist.isEmpty || !playlist.first.canEdit) {
          throw StateError('This playlist cannot be edited on this device.');
        }
        final songs = await _local.playlistSongs(id);
        await _local.savePlaylistSongs(
          id,
          songs.where((song) => song.id != songId).toList(),
        );
      });

  Future<void> reorder(int id, List<String> ids) =>
      _serializePlaylistMutation(() async {
        final playlist = (await _local.playlists())
            .where((item) => item.id == id)
            .toList();
        if (playlist.isEmpty || !playlist.first.canEdit) {
          throw StateError('This playlist cannot be edited on this device.');
        }
        final songs = await _local.playlistSongs(id);
        final byId = {for (final song in songs) song.id: song};
        final ordered = <Song>[
          for (final songId in ids)
            if (byId.containsKey(songId)) byId.remove(songId)!,
          ...byId.values,
        ];
        await _local.savePlaylistSongs(id, ordered);
      });

  Future<Map<String, dynamic>> sources() async {
    final liked = await _local.likedSongs();
    final history = await _local.listeningHistory();
    Song historySong(Map row) => Song(
      id: row['song_id']?.toString() ?? row['id']?.toString() ?? '',
      title: row['title']?.toString() ?? 'Unknown Title',
      artist: row['artist']?.toString() ?? 'Unknown Artist',
      album: row['album']?.toString(),
      subtitle: row['subtitle']?.toString(),
      imageUrl: row['cover_image']?.toString() ??
          row['image_url']?.toString() ?? '',
      mediaUrl: '',
      durationSeconds: (row['duration_seconds'] as num?)?.toInt(),
      language: row['language']?.toString(),
    );
    return {
      'liked': liked.map((song) => {
        'song_id': song.id,
        'title': song.title,
        'artist': song.artist,
        'album': song.album,
        'image_url': song.imageUrl,
      }).toList(),
      'recent': history
          .map(historySong)
          .where((song) => song.id.isNotEmpty)
          .map((song) => {
            'song_id': song.id,
            'title': song.title,
            'artist': song.artist,
            'album': song.album,
            'image_url': song.imageUrl,
          })
          .toList(),
      'offline': true,
    };
  }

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
