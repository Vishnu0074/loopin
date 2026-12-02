import 'dart:math';

import '../models/song.dart';

class ComebackMessages {
  static const List<String> messages = [
    'Your headphones are feeling ignored. Fix that in one tap.',
    'Plot twist: your next favourite song is already in Loopin.',
    'Silence is overrated. Let’s put something good on.',
    'Warning: skipping music today may cause mild boredom.',
    'One track can change your whole mood — ready to test that?',
    'Your queue misses you more than it wants to admit.',
    'Take a 3-minute break. Press play on something you love.',
    'What’s a day without at least one song on repeat?',
    'Your speakers called. They said it’s way too quiet.',
    'Good music doesn’t listen to itself — tap to jump back in.',
  ];

  static String pickNext(String? previousMessage, {Set<String> exclude = const {}}) {
    final blocked = <String>{
      if (previousMessage != null) previousMessage,
      ...exclude,
    };
    final candidates = messages.where((m) => !blocked.contains(m)).toList();
    final pool = candidates.isEmpty ? messages : candidates;
    return pool[Random().nextInt(pool.length)];
  }

  static String songPrompt(Song song, int slotIndex) {
    final title = song.title.trim();
    final artist = song.artist.trim();
    final templates = [
      'Still thinking about “$title”? Tap to play it now.',
      'Your ears called — they want “$title” by $artist.',
      'One tap away: “$title” · $artist. Press play?',
      'Bet “$title” by $artist hits different right now. Tap to play.',
    ];
    return templates[slotIndex % templates.length];
  }
}
