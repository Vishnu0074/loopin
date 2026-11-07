import '../../models/song.dart';

abstract class MusicRepository {
  Future<List<Song>> search(String query, {int pages = 1});
  Future<List<Song>> searchPage(String query, {int page = 1, int limit = 20});
  Future<String?> resolveStream(Song song);
}

