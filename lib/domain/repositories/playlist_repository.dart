import '../../models/playlist.dart';
import '../../models/song.dart';

abstract class PlaylistRepository {
  Future<List<Playlist>> list();
  Future<List<Playlist>> publicList();
  Future<Playlist> create(String name, {bool isPublic = false});
  Future<Map<String, dynamic>> detail(int id);
  Future<void> addSong(int id, Song song);
  Future<void> removeSong(int id, String songId);
  Future<void> reorder(int id, List<String> songIds);
  Future<List<Song>> likedSongs();
  Future<bool> toggleLike(Song song);
  Future<Map<String, dynamic>> historyPage({int page = 1, int pageSize = 20});
  Future<Map<String, dynamic>> stats();
}

