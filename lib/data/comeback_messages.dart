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
    'Your brain has 100 tabs open. Close 99 and press play.',
    'Main character energy starts with the right soundtrack.',
    'Breaking news: your playlist has been waiting all day.',
    'Still scrolling? Your next obsession is one song away.',
    'A bad day hates to see a good playlist coming.',
    'If life had background music, what would be playing right now?',
    'Your commute, chore, or chill session just asked for backup.',
    'Fact: songs sound 10x better when you actually press play.',
    'Somewhere out there, a chorus is waiting for you to sing along.',
    'Less noise, more melody. Come hang out on Loopin.',
    'Your favourite track hasn’t been replayed enough today.',
    'Pause the chaos. Unpause your music.',
    'Remember that song you couldn’t stop replaying? Let’s find another.',
    'No pressure, just 3 minutes of pure good vibes waiting inside.',
    'Your headphones are literally right there. Just saying.',
    'One play button. Zero regrets.',
    'Mood check: could a great song fix the last hour?',
    'Loopin is warmed up and ready whenever you are.',
    'Don’t leave your queue on read.',
    'Today’s forecast: 100% chance of a great track if you tap.',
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
