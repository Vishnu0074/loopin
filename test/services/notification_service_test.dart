import 'package:flutter_test/flutter_test.dart';

import 'package:loopin/models/auth_user.dart';
import 'package:loopin/services/notification_service.dart';

void main() {
  test('reminder title uses the profile first name when available', () {
    final user = AuthUser(
      id: 1,
      username: 'vishnu',
      email: 'account@example.com',
      phoneNumber: '',
      firstName: 'Vishnu',
    );

    expect(
      NotificationService.reminderTitleForUser(user),
      'Loopin misses you Vishnu♡ˎˊ˗',
    );
  });

  test('reminder title falls back to a capitalized email prefix', () {
    final user = AuthUser(
      id: 1,
      username: 'vishnu',
      email: 'vishnu@gmail.com',
      phoneNumber: '',
    );

    expect(
      NotificationService.reminderTitleForUser(user),
      'Loopin misses you Vishnu♡ˎˊ˗',
    );
  });

  test('reminder title stays generic when no user identity is available', () {
    expect(
      NotificationService.reminderTitleForUser(null),
      'Loopin misses you ♡ˎˊ˗',
    );
  });
}
