import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/player_bloc.dart';
import '../models/song.dart';
import '../theme/app_theme.dart';
import 'lyrics_page.dart';
import 'music_player_page.dart';

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  String _fmt(Duration d) =>
      '${d.inMinutes.toString().padLeft(2, '0')}:${d.inSeconds.remainder(60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<PlayerBloc, PlayerState>(
      builder: (context, state) {
        final song = state.currentSong;
        if (song == null) return const SizedBox.shrink();

        return LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth >= 800;
            if (isDesktop) {
              return _buildDesktopPlayerBar(context, state, song);
            }
            return _buildMobileMiniPlayer(context, state, song);
          },
        );
      },
    );
  }

  Widget _buildDesktopPlayerBar(
    BuildContext context,
    PlayerState state,
    Song song,
  ) {
    final playerBloc = context.read<PlayerBloc>();
    final maxMs = state.duration.inMilliseconds > 0
        ? state.duration.inMilliseconds.toDouble()
        : 1.0;
    final valMs = state.position.inMilliseconds
        .clamp(0, maxMs.toInt())
        .toDouble();

    return Container(
      height: 78,
      decoration: const BoxDecoration(
        color: AppColors.surfaceElevated,
        border: Border(top: BorderSide(color: Colors.white10, width: 1)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        children: [
          // Left: Artwork, song info, quick tap to open player
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const MusicPlayerPage()),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(
                      song.imageUrl,
                      width: 50,
                      height: 50,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        width: 50,
                        height: 50,
                        color: AppColors.surface,
                        child: const Icon(
                          Icons.music_note_rounded,
                          color: AppColors.muted,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 180),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          song.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(width: 16),

          // Center: Playback Controls & Progress Bar
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 580),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // Controls Row
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          iconSize: 22,
                          tooltip: 'Previous',
                          onPressed: () =>
                              playerBloc.add(const PlayerPreviousRequested()),
                          icon: const Icon(Icons.skip_previous_rounded),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          width: 36,
                          height: 36,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppColors.accent,
                          ),
                          child: IconButton(
                            padding: EdgeInsets.zero,
                            tooltip: state.isPlaying ? 'Pause' : 'Play',
                            onPressed: () =>
                                playerBloc.add(const PlayerToggleRequested()),
                            icon: Icon(
                              state.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              color: Colors.white,
                              size: 22,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton(
                          iconSize: 22,
                          tooltip: 'Next',
                          onPressed: () =>
                              playerBloc.add(const PlayerNextRequested()),
                          icon: const Icon(Icons.skip_next_rounded),
                        ),
                      ],
                    ),

                    // Progress Slider Row
                    Row(
                      children: [
                        Text(
                          _fmt(state.position),
                          style: const TextStyle(
                            fontSize: 10,
                            color: AppColors.muted,
                          ),
                        ),
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 2.5,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 4.5,
                              ),
                              overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 10,
                              ),
                            ),
                            child: Slider(
                              min: 0,
                              max: maxMs,
                              value: valMs,
                              activeColor: AppColors.accent,
                              inactiveColor: Colors.white12,
                              onChanged: (v) => playerBloc.add(
                                PlayerSeekRequested(
                                  Duration(milliseconds: v.toInt()),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Text(
                          _fmt(state.duration),
                          style: const TextStyle(
                            fontSize: 10,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),

          const SizedBox(width: 16),

          // Right: Shortcuts (Lyrics, Queue, Volume slider)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                iconSize: 20,
                tooltip: 'Lyrics',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => LyricsPage(song: song)),
                ),
                icon: const Icon(Icons.lyrics_outlined, color: Colors.white70),
              ),
              IconButton(
                iconSize: 20,
                tooltip: 'Now Playing & Queue',
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const MusicPlayerPage()),
                ),
                icon: const Icon(
                  Icons.queue_music_rounded,
                  color: Colors.white70,
                ),
              ),
              const SizedBox(width: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    iconSize: 18,
                    tooltip: state.volume > 0 ? 'Mute' : 'Unmute',
                    onPressed: () => playerBloc.add(
                      PlayerVolumeSetRequested(state.volume > 0 ? 0.0 : 1.0),
                    ),
                    icon: Icon(
                      state.volume == 0
                          ? Icons.volume_off_rounded
                          : (state.volume < 0.5
                                ? Icons.volume_down_rounded
                                : Icons.volume_up_rounded),
                      color: Colors.white70,
                    ),
                  ),
                  SizedBox(
                    width: 80,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2.5,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 4,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 8,
                        ),
                      ),
                      child: Slider(
                        min: 0,
                        max: 1,
                        value: state.volume.clamp(0.0, 1.0),
                        activeColor: Colors.white70,
                        inactiveColor: Colors.white12,
                        onChanged: (v) =>
                            playerBloc.add(PlayerVolumeSetRequested(v)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMobileMiniPlayer(
    BuildContext context,
    PlayerState state,
    Song song,
  ) {
    final playerBloc = context.read<PlayerBloc>();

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
                      child: const Icon(
                        Icons.music_note_rounded,
                        color: AppColors.muted,
                      ),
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
                IconButton(
                  tooltip: state.isPlaying ? 'Pause' : 'Play',
                  onPressed: () =>
                      playerBloc.add(const PlayerToggleRequested()),
                  icon: Icon(
                    state.isPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    color: AppColors.accent,
                  ),
                ),
                IconButton(
                  onPressed: () => playerBloc.add(const PlayerNextRequested()),
                  icon: const Icon(Icons.skip_next_rounded),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
