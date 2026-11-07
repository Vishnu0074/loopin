import '../../domain/repositories/music_repository.dart';
import '../../models/song.dart';
import '../../services/monochrome_api.dart';

class MusicRepositoryImpl implements MusicRepository {
  final MonochromeApi _api;

  MusicRepositoryImpl([MonochromeApi? api]) : _api = api ?? MonochromeApi();

  @override
  Future<List<Song>> search(String query, {int pages = 1}) =>
      _api.search(query, pages: pages);

  @override
  Future<List<Song>> searchPage(String query, {int page = 1, int limit = 20}) =>
      _api.searchPage(query, page: page, limit: limit);

  @override
  Future<String?> resolveStream(Song song) => _api.resolveStream(song);
}

