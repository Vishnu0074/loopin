import 'package:flutter_test/flutter_test.dart';
import 'package:loopin/models/song.dart';
import 'package:loopin/services/playback_cache_plan.dart';

Song _song(String id) => Song(
  id: id,
  title: 'Title $id',
  artist: 'Artist',
  imageUrl: '',
  mediaUrl: 'https://cdn.example/$id.mp3',
);

void main() {
  group('upcomingSongsToCache', () {
    test('selects the next three tracks after the current one', () {
      final queue = [_song('a'), _song('b'), _song('c'), _song('d'), _song('e')];
      expect(
        upcomingSongsToCache(queue, 0).map((song) => song.id),
        ['b', 'c', 'd'],
      );
      expect(
        upcomingSongsToCache(queue, 2).map((song) => song.id),
        ['d', 'e'],
      );
    });

    test('returns nothing at the end of the queue or with a missing index', () {
      final queue = [_song('a')];
      expect(upcomingSongsToCache(queue, 0), isEmpty);
      expect(upcomingSongsToCache(queue, null), isEmpty);
      expect(upcomingSongsToCache(const [], 0), isEmpty);
    });

    test('skips tracks that have no id', () {
      final queue = [
        _song('a'),
        _song(''),
        _song('b'),
        _song('c'),
        _song('d'),
      ];
      expect(
        upcomingSongsToCache(queue, 0).map((song) => song.id),
        ['b', 'c', 'd'],
      );
    });
  });

  group('shouldPromoteCachedTrack', () {
    test('replaces upcoming network sources and keeps the active track', () {
      expect(
        shouldPromoteCachedTrack(trackIndex: 2, currentIndex: 0),
        isTrue,
      );
      expect(
        shouldPromoteCachedTrack(trackIndex: 0, currentIndex: 0),
        isFalse,
      );
      expect(
        shouldPromoteCachedTrack(trackIndex: 1, currentIndex: 2),
        isFalse,
      );
    });

    test('waits when the next track is about to start', () {
      expect(
        shouldPromoteCachedTrack(
          trackIndex: 1,
          currentIndex: 0,
          duration: const Duration(minutes: 3),
          position: const Duration(minutes: 2, seconds: 58),
        ),
        isFalse,
      );
      expect(
        shouldPromoteCachedTrack(
          trackIndex: 2,
          currentIndex: 0,
          duration: const Duration(minutes: 3),
          position: const Duration(minutes: 2, seconds: 58),
        ),
        isTrue,
      );
    });
  });

  test('cache file names are stable and safe', () {
    final name = cacheFileNameFor('ytm:abc/123');
    expect(name, cacheFileNameFor('ytm:abc/123'));
    expect(name.contains('/'), isFalse);
    expect(name.endsWith('.audio'), isTrue);
    expect(name, isNot(cacheFileNameFor('ytm:abc/124')));
  });
}
