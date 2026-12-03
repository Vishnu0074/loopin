import 'package:flutter/material.dart';
import '../models/song.dart';
import '../services/audio_service.dart';
import '../theme/app_theme.dart';
import 'loopin_snackbar.dart';

/// Shared queue actions used by song rows across Loopin.
class SongQueueMenu extends StatelessWidget {
  final Song song;
  const SongQueueMenu({super.key, required this.song});

  Future<void> _run(
    BuildContext context,
    Future<void> Function() action,
    String message,
  ) async {
    try {
      await action();
      if (context.mounted) LoopinSnackBar.show(context, message);
    } catch (error) {
      if (context.mounted) {
        LoopinSnackBar.show(context, 'Could not update queue: $error');
      }
    }
  }

  PopupMenuItem<String> _menuItem({
    required String value,
    required IconData icon,
    required String label,
  }) {
    return PopupMenuItem<String>(
      value: value,
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 17, color: AppColors.accent),
          ),
          const SizedBox(width: 12),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: 'Song actions',
    padding: EdgeInsets.zero,
    position: PopupMenuPosition.under,
    offset: const Offset(0, 6),
    color: AppColors.surfaceElevated,
    elevation: 12,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
    ),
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
    itemBuilder: (_) => [
      _menuItem(
        value: 'play',
        icon: Icons.play_arrow_rounded,
        label: 'Play now',
      ),
      _menuItem(
        value: 'next',
        icon: Icons.playlist_play_rounded,
        label: 'Play next',
      ),
      _menuItem(
        value: 'queue',
        icon: Icons.queue_music_rounded,
        label: 'Add to queue',
      ),
    ],
    child: Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: 0.06),
      ),
      child: const Icon(
        Icons.more_vert_rounded,
        size: 18,
        color: Colors.white70,
      ),
    ),
  );
}
