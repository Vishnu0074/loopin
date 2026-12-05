import 'package:flutter_test/flutter_test.dart';

import 'package:loopin/services/notification_service.dart';

void main() {
  test('reminder title can include the cached display name', () {
    expect(
      NotificationService.reminderTitleForUser('Vishnu'),
      'Loopin misses you Vishnu♡ˎˊ˗',
    );
  });

  test('reminder title variants stay short and personalized', () {
    expect(
      NotificationService.reminderTitleForUser('Vishnu', variant: 1),
      'I love when you listen, Vishnu ᴖ̈',
    );
    expect(
      NotificationService.reminderTitleForUser('Vishnu', variant: 2),
      'Your music misses you, Vishnu ᢉ𐭩',
    );
    expect(
      NotificationService.reminderTitleForUser('Vishnu', variant: 3),
      'One more song, Vishnu? .☘︎ ݁˖',
    );
  });

  test('reminder titles stay generic when no user name is cached', () {
    expect(
      NotificationService.reminderTitleForUser(null),
      'Loopin misses you ♡ˎˊ˗',
    );
    expect(
      NotificationService.reminderTitleForUser(null, variant: 1),
      'I love when you listen',
    );
  });
}
