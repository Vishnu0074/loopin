import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:loopin/models/playback_queue_snapshot.dart';
import 'package:loopin/models/song.dart';

Song _song(String id, {String mediaUrl = ''}) => Song(
  id: id,
  title: 'Title $id',
  artist: 'Artist',
  imageUrl: '',
  mediaUrl: mediaUrl,
);

void main() {
  test('round-trips the queue, pending candidates, and playhead', () {
    final snapshot = PlaybackQueueSnapshot(
      queue: [_song('current'), _song('next')],
      pendingCandidates: [_song('pending')],
      currentIndex: 1,
      position: const Duration(minutes: 1, seconds: 12),
      poolMode: true,
    );

    final restored = PlaybackQueueSnapshot.decode(snapshot.encode());

    expect(restored, isNotNull);
    expect(restored!.queue.map((song) => song.id), ['current', 'next']);
    expect(restored.pendingCandidates.single.id, 'pending');
    expect(restored.currentIndex, 1);
    expect(restored.position, const Duration(minutes: 1, seconds: 12));
    expect(restored.poolMode, isTrue);
  });

  test('strips saved proxy tokens and applies the current token on restore', () {
    final snapshot = PlaybackQueueSnapshot(
      queue: [
        _song(
          'current',
          mediaUrl:
              'https://loopin.example/catalog/music/stream/track-1/?proxy=1&token=old-secret',
        ),
      ],
      pendingCandidates: const [],
      currentIndex: 0,
      position: Duration.zero,
      poolMode: false,
    );

    final encoded = snapshot.encode();
    expect(encoded, isNot(contains('old-secret')));
    final stored = jsonDecode(encoded) as Map<String, dynamic>;
    expect(stored['queue'][0]['media_url'], contains('proxy=1'));

    final restored = PlaybackQueueSnapshot.decode(
      encoded,
      proxyToken: 'new-secret',
    );
    expect(restored!.queue.single.mediaUrl, contains('token=new-secret'));
  });
}