import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:loopin/services/auth_service.dart';
import 'package:loopin/services/realtime_player_service.dart';

void main() {
  group('AuthService mobile API contract', () {
    test('registration sends a public request without an auth header', () async {
      late http.Request captured;
      final client = MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({'registered': true, 'user': {'id': 7}}),
          201,
          headers: {'content-type': 'application/json'},
        );
      });

      await AuthService(client: client).register(
        email: 'person@example.com',
        phone: '+919876543210',
        password: 'password123',
        passwordConfirm: 'password123',
      );

      expect(captured.method, 'POST');
      expect(captured.url.path, '/api/auth/register/');
      expect(captured.headers['authorization'], isNull);
      expect(jsonDecode(captured.body), {
        'email': 'person@example.com',
        'phone_number': '+919876543210',
        'password': 'password123',
        'password_confirm': 'password123',
      });
      client.close();
    });

    test('login parses the Django JWT response and returns the user', () async {
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/auth/login/');
        expect(request.headers['authorization'], isNull);
        return http.Response(
          jsonEncode({
            'user': {
              'id': 12,
              'username': 'person',
              'email': 'vishnu@gmail.com',
              'phone_number': '+919876543210',
              'is_staff': false,
              'first_name': 'Vishnu',
            },
            'access': 'access-token',
            'refresh': 'refresh-token',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = AuthService(client: client);
      final user = await service.login(
        ' Person@Example.com ',
        'password123',
      );

      expect(user.id, 12);
      expect(user.email, 'vishnu@gmail.com');
      expect(await service.notificationName(), 'Vishnu');
      await service.logout();
      expect(await service.notificationName(), isNull);
      client.close();
    });

    test('notification name is cached from the email prefix without another request', () async {
      var requestCount = 0;
      final client = MockClient((request) async {
        requestCount++;
        return http.Response(
          jsonEncode({
            'user': {
              'id': 13,
              'username': 'vishnu',
              'email': 'vishnu@gmail.com',
              'phone_number': '',
            },
            'access': 'access-token',
            'refresh': 'refresh-token',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final service = AuthService(client: client);

      await service.login('vishnu@gmail.com', 'password123');

      expect(await service.notificationName(), 'Vishnu');
      expect(requestCount, 1);
      client.close();
    });

    test('HTML API responses become readable auth errors', () async {
      final client = MockClient((request) async => http.Response(
            '<html><body>Not found</body></html>',
            404,
            headers: {'content-type': 'text/html'},
          ));

      await expectLater(
        AuthService(client: client).login('person@example.com', 'password123'),
        throwsA(
          isA<AuthException>()
              .having((error) => error.statusCode, 'statusCode', 404)
              .having((error) => error.message, 'message', contains('unexpected response')),
        ),
      );
      client.close();
    });

    test('standalone mode is enabled by default and blocks backend requests', () async {
      var requestCount = 0;
      final client = MockClient((request) async {
        requestCount++;
        return http.Response('{}', 200);
      });

      expect(RealtimePlayerService().standaloneMode, isTrue);
      await expectLater(
        AuthService(
          client: client,
          respectStandaloneMode: true,
        ).get('/auth/me/'),
        throwsA(
          isA<AuthException>().having(
            (error) => error.message,
            'message',
            contains('Standalone mode is enabled'),
          ),
        ),
      );
      expect(requestCount, 0);
      client.close();
    });
  });
}
