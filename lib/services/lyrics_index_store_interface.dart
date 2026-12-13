import '../models/song.dart';

abstract interface class LyricsIndexStoreBackend {
  Future<bool> contains(String songId);

  Future<void> cache({
    required Song song,
    required String lyrics,
    required String normalizedLyrics,
  });

  Future<List<Song>> search(String normalizedPhrase, {required int limit});
}
