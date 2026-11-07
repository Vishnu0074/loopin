import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../bloc/library_bloc.dart';
import 'package:just_audio/just_audio.dart';
import '../models/song.dart';
import '../services/audio_service.dart';
import '../services/monochrome_api.dart';
import '../services/playlist_service.dart';
import '../theme/app_theme.dart';
import '../widgets/loopin_snackbar.dart';
import 'music_player_page.dart';

Song _historySong(Map row) {
  final metadata = row['metadata'] is Map
      ? Map<String, dynamic>.from(row['metadata'])
      : <String, dynamic>{};
  return Song(
    id: row['song_id']?.toString() ?? '',
    title: row['title']?.toString() ?? 'Unknown track',
    artist: row['artist']?.toString() ?? 'Unknown artist',
    album: row['album']?.toString(),
    imageUrl:
        row['image_url']?.toString() ?? metadata['image_url']?.toString() ?? '',
    mediaUrl: metadata['media_url']?.toString() ?? '',
  );
}

class RecentListeningSection extends StatefulWidget {
  const RecentListeningSection({super.key});
  @override
  State<RecentListeningSection> createState() => _RecentListeningSectionState();
}

class _RecentListeningSectionState extends State<RecentListeningSection> {
  final _api = PlaylistService();
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  StreamSubscription<int?>? _trackSubscription;
  @override
  void initState() {
    super.initState();
    _load();
    _trackSubscription = GlobalAudioService().currentIndexStream.listen((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    try {
      final data = await _api.historyPage(page: 1, pageSize: 12);
      final rows = (data['items'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (mounted) setState(() => _items = rows);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _trackSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final pad = width >= 900 ? 32.0 : 20.0;
    if (_loading)
      return const SizedBox(
        height: 112,
        child: Center(child: CircularProgressIndicator()),
      );
    if (_items.isEmpty)
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: pad, vertical: 12),
        child: const Text(
          'Songs you play will show up here.',
          style: TextStyle(color: AppColors.muted),
        ),
      );
    return SizedBox(
      height: 150,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: pad),
        itemCount: _items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final song = _historySong(_items[index]);
          return SizedBox(
            width: 230,
            child: _HistorySongCard(song: song, compact: true),
          );
        },
      ),
    );
  }
}

class ListeningHistoryPage extends StatefulWidget {
  const ListeningHistoryPage({super.key});
  @override
  State<ListeningHistoryPage> createState() => _ListeningHistoryPageState();
}

