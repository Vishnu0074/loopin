import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:loopin/models/song.dart';
import 'package:loopin/services/jiosaavn_service.dart';

void main() {
  const target = Song(
    id: 'ytm:video123',
    title: 'Kesariya',
    artist: 'Arijit Singh',
    imageUrl: '',
    mediaUrl: '',
    durationSeconds: 268,
  );

  test('selects the highest quality exact JioSaavn match', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/api/search/songs');
      return http.Response(
        jsonEncode({
          'success': true,
          'data': {
            'results': [
              {
                'id': 'saavn-1',
                'name': 'Kesariya',
                'duration': '268',
                'artists': {
                  'primary': [{'name': 'Arijit Singh'}],
                },
                'downloadUrl': [
                  {'quality': '12kbps', 'url': 'https://cdn.example/12.mp4'},
                  {'quality': '320kbps', 'url': 'https://cdn.example/320.mp4'},
                  {'quality': '160kbps', 'url': 'https://cdn.example/160.mp4'},
                ],
              },
            ],
          },
        }),
        200,
      );
    });
    final service = JioSaavnService(
      client: client,
      baseUri: Uri.parse('https://saavn.test'),
    );

    expect(await service.resolveStream(target), 'https://cdn.example/320.mp4');
  });

  test('rejects a same-title result with a different artist', () async {
    final client = MockClient((request) async {
      return http.Response(
        jsonEncode({
          'data': {
            'results': [
              {
                'id': 'wrong-artist',
                'name': 'Kesariya',
                'duration': '268',
                'artists': {
                  'primary': [{'name': 'Another Singer'}],
                },
                'downloadUrl': [
                  {'quality': '320kbps', 'url': 'https://cdn.example/wrong.mp4'},
                ],
              },
            ],
          },
        }),
        200,
      );
    });
    final service = JioSaavnService(
      client: client,
      baseUri: Uri.parse('https://saavn.test'),
    );

    expect(await service.resolveStream(target), isNull);
  });

  test('rejects a different recording with a large duration mismatch', () async {
    final client = MockClient((request) async {
      return http.Response(
        jsonEncode({
          'data': {
            'results': [
              {
                'id': 'wrong-duration',
                'name': 'Kesariya',
                'duration': '190',
                'artists': {
                  'primary': [{'name': 'Arijit Singh'}],
                },
                'downloadUrl': [
                  {'quality': '320kbps', 'url': 'https://cdn.example/wrong.mp4'},
                ],
              },
            ],
          },
        }),
        200,
      );
    });
    final service = JioSaavnService(
      client: client,
      baseUri: Uri.parse('https://saavn.test'),
    );

    expect(await service.resolveStream(target), isNull);
  });

  test('uses the currently documented public API host by default', () async {
    final client = MockClient((request) async {
      expect(request.url.host, 'saavn.bycomsolutions.com');
      expect(request.url.path, '/api/search/songs');
      return http.Response(jsonEncode({'data': {'results': []}}), 200);
    });
    final service = JioSaavnService(client: client);

    expect(await service.resolveStream(target), isNull);
  });

  test('cools down the provider after a DNS failure', () async {
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      throw http.ClientException('SocketException: Failed host lookup');
    });
    final service = JioSaavnService(
      client: client,
      baseUri: Uri.parse('https://saavn.test'),
    );

    await expectLater(
      service.resolveStream(target),
      throwsA(isA<http.ClientException>()),
    );
    expect(await service.resolveStream(target), isNull);
    expect(requests, 1);
  });
}
