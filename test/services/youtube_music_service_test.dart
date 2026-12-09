import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:loopin/models/song.dart';
import 'package:loopin/services/youtube_music_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('recommendations use the shared Loopin V2 API contract', () async {
    final requestedPaths = <String>[];
    final client = MockClient((request) async {
      requestedPaths.add(request.url.path);
      if (request.method == 'POST' &&
          request.url.path.endsWith('/api/recommendations/youtube/next/')) {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['current']['title'], 'Seed Song');
        expect(body['current']['artist'], 'Seed Artist');
        expect(body['limit'], 5);
        return http.Response(
          jsonEncode({
            'queue': [
              {
                'id': 'ytm:recommended-video',
                'title': 'Recommended Song',
                'artist': 'Another Artist',
                'imageUrl': 'https://example.com/cover.jpg',
                'duration': 192,
                'genre': 'YouTube Music',
              },
            ],
            'count': 1,
            'source': 'youtube_v2_radio',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response('{}', 404, headers: {'content-type': 'application/json'});
    });

    final service = YouTubeMusicService.forTesting(client);
    final recommendations = await service.recommendationsFor(
      const Song(
        id: 'seed',
        title: 'Seed Song',
        artist: 'Seed Artist',
        imageUrl: '',
        mediaUrl: '',
      ),
      limit: 5,
    );

    expect(requestedPaths, ['/api/recommendations/youtube/next/']);
    expect(recommendations, hasLength(1));
    expect(recommendations.single.id, 'ytm:recommended-video');
    expect(recommendations.single.durationSeconds, 192);
  });
}
