import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/player_bloc.dart';
import '../models/song.dart';
import '../services/audio_output_service.dart';
import '../services/audio_service.dart';
import '../services/playlist_service.dart';
import '../services/recommendation_service.dart';
import '../theme/app_theme.dart';
import '../widgets/loopin_snackbar.dart';
import 'lyrics_page.dart';
import 'playlists_page.dart';

class MusicPlayerPage extends StatefulWidget {
  final Song? initialSong;
  const MusicPlayerPage({super.key, this.initialSong});

  @override
  State<MusicPlayerPage> createState() => _MusicPlayerPageState();
}

class _MusicPlayerPageState extends State<MusicPlayerPage> {
  final _audio = GlobalAudioService();
  final _audioOutput = AudioOutputService();
  final _recommendations = RecommendationService();

  int? _selectedOutputId;
  Set<String> _likedIds = {};
  final Set<String> _dislikedIds = {};

  @override
  void initState() {
    super.initState();
    _loadLikedIds();
  }

  Future<void> _loadLikedIds() async {
    final ids = await _recommendations.loadLikedIds();
    if (mounted) setState(() => _likedIds = ids);
  }

  String _duration(Duration value) {
    final m = value.inMinutes.toString().padLeft(2, '0');
    final s = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<PlayerBloc, PlayerState>(
      builder: (context, state) {
        final song = state.currentSong ?? widget.initialSong;
        if (song == null) {
          return const Scaffold(
            backgroundColor: AppColors.background,
            body: Center(child: Text('Nothing is playing')),
          );
        }

        return Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            fit: StackFit.expand,
            children: [
              _background(song),
              SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isDesktop = constraints.maxWidth >= 900;
                    if (isDesktop) {
                      return Column(
                        children: [
                          _header(),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                40,
                                10,
                                40,
                                30,
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  // Left: Controls & Artwork
                                  Expanded(
                                    flex: 5,
                                    child: Center(
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 440,
                                        ),
                                        child: SingleChildScrollView(
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              _artwork(song),
                                              const SizedBox(height: 20),
                                              _metadata(song),
                                              const SizedBox(height: 16),
                                              _progress(state),
                                              const SizedBox(height: 8),
                                              _mainControls(state),
                                              const SizedBox(height: 14),
                                              _secondaryActions(song),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 40),
                                  // Right: Desktop Queue Panel
                                  Expanded(
                                    flex: 5,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: Colors.black.withValues(
                                          alpha: 0.35,
                                        ),
                                        borderRadius: BorderRadius.circular(24),
                                        border: Border.all(
                                          color: Colors.white10,
                                        ),
                                      ),
                                      padding: const EdgeInsets.all(20),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              const Icon(
                                                Icons.queue_music_rounded,
                                                color: AppColors.accent,
                                                size: 20,
                                              ),
                                              const SizedBox(width: 8),
                                              const Text(
                                                'UPCOMING QUEUE',
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w800,
                                                  letterSpacing: 1.5,
                                                ),
                                              ),
                                              const Spacer(),
                                              Text(
                                                '${state.queue.length} songs',
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                  color: AppColors.muted,
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 12),
                                          const Divider(
                                            height: 1,
                                            color: Colors.white10,
                                          ),
                                          const SizedBox(height: 12),
                                          Expanded(
                                            child: _desktopQueueList(state),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      );
                    }

                    return Column(
                      children: [
                        _header(),
                        Expanded(
                          child: SingleChildScrollView(
                            physics: const BouncingScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(22, 12, 22, 30),
                            child: Column(
                              children: [
                                const SizedBox(height: 8),
                                _artwork(song),
                                const SizedBox(height: 24),
                                _metadata(song),
                                const SizedBox(height: 20),
                                _progress(state),
                                const SizedBox(height: 8),
                                _mainControls(state),
                                const SizedBox(height: 20),
                                _secondaryActions(song),
                                const SizedBox(height: 26),
                                _upNext(state),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _background(Song song) => Stack(
    fit: StackFit.expand,
    children: [
      Image.network(
        song.imageUrl,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.high,
      ),
      BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 45, sigmaY: 45),
        child: Container(color: Colors.black.withValues(alpha: .76)),
      ),
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.black.withValues(alpha: .15),
              Colors.black.withValues(alpha: .48),
              Colors.black.withValues(alpha: .97),
            ],
          ),
        ),
      ),
    ],
  );

  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
    child: Row(
      children: [
        IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 31),
        ),
        const Expanded(
          child: Column(
            children: [
              Text(
                'LOOPIN',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 3,
                ),
              ),
              SizedBox(height: 3),
              Text(
                'NOW PLAYING',
                style: TextStyle(
                  fontSize: 9,
                  color: Colors.white54,
                  letterSpacing: 1.8,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          onPressed: _showQueue,
          icon: const Icon(Icons.queue_music_rounded),
        ),
      ],
    ),
  );

  Widget _artwork(Song song) => Hero(
    tag: 'player-art-${song.id}',
    child: Container(
      constraints: const BoxConstraints(maxWidth: 390),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .5),
            blurRadius: 42,
            offset: const Offset(0, 18),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: AspectRatio(
          aspectRatio: 1,
          child: Image.network(
            song.imageUrl,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.high,
            errorBuilder: (_, __, ___) => const ColoredBox(
              color: AppColors.surfaceElevated,
              child: Icon(Icons.music_note_rounded, size: 80),
            ),
          ),
        ),
      ),
    ),
  );

  Widget _metadata(Song song) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              song.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 25,
                height: 1.12,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              song.artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.accent,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            if ((song.album ?? '').isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                song.album!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
      IconButton(
        onPressed: _showSongActions,
        icon: const Icon(Icons.more_horiz_rounded),
      ),
    ],
  );

  Widget _progress(PlayerState state) {
    final playerBloc = context.read<PlayerBloc>();
    final maxMs = state.duration.inMilliseconds > 0
        ? state.duration.inMilliseconds.toDouble()
        : 1.0;
    final value = state.position.inMilliseconds
        .clamp(0, maxMs.toInt())
        .toDouble();

    return Column(
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 3,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
          ),
          child: Slider(
            min: 0,
            max: maxMs,
            value: value,
            activeColor: AppColors.accent,
            inactiveColor: Colors.white24,
            onChanged: (v) => playerBloc.add(
              PlayerSeekRequested(Duration(milliseconds: v.toInt())),
            ),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              _duration(state.position),
              style: const TextStyle(color: Colors.white54, fontSize: 11),
            ),
            Text(
              _duration(state.duration),
              style: const TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ],
        ),
      ],
    );
  }

