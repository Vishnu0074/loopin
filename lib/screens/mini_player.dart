import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../services/audio_service.dart';
import '../theme/app_theme.dart';
import 'music_player_page.dart';

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final audio = GlobalAudioService();

    return StreamBuilder<int?>(
      stream: audio.currentIndexStream,
      initialData: audio.currentIndex,
      builder: (context, indexSnapshot) {
        final index = indexSnapshot.data;
        final queue = audio.queue;

        if (index == null || index < 0 || index >= queue.length) {
          return const SizedBox.shrink();
        }

        final song = queue[index];

        return Material(
          color: AppColors.surfaceElevated,
          child: InkWell(
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const MusicPlayerPage()),
            ),
            child: SizedBox(
              height: 68,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.network(
                        song.imageUrl,
                        width: 48,
                        height: 48,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          width: 48,
                          height: 48,
                          color: AppColors.surface,
                          child: const Icon(Icons.music_note_rounded, color: AppColors.muted),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    FutureBuilder(
                      future: audio.player,
                      builder: (context, playerSnapshot) {
                        final player = playerSnapshot.data;
                        if (player == null) {
                          return const SizedBox(
                            width: 48,
                            height: 48,
                            child: Center(
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                            ),
                          );
                        }

                        return StreamBuilder<PlayerState>(
                          stream: player.playerStateStream,
                          initialData: player.playerState,
                          builder: (context, state) {
                            final playing = state.data?.playing ?? false;
                            return IconButton(
                              tooltip: playing ? 'Pause' : 'Play',
                              onPressed: () async {
                                if (playing) {
                                  await player.pause();
                                } else {
                                  await player.play();
                                }
                              },
                              icon: Icon(
                                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                color: AppColors.accent,
                              ),
                            );
                          },
                        );
                      },
                    ),
                    IconButton(
                      onPressed: audio.next,
                      icon: const Icon(Icons.skip_next_rounded),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