class _ListeningHistoryPageState extends State<ListeningHistoryPage> {
  final _api = PlaylistService();
  final _scroll = ScrollController();
  final List<Map<String, dynamic>> _items = [];
  int _page = 1;
  bool _hasNext = true;
  bool _loading = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _loadNext();
  }

  void _onScroll() {
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 420)
      _loadNext();
  }

  Future<void> _loadNext({bool reset = false}) async {
    if (_loading || (!_hasNext && !reset)) return;
    if (reset) {
      _page = 1;
      _hasNext = true;
      _items.clear();
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _api.historyPage(page: _page, pageSize: 25);
      final rows = (data['items'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (!mounted) return;
      setState(() {
        _items.addAll(rows);
        _hasNext = data['has_next'] == true;
        _page++;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Listening history')),
    body: RefreshIndicator(
      onRefresh: () => _loadNext(reset: true),
      child: ListView.builder(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        itemCount: _items.length + (_loading || _error != null ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == _items.length) {
            if (_error != null)
              return TextButton(
                onPressed: _loadNext,
                child: Text('Could not load more. Retry'),
              );
            return const Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _HistorySongCard(song: _historySong(_items[index])),
          );
        },
      ),
    ),
  );
}

class _HistorySongCard extends StatefulWidget {
  final Song song;
  final bool compact;
  const _HistorySongCard({required this.song, this.compact = false});
  @override
  State<_HistorySongCard> createState() => _HistorySongCardState();
}

class _HistorySongCardState extends State<_HistorySongCard> {
  final _resolver = MonochromeApi();
  AudioPlayer? _preview;
  bool _previewing = false;
  bool _busy = false;

  Future<void> _startPreview() async {
    if (_previewing || _busy) return;
    setState(() => _busy = true);
    try {
      final player = AudioPlayer();
      _preview = player;
      final url = await _resolver.resolveStream(widget.song);
      if (url == null || url.isEmpty) throw Exception('Preview unavailable');
      if (!mounted || !identical(_preview, player)) {
        await player.dispose();
        return;
      }
      await player.setUrl(url);
      if (!mounted || !identical(_preview, player)) {
        await player.dispose();
        return;
      }
      if (mounted) setState(() => _previewing = true);
      unawaited(player.play());
    } catch (e) {
      if (mounted) LoopinSnackBar.show(context, e.toString());
      await _stopPreview();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stopPreview() async {
    final player = _preview;
    _preview = null;
    if (mounted) setState(() => _previewing = false);
    if (player != null) {
      await player.stop();
      await player.dispose();
    }
  }

  Future<void> _like() async {
    try {
      context.read<LibraryBloc>().add(LikeToggled(widget.song));
      if (mounted) LoopinSnackBar.show(context, 'Liked songs updated');
    } catch (e) {
      if (mounted) LoopinSnackBar.show(context, e.toString());
    }
  }

  Future<void> _addToPlaylist() async {
    try {
      final playlists = context.read<LibraryBloc>().state.playlists;
      if (!mounted) return;
      final selected = await showModalBottomSheet<dynamic>(
        context: context,
        backgroundColor: AppColors.surface,
        builder: (ctx) => SafeArea(
          child: SizedBox(
            height: 360,
            child: Column(
              children: [
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Add to playlist',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
                Expanded(
                  child: ListView(
                    children: playlists
                        .where((p) => p.owner == null || !p.isPublic)
                        .map(
                          (p) => ListTile(
                            leading: const Icon(Icons.queue_music_rounded),
                            title: Text(p.name),
                            onTap: () => Navigator.pop(ctx, p.id),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      if (!mounted || selected == null) return;
      context.read<LibraryBloc>().add(
        PlaylistSongAdded(selected as int, widget.song),
      );
      if (mounted) LoopinSnackBar.show(context, 'Added to playlist');
    } catch (e) {
      if (mounted) LoopinSnackBar.show(context, e.toString());
    }
  }

  Future<void> _play() async {
    await _stopPreview();
    await GlobalAudioService().playSong(widget.song);
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MusicPlayerPage(initialSong: widget.song),
      ),
    );
  }

  @override
  void dispose() {
    final p = _preview;
    if (p != null) unawaited(p.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    final isLiked = context.watch<LibraryBloc>().state.likedSongs.any(
      (s) => s.id == song.id,
    );

    return GestureDetector(
      onLongPressStart: (_) => _startPreview(),
      onLongPressEnd: (_) => _stopPreview(),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        decoration: BoxDecoration(
          color: _previewing ? const Color(0xFF24101A) : AppColors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: _previewing
                ? AppColors.accent
                : Colors.white.withValues(alpha: 0.08),
            width: _previewing ? 1.5 : 1,
          ),
          boxShadow: _previewing
              ? [
                  BoxShadow(
                    color: AppColors.accent.withValues(alpha: 0.25),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: _play,
            child: widget.compact
                ? _buildCompactCard(song, isLiked)
                : _buildListTile(song, isLiked),
          ),
        ),
      ),
    );
  }

  Widget _buildCompactCard(Song song, bool isLiked) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _artwork(song, size: 68),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_previewing)
                  Container(
                    margin: const EdgeInsets.only(bottom: 4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.accent.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.graphic_eq_rounded,
                          size: 10,
                          color: AppColors.accent,
                        ),
                        SizedBox(width: 3),
                        Text(
                          'PREVIEW',
                          style: TextStyle(
                            color: AppColors.accent,
                            fontSize: 8,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ],
                    ),
                  ),
                Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  song.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.muted, fontSize: 11),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    InkWell(
                      onTap: _like,
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          isLiked
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          size: 17,
                          color: isLiked ? AppColors.accent : Colors.white60,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: _addToPlaylist,
                      borderRadius: BorderRadius.circular(8),
                      child: const Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          Icons.playlist_add_rounded,
                          size: 19,
                          color: Colors.white60,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildListTile(Song song, bool isLiked) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          _artwork(song, size: 54),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  song.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
                if (_previewing) ...[
                  const SizedBox(height: 3),
                  const Text(
                    '♫ Previewing · Release to stop',
                    style: TextStyle(
                      color: AppColors.accent,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            tooltip: isLiked ? 'Liked' : 'Like',
            onPressed: _like,
            icon: Icon(
              isLiked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              color: isLiked ? AppColors.accent : Colors.white60,
              size: 21,
            ),
          ),
          IconButton(
            tooltip: 'Add to playlist',
            onPressed: _addToPlaylist,
            icon: const Icon(
              Icons.playlist_add_rounded,
              color: Colors.white60,
              size: 22,
            ),
          ),
          const SizedBox(width: 2),
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: _previewing ? AppColors.accent : AppColors.surfaceElevated,
              shape: BoxShape.circle,
            ),
            child: Icon(
              _previewing ? Icons.graphic_eq_rounded : Icons.play_arrow_rounded,
              color: _previewing ? Colors.white : AppColors.accent,
              size: 20,
            ),
          ),
        ],
      ),
    );
  }

  Widget _artwork(Song song, {required double size}) {
    return Stack(
      alignment: Alignment.center,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: song.imageUrl.isEmpty
              ? Container(
                  width: size,
                  height: size,
                  color: AppColors.surfaceElevated,
                  child: const Icon(Icons.music_note, color: AppColors.muted),
                )
              : Image.network(
                  song.imageUrl,
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                    width: size,
                    height: size,
                    color: AppColors.surfaceElevated,
                    child: const Icon(Icons.music_note, color: AppColors.muted),
                  ),
                ),
        ),
        if (_busy)
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              ),
            ),
          )
        else if (_previewing)
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.graphic_eq_rounded,
              color: Colors.white,
              size: 24,
            ),
          ),
      ],
    );
  }
}
