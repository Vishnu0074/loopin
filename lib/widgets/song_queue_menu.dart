import 'package:flutter/material.dart';
import '../models/song.dart';
import '../services/audio_service.dart';
import 'loopin_snackbar.dart';

/// Shared queue actions used by song rows across Loopin.
class SongQueueMenu extends StatelessWidget {
  final Song song;
  const SongQueueMenu({super.key, required this.song});

  Future<void> _run(BuildContext context, Future<void> Function() action, String message) async {
    try {
      await action();
      if (context.mounted) LoopinSnackBar.show(context, message);
    } catch (error) {
      if (context.mounted) LoopinSnackBar.show(context, 'Could not update queue: $error');
    }
  }

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: 'Song actions',
    icon: const Icon(Icons.more_vert_rounded, color: Colors.white70),
    onSelected: (value) {
      final audio = GlobalAudioService();
      if (value == 'play') {
        _run(context, () => audio.playSong(song), 'Playing now');
      } else if (value == 'next') {
        _run(context, () => audio.playNext(song), 'Added to play next');
      } else if (value == 'queue') {
        _run(context, () => audio.addToQueue(song), 'Added to queue');
      }
    },
    itemBuilder: (_) => const [
      PopupMenuItem(value: 'play', child: ListTile(
        dense: true, leading: Icon(Icons.play_arrow_rounded), title: Text('Play now'))),
      PopupMenuItem(value: 'next', child: ListTile(
        dense: true, leading: Icon(Icons.skip_next_rounded), title: Text('Play next'))),
      PopupMenuItem(value: 'queue', child: ListTile(
        dense: true, leading: Icon(Icons.queue_music_rounded), title: Text('Add to queue'))),
    ],
  );
}
