import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../models/song.dart';
import '../services/audio_service.dart';
import '../theme/app_theme.dart';

class MusicPlayerPage extends StatefulWidget {
  const MusicPlayerPage({super.key});

  @override
  State<MusicPlayerPage> createState() => _MusicPlayerPageState();
}

class _MusicPlayerPageState extends State<MusicPlayerPage> {
  final _audio = GlobalAudioService();
  AudioPlayer? _player;
  StreamSubscription<int?>? _indexSub;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final player = await _audio.player;
      if (!mounted) return;
      _player = player;
      _indexSub = _audio.currentIndexStream.listen((_) {
        if (mounted) setState(() {});
      });
      setState(() {});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unable to start player: $e')),
      );
    }
  }

  @override
  void dispose() {
    _indexSub?.cancel();
    super.dispose();
  }

  Song? get _current {
    final index = _audio.currentIndex;
    final queue = _audio.queue;
    if (index == null || index < 0 || index >= queue.length) return null;
    return queue[index];
  }

  String _duration(Duration d) {
    final minutes = d.inMinutes.toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final song = _current;
    final player = _player;

    return Scaffold(
      backgroundColor: Colors.black,
      body: StreamBuilder<SequenceState?>(
        stream: player?.sequenceStateStream,
        builder: (context, _) {
          final activeSong = _current ?? song;
          if (activeSong == null) {
            return const Center(child: Text('Nothing is playing'));
          }

          return Stack(
            fit: StackFit.expand,
            children: [
              Image.network(activeSong.imageUrl, fit: BoxFit.cover),
              BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: Container(color: Colors.black.withOpacity(.55)),
              ),
              SafeArea(
                child: Column(
                  children: [
                    Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32),
                        ),
                        const Expanded(
                          child: Text(
                            'NOW PLAYING',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 2,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: _showQueue,
                          icon: const Icon(Icons.queue_music_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 28),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 28),
                        child: Column(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(24),
                              child: Image.network(
                                activeSong.imageUrl,
                                width: double.infinity,
                                height: 330,
                                fit: BoxFit.cover,
                              ),
                            ),
                            const SizedBox(height: 26),
                            Text(
                              activeSong.title,
                              maxLines: 2,
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 25,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              activeSong.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.accent,
                                fontSize: 17,
                              ),
                            ),
                            const Spacer(),
                            StreamBuilder<Duration>(
                              stream: player?.positionStream,
                              initialData: Duration.zero,
                              builder: (context, positionSnapshot) {
                                return StreamBuilder<Duration?>(
                                  stream: player?.durationStream,
                                  builder: (context, durationSnapshot) {
                                    final position = positionSnapshot.data ?? Duration.zero;
                                    final duration = durationSnapshot.data ?? Duration.zero;
                                    final max = duration.inMilliseconds > 0
                                        ? duration.inMilliseconds.toDouble()
                                        : 1.0;
                                    final value = position.inMilliseconds
                                        .clamp(0, max.toInt())
                                        .toDouble();

                                    return Column(
                                      children: [
                                        Slider(
                                          min: 0,
                                          max: max,
                                          value: value,
                                          activeColor: AppColors.accent,
                                          inactiveColor: Colors.white24,
                                          onChanged: player == null
                                              ? null
                                              : (value) => player.seek(
                                                    Duration(milliseconds: value.toInt()),
                                                  ),
                                        ),
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Text(_duration(position), style: const TextStyle(color: Colors.white60)),
                                            Text(_duration(duration), style: const TextStyle(color: Colors.white60)),
                                          ],
                                        ),
                                      ],
                                    );
                                  },
                                );
                              },
                            ),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                IconButton(
                                  onPressed: player == null ? null : _audio.toggleShuffle,
                                  icon: Icon(
                                    Icons.shuffle_rounded,
                                    color: player?.shuffleModeEnabled == true
                                        ? AppColors.accent
                                        : Colors.white70,
                                  ),
                                ),
                                IconButton(
                                  iconSize: 38,
                                  onPressed: player == null ? null : _audio.previous,
                                  icon: const Icon(Icons.skip_previous_rounded),
                                ),
                                StreamBuilder<PlayerState>(
                                  stream: player?.playerStateStream,
                                  builder: (context, snapshot) {
                                    final playing = snapshot.data?.playing ?? false;
                                    return IconButton(
                                      iconSize: 72,
                                      onPressed: player == null
                                          ? null
                                          : () => playing ? player.pause() : player.play(),
                                      icon: Icon(
                                        playing
                                            ? Icons.pause_circle_filled_rounded
                                            : Icons.play_circle_fill_rounded,
                                        color: AppColors.accent,
                                      ),
                                    );
                                  },
                                ),
                                IconButton(
                                  iconSize: 38,
                                  onPressed: player == null ? null : _audio.next,
                                  icon: const Icon(Icons.skip_next_rounded),
                                ),
                                IconButton(
                                  onPressed: player == null ? null : _audio.toggleRepeat,
                                  icon: Icon(
                                    Icons.repeat_rounded,
                                    color: player?.loopMode == LoopMode.one
                                        ? AppColors.accent
                                        : Colors.white70,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 22),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showQueue() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      isScrollControlled: true,
      builder: (_) => const _QueueSheet(),
    );
  }
}

class _QueueSheet extends StatelessWidget {
  const _QueueSheet();

  @override
  Widget build(BuildContext context) {
    final audio = GlobalAudioService();

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * .65,
        child: Column(
          children: [
            const SizedBox(height: 12),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            const Padding(
              padding: EdgeInsets.all(20),
              child: Row(
                children: [
                  Text(
                    'Up next',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            Expanded(
              child: StreamBuilder<List<Song>>(
                stream: audio.queueStream,
                initialData: audio.queue,
                builder: (context, snapshot) {
                  final songs = snapshot.data ?? const <Song>[];
                  if (songs.isEmpty) {
                    return const Center(
                      child: Text('Your queue is empty', style: TextStyle(color: AppColors.muted)),
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: songs.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 4),
                    itemBuilder: (_, index) {
                      final song = songs[index];
                      final active = index == audio.currentIndex;
                      return ListTile(
                        selected: active,
                        selectedTileColor: AppColors.surfaceElevated,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        leading: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.network(
                            song.imageUrl,
                            width: 48,
                            height: 48,
                            fit: BoxFit.cover,
                          ),
                        ),
                        title: Text(
                          song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: active ? AppColors.accent : Colors.white,
                            fontWeight: active ? FontWeight.w700 : FontWeight.w400,
                          ),
                        ),
                        subtitle: Text(
                          song.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: active
                            ? const Icon(Icons.graphic_eq_rounded, color: AppColors.accent)
                            : null,
                        onTap: () async {
                          final player = await audio.player;
                          await player.seek(Duration.zero, index: index);
                          await player.play();
                          if (context.mounted) Navigator.pop(context);
                        },
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
