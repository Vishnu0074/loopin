import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../bloc/library_bloc.dart';
import '../models/song.dart';
import '../services/audio_service.dart';
import '../theme/app_palette.dart';
import '../theme/app_theme.dart';
import '../widgets/animated_morphing_eq.dart';
import '../widgets/loopin_snackbar.dart';
import '../widgets/song_queue_menu.dart';
import 'music_player_page.dart';
import 'playlists_page.dart';

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});
  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  List<Song> get _liked => context.watch<LibraryBloc>().state.likedSongs;
  bool get _loadingLikes => context.watch<LibraryBloc>().state.loading;

  Future<void> _loadLikes() async {
    context.read<LibraryBloc>().add(const LibraryRefreshed());
  }

  Future<void> _play(Song song) async {
    try {
      await GlobalAudioService().playSong(song);
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const MusicPlayerPage()),
      );
    } catch (error) {
      if (mounted) LoopinSnackBar.show(context, error.toString());
    }
  }

  void _openPlaylists() {
    final libraryBloc = context.read<LibraryBloc>();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BlocProvider.value(
          value: libraryBloc,
          child: const PlaylistsPage(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final audio = GlobalAudioService();
    final palette = context.palette;

    return BlocBuilder<LibraryBloc, LibraryState>(
      builder: (context, libraryState) => Scaffold(
        backgroundColor: palette.background,
        body: SafeArea(
          bottom: false,
          child: RefreshIndicator(
            color: palette.accent,
            backgroundColor: palette.surfaceElevated,
            onRefresh: _loadLikes,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isDesktop = constraints.maxWidth >= 900;

                if (isDesktop) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(32, 20, 32, 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _topHeader(palette, audio),
                        const SizedBox(height: 22),
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 6,
                                child: ListView(
                                  padding: const EdgeInsets.only(right: 14),
                                  children: [
                                    _playlistsCard(palette),
                                    const SizedBox(height: 26),
                                    _likedSongsHeader(palette),
                                    const SizedBox(height: 12),
                                    _likedSongsContent(palette),
                                  ],
                                ),
                              ),
                              VerticalDivider(
                                width: 28,
                                thickness: 1,
                                color: palette.divider,
                              ),
                              Expanded(
                                flex: 5,
                                child: ListView(
                                  padding: const EdgeInsets.only(left: 14),
                                  children: [
                                    _queueHeader(palette, audio),
                                    const SizedBox(height: 12),
                                    _queueContent(palette, audio),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                }

                return ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 140),
                  children: [
                    _topHeader(palette, audio),
                    const SizedBox(height: 20),
                    _playlistsCard(palette),
                    const SizedBox(height: 26),
                    _likedSongsHeader(palette),
                    const SizedBox(height: 12),
                    _likedSongsContent(palette),
                    const SizedBox(height: 28),
                    _queueHeader(palette, audio),
                    const SizedBox(height: 12),
                    _queueContent(palette, audio),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _topHeader(AppPalette palette, GlobalAudioService audio) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Your Library',
                style: TextStyle(
                  color: palette.text,
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Playlists, liked tracks & active queue',
                style: TextStyle(
                  color: palette.muted,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        StreamBuilder<List<Song>>(
          stream: audio.queueStream,
          initialData: audio.queue,
          builder: (context, snapshot) {
            final queueCount = (snapshot.data ?? const <Song>[]).length;
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: palette.accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: palette.accent.withValues(alpha: 0.30),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.library_music_rounded,
                    size: 15,
                    color: palette.accent,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${_liked.length} liked · $queueCount queued',
                    style: TextStyle(
                      color: palette.accent,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _playlistsCard(AppPalette palette) {
    final onAccent =
        ThemeData.estimateBrightnessForColor(palette.accent) == Brightness.dark
        ? Colors.white
        : Colors.black;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _openPlaylists,
        borderRadius: BorderRadius.circular(20),
        child: Ink(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                palette.accent.withValues(alpha: 0.20),
                palette.surfaceElevated,
              ],
            ),
            border: Border.all(
              color: palette.accent.withValues(alpha: 0.32),
              width: 1.1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: palette.accent,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: palette.accent.withValues(alpha: 0.35),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Icon(
                  Icons.queue_music_rounded,
                  color: onAccent,
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Your Playlists',
                      style: TextStyle(
                        color: palette.text,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Create, reorder and build mixes from likes & recent plays.',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.muted,
                        fontSize: 12.5,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: palette.surface.withValues(alpha: 0.7),
                  border: Border.all(color: palette.divider),
                ),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  size: 18,
                  color: palette.accent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _likedSongsHeader(AppPalette palette) {
    return Row(
      children: [
        Expanded(
          child: Text(
            'Liked songs',
            style: TextStyle(
              color: palette.text,
              fontSize: 20,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          ),
        ),
        if (_liked.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: palette.accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: palette.accent.withValues(alpha: 0.28)),
            ),
            child: Text(
              '${_liked.length} tracks',
              style: TextStyle(
                color: palette.accent,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
      ],
    );
  }

  Widget _likedSongsContent(AppPalette palette) {
    if (_loadingLikes) {
      return Padding(
        padding: const EdgeInsets.all(28),
        child: Center(child: CircularProgressIndicator(color: palette.accent)),
      );
    }
    if (_liked.isEmpty) {
      return _emptyCard(
        palette: palette,
        icon: Icons.favorite_border_rounded,
        title: 'No liked songs yet',
        subtitle: 'Like a song and it will stay in your library.',
      );
    }
    return Column(
      children: _liked
          .map(
            (song) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _trackTile(
                palette: palette,
                song: song,
                active: false,
                onTap: () => _play(song),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SongQueueMenu(song: song),
                    IconButton(
                      tooltip: 'Remove from liked songs',
                      icon: Icon(Icons.favorite_rounded, color: palette.accent),
                      onPressed: () =>
                          context.read<LibraryBloc>().add(LikeToggled(song)),
                    ),
                  ],
                ),
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _queueHeader(AppPalette palette, GlobalAudioService audio) {
    return StreamBuilder<List<Song>>(
      stream: audio.queueStream,
      initialData: audio.queue,
      builder: (context, snapshot) {
        final count = (snapshot.data ?? const <Song>[]).length;
        return Row(
          children: [
            Expanded(
              child: Text(
                'Current queue',
                style: TextStyle(
                  color: palette.text,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
            ),
            if (count > 0)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: palette.surfaceElevated,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: palette.divider),
                ),
                child: Text(
                  '$count queued',
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _queueContent(AppPalette palette, GlobalAudioService audio) {
    return StreamBuilder<List<Song>>(
      stream: audio.queueStream,
      initialData: audio.queue,
      builder: (context, snapshot) {
        final songs = snapshot.data ?? const <Song>[];
        if (songs.isEmpty) {
          return _emptyCard(
            palette: palette,
            icon: Icons.queue_music_rounded,
            title: 'Your queue is empty',
            subtitle: 'Play any song to start your queue.',
          );
        }
        return StreamBuilder<int?>(
          stream: audio.currentIndexStream,
          initialData: audio.currentIndex,
          builder: (context, indexSnap) {
            final activeIndex = indexSnap.data ?? audio.currentIndex;
            return Column(
              children: songs.asMap().entries.map((entry) {
                final index = entry.key;
                final song = entry.value;
                final active = index == activeIndex;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _trackTile(
                    palette: palette,
                    song: song,
                    active: active,
                    onTap: () => audio.playAtIndex(index),
                    trailing: active
                        ? Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: AnimatedMorphingEq(color: palette.accent),
                          )
                        : Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: palette.surfaceElevated,
                              border: Border.all(color: palette.divider),
                            ),
                            child: Icon(
                              Icons.play_arrow_rounded,
                              size: 19,
                              color: palette.muted,
                            ),
                          ),
                  ),
                );
              }).toList(),
            );
          },
        );
      },
    );
  }

  Widget _trackTile({
    required AppPalette palette,
    required Song song,
    required bool active,
    required VoidCallback onTap,
    required Widget trailing,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: active
                ? palette.accent.withValues(alpha: 0.12)
                : palette.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: active
                  ? palette.accent.withValues(alpha: 0.42)
                  : palette.divider,
              width: active ? 1.2 : 1.0,
            ),
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: song.imageUrl.isNotEmpty
                    ? Image.network(
                        song.imageUrl,
                        width: 52,
                        height: 52,
                        cacheWidth: 120,
                        cacheHeight: 120,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _artworkFallback(palette),
                      )
                    : _artworkFallback(palette),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: active ? palette.accent : palette.text,
                        fontSize: 14.5,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      song.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: palette.muted, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              trailing,
            ],
          ),
        ),
      ),
    );
  }

  Widget _artworkFallback(AppPalette palette) {
    return Container(
      width: 52,
      height: 52,
      color: palette.surfaceElevated,
      child: Icon(Icons.music_note_rounded, color: palette.muted, size: 22),
    );
  }

  Widget _emptyCard({
    required AppPalette palette,
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: palette.divider),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: palette.surfaceElevated,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: palette.accent, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: palette.text,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(color: palette.muted, fontSize: 12.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
