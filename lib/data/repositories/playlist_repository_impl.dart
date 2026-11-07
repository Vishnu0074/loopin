import '../../domain/repositories/playlist_repository.dart';
import '../../models/playlist.dart';
import '../../models/song.dart';
import '../../services/playlist_service.dart';

class PlaylistRepositoryImpl implements PlaylistRepository {
  final PlaylistService _service;

  PlaylistRepositoryImpl([PlaylistService? service])
      : _service = service ?? PlaylistService();

  @override
  Future<List<Playlist>> list() => _service.list();

  @override
  Future<List<Playlist>> publicList() => _service.publicList();

  @override
  Future<Playlist> create(String name, {bool isPublic = false}) =>
      _service.create(name, isPublic: isPublic);

  @override
  Future<Map<String, dynamic>> detail(int id) => _service.detail(id);

  @override
  Future<void> addSong(int id, Song song) => _service.addSong(id, song);

  @override
  Future<void> removeSong(int id, String songId) =>
      _service.removeSong(id, songId);

  @override
  Future<void> reorder(int id, List<String> songIds) =>
      _service.reorder(id, songIds);

  @override
  Future<List<Song>> likedSongs() => _service.likedSongs();

  @override
  Future<bool> toggleLike(Song song) => _service.toggleLike(song);

  @override
  Future<Map<String, dynamic>> historyPage({int page = 1, int pageSize = 20}) =>
      _service.historyPage(page: page, pageSize: pageSize);

  @override
  Future<Map<String, dynamic>> stats() => _service.stats();
}

