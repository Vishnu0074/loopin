import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:loopin/models/playback_queue_snapshot.dart';
import 'package:loopin/models/song.dart';

void main() {
  Song song(String mediaUrl) => Song(
        id: 'ytm:video123',
        title: 'Test Song',
        artist: 'Test Artist',
        imageUrl: '',
        mediaUrl: mediaUrl,
      );

  test('does not persist temporary provider stream URLs', () {
    final snapshot = PlaybackQueueSnapshot(
      queue: [song('https://aac.saavncdn.com/temporary/song.mp4')],
      pendingCandidates: const [],
      currentIndex: 0,
      position: Duration.zero,
      poolMode: false,
    );

    final encoded = jsonDecode(snapshot.encode()) as Map<String, dynamic>;
    final queue = encoded['queue'] as List;
    expect((queue.first as Map)['media_url'], isEmpty);

    final restored = PlaybackQueueSnapshot.decode(snapshot.encode());
    expect(restored?.queue.single.id, 'ytm:video123');
    expect(restored?.queue.single.mediaUrl, isEmpty);
  });

  test('preserves user-owned local media URLs in snapshots', () {
    const localUrl = 'file:///data/user/0/vishnu.origin.loopin/song.mp3';
    final snapshot = PlaybackQueueSnapshot(
      queue: [song(localUrl)],
      pendingCandidates: const [],
      currentIndex: 0,
      position: Duration.zero,
      poolMode: false,
    );

    final encoded = jsonDecode(snapshot.encode()) as Map<String, dynamic>;
    final queue = encoded['queue'] as List;
    expect((queue.first as Map)['media_url'], localUrl);
  });

  test('keeps backend proxy URL but removes its access token', () {
    final snapshot = PlaybackQueueSnapshot(
      queue: [
        song(
          'https://api.example/catalog/music/stream/track-1/?token=secret',
        ),
      ],
      pendingCandidates: const [],
      currentIndex: 0,
      position: Duration.zero,
      poolMode: false,
    );

    final encoded = jsonDecode(snapshot.encode()) as Map<String, dynamic>;
    final queue = encoded['queue'] as List;
    final savedUrl = (queue.first as Map)['media_url'].toString();
    expect(savedUrl, contains('/catalog/music/stream/track-1/'));
    expect(savedUrl, isNot(contains('secret')));
  });
}
