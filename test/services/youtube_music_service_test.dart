import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:loopin/models/song.dart';
import 'package:loopin/services/youtube_music_service.dart';

void main() {
  test('recommendations initialize the client before building request context', () async {
    final requestedPaths = <String>[];
    final client = MockClient((request) async {
      requestedPaths.add(request.url.path);
      if (request.method == 'GET') {
        return http.Response('<html></html>', 200);
      }
      if (request.url.path.endsWith('/search')) {
        return http.Response(
          jsonEncode({
            'contents': [
              {
                'musicResponsiveListItemRenderer': {
                  'playlistItemData': {'videoId': 'seed-video'},
                  'flexColumns': [
                    {
                      'musicResponsiveListItemFlexColumnRenderer': {
                        'text': {'runs': [{'text': 'Seed Song'}]},
                      },
                    },
                    {
                      'musicResponsiveListItemFlexColumnRenderer': {
                        'text': {'runs': [{'text': 'Seed Artist'}]},
                      },
                    },
                  ],
                },
              },
            ],
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/next')) {
        return http.Response(
          jsonEncode({
            'contents': [
              {
                'playlistPanelVideoRenderer': {
                  'videoId': 'recommended-video',
                  'title': {'runs': [{'text': 'Recommended Song'}]},
                  'longBylineText': {'runs': [{'text': 'Another Artist'}]},
                  'thumbnail': {
                    'thumbnails': [{'url': 'https://example.com/cover.jpg'}],
                  },
                  'lengthText': {'simpleText': '3:12'},
                },
              },
            ],
          }),
          200,
        );
      }
      return http.Response('{}', 404);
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

    expect(requestedPaths, contains('/'));
    expect(requestedPaths, contains('/youtubei/v1/search'));
    expect(requestedPaths, contains('/youtubei/v1/next'));
    expect(recommendations, hasLength(1));
    expect(recommendations.single.id, 'ytm:recommended-video');
  });

  test('combines and interleaves radio results from multiple YouTube seeds', () async {
    final requestedSeeds = <String>[];
    final client = MockClient((request) async {
      if (request.method == 'GET') return http.Response('<html></html>', 200);
      if (request.url.path.endsWith('/next')) {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final seedId = body['videoId']?.toString() ?? '';
        requestedSeeds.add(seedId);
        return http.Response(
          jsonEncode({
            'contents': [
              {
                'playlistPanelVideoRenderer': {
                  'videoId': 'from-$seedId',
                  'title': {'runs': [{'text': 'Track from $seedId'}]},
                  'longBylineText': {'runs': [{'text': 'Artist $seedId'}]},
                  'thumbnail': {
                    'thumbnails': [{'url': 'https://example.com/$seedId.jpg'}],
                  },
                  'lengthText': {'simpleText': '3:00'},
                },
              },
            ],
          }),
          200,
        );
      }
      return http.Response('{}', 404);
    });

    final service = YouTubeMusicService.forTesting(client);
    final recommendations = await service.recommendationsForSeeds(
      const [
        Song(
          id: 'ytm:seed-one',
          title: 'Seed One',
          artist: 'Artist One',
          imageUrl: '',
          mediaUrl: '',
        ),
        Song(
          id: 'ytm:seed-two',
          title: 'Seed Two',
          artist: 'Artist Two',
          imageUrl: '',
          mediaUrl: '',
        ),
      ],
      limit: 10,
    );

    expect(requestedSeeds, ['seed-one', 'seed-two']);
    expect(
      recommendations.map((song) => song.id),
      ['ytm:from-seed-one', 'ytm:from-seed-two'],
    );
  });
}
