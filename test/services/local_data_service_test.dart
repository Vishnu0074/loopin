import 'package:flutter_test/flutter_test.dart';
import 'package:loopin/models/song.dart';
import 'package:loopin/services/local_data_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LocalDataService', () {
    final service = LocalDataService();

    setUp(() async {
      await service.clearLibraryData();
      await service.clearHistoryData();
      await service.clearHomeAndStatsData();
    });

    test('saves and toggles liked songs locally', () async {
      const song = Song(
        id: 'ytm:1',
        title: 'Track One',
        artist: 'Artist One',
        album: 'Album One',
        imageUrl: 'https://example.com/1.jpg',
        mediaUrl: 'https://example.com/1.mp3',
      );

      expect(await service.toggleLike(song), isTrue);
      final liked = await service.loadLikedSongs();
      expect(liked.length, 1);
      expect(liked.first.id, 'ytm:1');
      expect(liked.first.mediaUrl, '');

      expect(await service.toggleLike(song), isFalse);
      expect(await service.loadLikedSongs(), isEmpty);
    });

    test('creates playlists and manages songs locally', () async {
      final playlist = await service.createPlaylist('Roadtrip');
      expect(playlist.id, lessThan(0));
      expect(playlist.name, 'Roadtrip');

      const songA = Song(
        id: 's1',
        title: 'Alpha',
        artist: 'Artist A',
        imageUrl: 'https://example.com/a.jpg',
        mediaUrl: '',
      );
      const songB = Song(
        id: 's2',
        title: 'Beta',
        artist: 'Artist B',
        imageUrl: 'https://example.com/b.jpg',
        mediaUrl: '',
      );

      await service.addSongToPlaylist(playlist.id, songA);
      await service.addSongToPlaylist(playlist.id, songB);
      await service.reorderPlaylist(playlist.id, ['s2', 's1']);

      final detail = await service.playlistDetail(playlist.id);
      final songs = detail['songs'] as List;
      expect(songs.length, 2);
      expect(songs.first['song_id'], 's2');

      await service.removeSongFromPlaylist(playlist.id, 's2');
      final afterRemove = await service.playlistDetail(playlist.id);
      expect((afterRemove['songs'] as List).length, 1);
    });

    test('caps listening history at 30 songs with only required fields', () async {
      for (var i = 1; i <= 35; i++) {
        await service.recordListeningHistory(
          Song(
            id: 'song-$i',
            title: 'Title $i',
            artist: 'Artist $i',
            imageUrl: 'https://example.com/$i.jpg',
            mediaUrl: 'https://example.com/$i.mp3',
            durationSeconds: 200,
          ),
        );
      }

      final history = await service.loadListeningHistory();
      expect(history.length, LocalDataService.maxHistoryItems);
      expect(history.first['song_id'], 'song-35');
      expect(history.last['song_id'], 'song-6');
      expect(history.first.containsKey('media_url'), isFalse);
      expect(history.first.containsKey('duration_seconds'), isFalse);
      expect(history.first.keys, containsAll(['song_id', 'title', 'artist', 'image_url', 'played_at']));
    });
  });
}
