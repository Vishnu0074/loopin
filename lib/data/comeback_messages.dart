import 'dart:math';

class ComebackMessages {
  static const List<String> messages = [
    'Your next favourite song is waiting for you.',
    "The music hasn't stopped. Come back to Loopin.",
    'A little music can make your day better.',
    'Ready to discover something new today?',
    'Your playlist is waiting for you.',
    'Good music deserves another listen.',
  ];

  static String pickNext(String? previousMessage) {
    if (messages.length <= 1) return messages.first;
    final candidates = previousMessage == null
        ? messages
        : messages.where((m) => m != previousMessage).toList();
    final pool = candidates.isEmpty ? messages : candidates;
    return pool[Random().nextInt(pool.length)];
  }
}