  Widget _mainControls(PlayerState state) {
    final playerBloc = context.read<PlayerBloc>();

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        IconButton(
          onPressed: _audio.toggleShuffle,
          icon: const Icon(Icons.shuffle_rounded, color: Colors.white70),
        ),
        IconButton(
          iconSize: 38,
          onPressed: () => playerBloc.add(const PlayerPreviousRequested()),
          icon: const Icon(Icons.skip_previous_rounded),
        ),
        GestureDetector(
          onTap: () => playerBloc.add(const PlayerToggleRequested()),
          child: Container(
            width: 74,
            height: 74,
            decoration: const BoxDecoration(
              color: AppColors.accent,
              shape: BoxShape.circle,
            ),
            child: Icon(
              state.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
              color: Colors.white,
              size: 40,
            ),
          ),
        ),
        IconButton(
          iconSize: 38,
          onPressed: () => playerBloc.add(const PlayerNextRequested()),
          icon: const Icon(Icons.skip_next_rounded),
        ),
        IconButton(
          onPressed: _audio.toggleRepeat,
          icon: const Icon(Icons.repeat_rounded, color: Colors.white70),
        ),
      ],
    );
  }

  Widget _secondaryActions(Song song) => Row(
    children: [
      _actionTile(
        _likedIds.contains(song.id)
            ? Icons.favorite_rounded
            : Icons.favorite_border_rounded,
        _likedIds.contains(song.id) ? 'Liked' : 'Like',
        () async {
          final liked = !_likedIds.contains(song.id);
          _recommendations.setLikeLocally(song.id, liked);
          if (mounted) {
            setState(() {
              if (liked) {
                _likedIds.add(song.id);
                _dislikedIds.remove(song.id);
              } else {
                _likedIds.remove(song.id);
              }
            });
            LoopinSnackBar.show(
              context,
              liked ? 'Saved to liked songs.' : 'Removed from liked songs.',
              type: LoopinSnackBarType.success,
            );
          }
          try {
            await _recommendations.syncLike(song, liked);
          } catch (error) {
            _recommendations.setLikeLocally(song.id, !liked);
            if (mounted) {
              setState(() {
                if (liked) {
                  _likedIds.remove(song.id);
                } else {
                  _likedIds.add(song.id);
                }
              });
              LoopinSnackBar.show(
                context,
                'Could not sync like: $error',
                type: LoopinSnackBarType.error,
              );
            }
          }
        },
      ),
      const SizedBox(width: 10),
      _actionTile(
        _dislikedIds.contains(song.id)
            ? Icons.thumb_down_rounded
            : Icons.thumb_down_off_alt_rounded,
        _dislikedIds.contains(song.id) ? 'Disliked' : 'Dislike',
        () async {
          try {
            await _recommendations.recordDislike(song);
            if (mounted) {
              setState(() {
                _dislikedIds.add(song.id);
                _likedIds.remove(song.id);
              });
              LoopinSnackBar.show(context, 'We will recommend less like this.');
            }
          } catch (error) {
            if (mounted) LoopinSnackBar.show(context, error.toString());
          }
        },
      ),
      const SizedBox(width: 10),
      _actionTile(
        Icons.playlist_add_rounded,
        'Playlist',
        () => _showPlaylistPicker(song),
      ),
      const SizedBox(width: 10),
      _actionTile(Icons.speaker_group_rounded, 'Audio', _showAudioOutputPicker),
      const SizedBox(width: 10),
      _actionTile(Icons.lyrics_outlined, 'Lyrics', () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => LyricsPage(song: song)),
        );
      }),
    ],
  );

  Widget _actionTile(IconData icon, String label, [VoidCallback? onTap]) =>
      Expanded(
        child: Material(
          color: Colors.white.withValues(alpha: .08),
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            onTap:
                onTap ??
                () => LoopinSnackBar.show(
                  context,
                  '$label is coming next in Loopin.',
                ),
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Column(
                children: [
                  Icon(icon, size: 19, color: Colors.white70),
                  const SizedBox(height: 5),
                  Text(
                    label,
                    style: const TextStyle(fontSize: 10, color: Colors.white60),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _upNext(PlayerState state) {
    final queue = state.queue;
    final currentSong = state.currentSong;
    final index = currentSong != null
        ? queue.indexWhere((s) => s.id == currentSong.id)
        : -1;
    final next = index >= 0 && index + 1 < queue.length
        ? queue.skip(index + 1).take(3).toList()
        : <Song>[];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 15, 10, 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: .3),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: .08)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'UP NEXT',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.8,
                  ),
                ),
              ),
              TextButton(onPressed: _showQueue, child: const Text('See all')),
            ],
          ),
          if (next.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(0, 8, 0, 14),
              child: Row(
                children: [
                  Icon(
                    Icons.auto_awesome_rounded,
                    size: 18,
                    color: Colors.white54,
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Building your next songs…',
                      style: TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                  ),
                ],
              ),
            )
          else
            ...next.asMap().entries.map(
              (entry) => _nextTile(entry.key + 1, entry.value),
            ),
        ],
      ),
    );
  }

  Widget _nextTile(int number, Song song) => Material(
    type: MaterialType.transparency,
    child: ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: Image.network(
          song.imageUrl,
          width: 42,
          height: 42,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, __, ___) => const SizedBox(
            width: 42,
            height: 42,
            child: ColoredBox(
              color: AppColors.surfaceElevated,
              child: Icon(Icons.music_note_rounded),
            ),
          ),
        ),
      ),
      title: Text(
        song.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
      ),
      subtitle: Text(
        song.artist,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Colors.white54, fontSize: 11),
      ),
      trailing: Text(
        number.toString().padLeft(2, '0'),
        style: const TextStyle(color: Colors.white24, fontSize: 11),
      ),
      onTap: () async {
        final index = _audio.queue.indexOf(song);
        if (index < 0) return;
        await _audio.playAtIndex(index);
      },
    ),
  );

  Widget _desktopQueueList(PlayerState state) {
    final queue = state.queue;
    final currentSong = state.currentSong;

    if (queue.isEmpty) {
      return const Center(
        child: Text(
          'Your queue is empty',
          style: TextStyle(color: AppColors.muted),
        ),
      );
    }

    return ListView.builder(
      itemCount: queue.length,
      itemBuilder: (context, index) {
        final song = queue[index];
        final isCurrent = song.id == currentSong?.id;

        return Material(
          type: MaterialType.transparency,
          child: ListTile(
            dense: true,
            selected: isCurrent,
            selectedTileColor: AppColors.surfaceElevated,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.network(
                song.imageUrl,
                width: 40,
                height: 40,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox(
                  width: 40,
                  height: 40,
                  child: ColoredBox(
                    color: AppColors.surfaceElevated,
                    child: Icon(Icons.music_note_rounded, size: 20),
                  ),
                ),
              ),
            ),
            title: Text(
              song.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
                color: isCurrent ? AppColors.accent : Colors.white,
              ),
            ),
            subtitle: Text(
              song.artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: AppColors.muted),
            ),
            trailing: isCurrent
                ? const Icon(
                    Icons.graphic_eq_rounded,
                    color: AppColors.accent,
                    size: 18,
                  )
                : Text(
                    (index + 1).toString().padLeft(2, '0'),
                    style: const TextStyle(color: Colors.white24, fontSize: 11),
                  ),
            onTap: () async {
              await _audio.playAtIndex(index);
            },
          ),
        );
      },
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

  Future<void> _showPlaylistPicker(Song song) async {
    final api = PlaylistService();
    try {
      final playlists = await api.list();
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: AppColors.surface,
        builder: (sheetContext) => SafeArea(
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Padding(
                  padding: EdgeInsets.all(18),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Add to playlist',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                if (playlists.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(18),
                    child: Text('No playlists yet. Create one from Library.'),
                  ),
                ...playlists.map(
                  (playlist) => ListTile(
                    leading: const Icon(Icons.queue_music_rounded),
                    title: Text(playlist.name),
                    subtitle: Text('${playlist.songCount} songs'),
                    onTap: () async {
                      try {
                        await api.addSong(playlist.id, song);
                        if (sheetContext.mounted) Navigator.pop(sheetContext);
                        if (mounted) {
                          LoopinSnackBar.show(
                            context,
                            'Added to ${playlist.name}',
                          );
                        }
                      } catch (e) {
                        if (mounted) LoopinSnackBar.show(context, e.toString());
                      }
                    },
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.add_rounded),
                  title: const Text('Create new playlist'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const PlaylistsPage()),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) LoopinSnackBar.show(context, e.toString());
    }
  }

  Future<void> _showAudioOutputPicker() async {
    final outputs = await _audioOutput.availableOutputs();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      isScrollControlled: false,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (outputs.isNotEmpty) ...[
                const Text(
                  'LOOPIN OUTPUT',
                  style: TextStyle(
                    color: AppColors.muted,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.3,
                  ),
                ),
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.settings_input_component_rounded,
                    color: Colors.white70,
                  ),
                  title: const Text('System default'),
                  subtitle: const Text(
                    'Follow Android’s normal media route',
                    style: TextStyle(color: AppColors.muted, fontSize: 11),
                  ),
                  trailing: _selectedOutputId == null
                      ? const Icon(
                          Icons.check_circle_rounded,
                          color: AppColors.accent,
                        )
                      : const Icon(
                          Icons.circle_outlined,
                          color: Colors.white38,
                        ),
                  onTap: () async {
                    final applied = await _audioOutput.selectOutput(null);
                    if (!mounted) return;
                    if (applied) {
                      setState(() => _selectedOutputId = null);
                      if (sheetContext.mounted) Navigator.pop(sheetContext);
                    } else {
                      LoopinSnackBar.show(
                        context,
                        'Could not reset Loopin audio routing.',
                      );
                    }
                  },
                ),
                ...outputs.map((device) {
                  final id = (device['id'] as num).toInt();
                  final bluetooth = device['isBluetooth'] == true;
                  final selected = _selectedOutputId == id;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      bluetooth
                          ? Icons.bluetooth_rounded
                          : Icons.speaker_rounded,
                      color: bluetooth ? AppColors.accent : Colors.white70,
                    ),
                    title: Text(
                      device['name']?.toString() ??
                          (bluetooth ? 'Bluetooth device' : 'Phone speaker'),
                    ),
                    subtitle: Text(
                      device['type']?.toString() ?? 'Audio output',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 11,
                      ),
                    ),
                    trailing: selected
                        ? const Icon(
                            Icons.check_circle_rounded,
                            color: AppColors.accent,
                          )
                        : const Icon(
                            Icons.circle_outlined,
                            color: Colors.white38,
                          ),
                    onTap: () async {
                      final applied = await _audioOutput.selectOutput(id);
                      if (!mounted) return;
                      if (applied) {
                        setState(() => _selectedOutputId = id);
                        if (sheetContext.mounted) Navigator.pop(sheetContext);
                        LoopinSnackBar.show(
                          context,
                          'Loopin output preference updated.',
                        );
                      } else {
                        LoopinSnackBar.show(
                          context,
                          'Could not apply this audio output. Make sure the device is connected.',
                        );
                      }
                    },
                  );
                }),
              ] else
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'Per-app audio output selection is currently available on Android only.',
                    style: TextStyle(color: AppColors.muted, fontSize: 12),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSongActions() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (sheetContext) => SafeArea(
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.queue_music_rounded),
                title: const Text('Open queue'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _showQueue();
                },
              ),
              ListTile(
                leading: const Icon(Icons.share_outlined),
                title: const Text('Share'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  LoopinSnackBar.show(
                    context,
                    'Sharing is coming next in Loopin.',
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QueueSheet extends StatelessWidget {
  const _QueueSheet();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<PlayerBloc, PlayerState>(
      builder: (context, state) {
        final songs = state.queue;
        final currentSong = state.currentSong;

        return SafeArea(
          child: SizedBox(
            height: MediaQuery.of(context).size.height * .72,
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
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Up next',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Text(
                        '${songs.isNotEmpty ? songs.length - 1 : 0} tracks',
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: songs.isEmpty
                      ? const Center(
                          child: Text(
                            'Your queue is empty',
                            style: TextStyle(color: AppColors.muted),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          itemCount: songs.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 2),
                          itemBuilder: (_, index) {
                            final song = songs[index];
                            final active = song.id == currentSong?.id;

                            return Material(
                              type: MaterialType.transparency,
                              child: ListTile(
                                selected: active,
                                selectedTileColor: AppColors.surfaceElevated,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                leading: ClipRRect(
                                  borderRadius: BorderRadius.circular(9),
                                  child: Image.network(
                                    song.imageUrl,
                                    width: 50,
                                    height: 50,
                                    fit: BoxFit.cover,
                                    filterQuality: FilterQuality.high,
                                    errorBuilder: (_, __, ___) =>
                                        const SizedBox(
                                          width: 50,
                                          height: 50,
                                          child: ColoredBox(
                                            color: AppColors.surfaceElevated,
                                            child: Icon(
                                              Icons.music_note_rounded,
                                            ),
                                          ),
                                        ),
                                  ),
                                ),
                                title: Text(
                                  song.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: active
                                        ? AppColors.accent
                                        : Colors.white,
                                    fontWeight: active
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                                subtitle: Text(
                                  active
                                      ? 'Playing now • ${song.artist}'
                                      : song.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: active
                                    ? const Icon(
                                        Icons.graphic_eq_rounded,
                                        color: AppColors.accent,
                                      )
                                    : Text(
                                        (index + 1).toString(),
                                        style: const TextStyle(
                                          color: Colors.white24,
                                        ),
                                      ),
                                onTap: () async {
                                  await GlobalAudioService().playAtIndex(index);
                                  if (context.mounted) Navigator.pop(context);
                                },
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
