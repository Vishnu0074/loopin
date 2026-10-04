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

    return StreamBuilder<List<dynamic>>(
      stream: _combine(audio),
      builder: (context, snapshot) {
        final index = audio.currentIndex;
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
                    StreamBuilder<PlayerState>(
                      stream: audio.player.then((p) => p.playerStateStream).asStream().asyncExpand((s) => s),
                      builder: (context, state) {
                        final playing = state.data?.playing ?? false;
                        return IconButton(
                          onPressed: () async {
                            final player = await audio.player;
                            if (playing) {
                              await player.pause();
                            } else {
                              await player.play();
                            }
                          },
                          icon: Icon(
                            playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            color: AppColors.accent,
                          ),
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

  Stream<List<dynamic>> _combine(GlobalAudioService audio) async* {
    yield [audio.queue, audio.currentIndex];
    await for (final _ in audio.queueStream) {
      yield [audio.queue, audio.currentIndex];
    }
  }
}
