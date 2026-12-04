import '../models/song.dart';
import 'debug_log_service.dart';
import 'lyrics_index_store.dart';
import 'lyrics_service.dart';
import 'youtube_music_service.dart';

class LyricsSearchService {
  LyricsSearchService({
    LyricsIndexStore? index,
    LyricsService? lyrics,
    YouTubeMusicService? youtubeMusic,
  }) : _index = index ?? LyricsIndexStore(),
       _lyrics = lyrics ?? LyricsService(),
       _youtubeMusic = youtubeMusic ?? YouTubeMusicService();

  final LyricsIndexStore _index;
  final LyricsService _lyrics;
  final YouTubeMusicService _youtubeMusic;
  final _log = LoopinDebugLogService.instance;

  Future<void> indexSong(Song song, {String? youtubeVideoId}) async {
    if (song.id.isEmpty || await _index.contains(song.id)) return;
    String? lyricsText;
    if (youtubeVideoId != null && youtubeVideoId.trim().isNotEmpty) {
      try {
        lyricsText = await _youtubeMusic.fetchLyrics(youtubeVideoId);
      } catch (error) {
        _log.info('YouTube Music lyrics unavailable for ${song.title}: $error');
      }
    }

    if (lyricsText == null || lyricsText.trim().isEmpty) {
      lyricsText = (await _lyrics.fetch(song)).text;
    }
    await _index.cache(song, lyricsText);
  }

  Future<List<Song>> search(String phrase, {int limit = 50}) =>
      _index.search(phrase, limit: limit);
}
