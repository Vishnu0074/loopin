import 'dart:async';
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

  test('coalesces concurrent stream resolutions for the same video', () async {
    var calls = 0;
    final resolver = Completer<String?>();
    final service = YouTubeMusicService.forTesting(
      MockClient((_) async => http.Response('{}', 200)),
      streamResolver: (_) {
        calls++;
        return resolver.future;
      },
    );

    final first = service.resolveStream('abcdefghijk');
    final second = service.resolveStream('abcdefghijk');
    await Future<void>.delayed(Duration.zero);
    expect(calls, 1);

    resolver.complete('https://cdn.example/audio');
    expect(await first, 'https://cdn.example/audio');
    expect(await second, 'https://cdn.example/audio');
  });

  test('reuses a resolved stream URL while its signed expiry is valid', () async {
    var calls = 0;
    final expiry =
        DateTime.now().add(const Duration(minutes: 5)).millisecondsSinceEpoch ~/ 1000;
    final url = 'https://cdn.example/audio?expire=$expiry';
    final service = YouTubeMusicService.forTesting(
      MockClient((_) async => http.Response('{}', 200)),
      streamResolver: (_) async {
        calls++;
        return url;
      },
    );

    expect(await service.resolveStream('abcdefghijk'), url);
    expect(await service.resolveStream('abcdefghijk'), url);
    expect(calls, 1);
  });

  test('does not cache a stream URL that is close to or past expiry', () async {
    var calls = 0;
    final expiry =
        DateTime.now().subtract(const Duration(minutes: 1)).millisecondsSinceEpoch ~/ 1000;
    final service = YouTubeMusicService.forTesting(
      MockClient((_) async => http.Response('{}', 200)),
      streamResolver: (_) async {
        calls++;
        return 'https://cdn.example/audio?expire=$expiry';
      },
    );

    expect(await service.resolveStream('abcdefghijk'), isNotNull);
    expect(await service.resolveStream('abcdefghijk'), isNotNull);
    expect(calls, 2);
  });

  test('reuses a valid cached URL while the provider circuit is open', () async {
    var calls = 0;
    const cachedId = 'cachedid001';
    final service = YouTubeMusicService.forTesting(
      MockClient((_) async => http.Response('{}', 200)),
      streamResolutionTimeout: const Duration(milliseconds: 5),
      providerTimeoutThreshold: 2,
      streamResolver: (videoId) {
        calls++;
        if (videoId == cachedId) {
          return Future<String?>.value('https://cdn.example/audio');
        }
        return Completer<String?>().future;
      },
    );

    expect(await service.resolveStream(cachedId), 'https://cdn.example/audio');
    expect(await service.resolveStream('timeoutid01'), isNull);
    expect(await service.resolveStream('timeoutid02'), isNull);
    expect(service.isStreamProviderCoolingDown, isTrue);
    expect(await service.resolveStream(cachedId), 'https://cdn.example/audio');
    expect(calls, 3);
  });

  test('cools down a failed stream instead of resolving it repeatedly', () async {
    var calls = 0;
    final service = YouTubeMusicService.forTesting(
      MockClient((_) async => http.Response('{}', 200)),
      streamResolver: (_) async {
        calls++;
        return null;
      },
    );

    expect(await service.resolveStream('abcdefghijk'), isNull);
    expect(await service.resolveStream('abcdefghijk'), isNull);
    expect(calls, 1);
  });


  test('opens a provider circuit after consecutive stream timeouts', () async {
    var calls = 0;
    final service = YouTubeMusicService.forTesting(
      MockClient((_) async => http.Response('{}', 200)),
      streamResolutionTimeout: const Duration(milliseconds: 5),
      providerTimeoutThreshold: 2,
      providerCooldownDuration: const Duration(minutes: 1),
      streamResolver: (_) {
        calls++;
        return Completer<String?>().future;
      },
    );

    expect(await service.resolveStream('abcdefghijk'), isNull);
    expect(service.isStreamProviderCoolingDown, isFalse);
    expect(await service.resolveStream('lmnopqrstuv'), isNull);
    expect(service.isStreamProviderCoolingDown, isTrue);
    expect(await service.resolveStream('zyxwvutsrq1'), isNull);
    expect(calls, 2);
  });

  test('successful resolution resets consecutive timeout failures', () async {
    var calls = 0;
    final service = YouTubeMusicService.forTesting(
      MockClient((_) async => http.Response('{}', 200)),
      streamResolutionTimeout: const Duration(milliseconds: 5),
      providerTimeoutThreshold: 2,
      streamResolver: (_) {
        calls++;
        if (calls == 2) return Future<String?>.value('https://cdn.example/audio');
        return Completer<String?>().future;
      },
    );

    expect(await service.resolveStream('abcdefghijk'), isNull);
    expect(await service.resolveStream('lmnopqrstuv'), 'https://cdn.example/audio');
    expect(service.isStreamProviderCoolingDown, isFalse);
  });

  test('treats YouTube lyrics 404 as a cached miss', () async {
    var lyricsRequests = 0;
    final client = MockClient((request) async {
      if (request.method == 'GET') return http.Response('<html></html>', 200);
      lyricsRequests++;
      return http.Response('{}', 404);
    });
    final service = YouTubeMusicService.forTesting(client);

    expect(await service.fetchLyrics('abcdefghijk'), isNull);
    expect(await service.fetchLyrics('abcdefghijk'), isNull);
    expect(lyricsRequests, 1);
  });

  test('bot verification cools down all YouTube stream requests', () async {
    var calls = 0;
    final service = YouTubeMusicService.forTesting(
      MockClient((_) async => http.Response('{}', 200)),
      streamResolver: (_) async {
        calls++;
        throw StateError("Sign in to confirm you're not a bot");
      },
    );

    expect(await service.resolveStream('abcdefghijk'), isNull);
    expect(service.isStreamProviderCoolingDown, isTrue);
    expect(await service.resolveStream('lmnopqrstuv'), isNull);
    expect(calls, 1);
  });
}
