import 'package:flutter/material.dart';
import '../models/song.dart';
import '../services/audio_service.dart';
import '../services/monochrome_api.dart';
import '../services/service_config_service.dart';
import '../services/track_normalizer.dart';
import '../theme/app_theme.dart';
import 'music_player_page.dart';

class CategoryGridPage extends StatefulWidget {
  final String title;
  final String query;
  final String? subtitle;
  final String? bannerImageUrl;

  const CategoryGridPage({
    super.key,
    required this.title,
    required this.query,
    this.subtitle,
    this.bannerImageUrl,
  });

  @override
  State<CategoryGridPage> createState() => _CategoryGridPageState();
}

class _CategoryGridPageState extends State<CategoryGridPage> {
  final _api = MonochromeApi();
  final _audio = GlobalAudioService();
  final _services = ServiceConfigService();
  final _scrollController = ScrollController();
  final _searchController = TextEditingController();

  List<Song> _songs = const [];
  List<Song> _filteredSongs = const [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  int _currentPage = 1;
  String? _error;
  String? _playingSongId;
  String? _openingSongId;

  @override
  void initState() {
    super.initState();
    _loadInitial();
    _scrollController.addListener(_onScroll);
    _searchController.addListener(_onFilterChanged);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.extentAfter < 350 &&
        !_loading &&
        !_loadingMore &&
        _hasMore) {
      _loadMore();
    }
  }

  void _onFilterChanged() {
    final query = _searchController.text.trim().toLowerCase();
    if (query.isEmpty) {
      setState(() {
        _filteredSongs = _songs;
      });
      return;
    }

    setState(() {
      _filteredSongs = _songs.where((song) {
        final title = song.title.toLowerCase();
        final artist = song.artist.toLowerCase();
        final album = (song.album ?? '').toLowerCase();
        return title.contains(query) ||
            artist.contains(query) ||
            album.contains(query);
      }).toList();
    });
  }

  Future<void> _loadInitial() async {
    setState(() {
      _loading = true;
      _error = null;
      _currentPage = 1;
    });

    if (!await _services.enabled('search')) {
      final msg = await _services.message('search');
      if (mounted) {
        setState(() {
          _loading = false;
          _error = msg;
        });
      }
      return;
    }

    try {
      final results = await _api.searchPage(widget.query, page: 1, limit: 30);
      final deduplicated = _deduplicate(results);
      if (mounted) {
        setState(() {
          _songs = deduplicated;
          _filteredSongs = deduplicated;
          _loading = false;
          _hasMore = results.length >= 20;
          _currentPage = 1;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Failed to load category tracks. Please try again.';
        });
      }
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);

    try {
      final nextPage = _currentPage + 1;
      final results = await _api.searchPage(
        widget.query,
        page: nextPage,
        limit: 30,
      );
      if (results.isEmpty) {
        if (mounted) setState(() => _hasMore = false);
      } else {
        final combined = _deduplicate([..._songs, ...results]);
        if (mounted) {
          setState(() {
            _songs = combined;
            _onFilterChanged();
            _currentPage = nextPage;
            _hasMore = results.length >= 15;
          });
        }
      }
    } catch (_) {
      if (mounted) setState(() => _hasMore = false);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  List<Song> _deduplicate(List<Song> list) {
    final result = <Song>[];
    for (final song in list) {
      if (song.id.isEmpty || song.title.isEmpty) continue;
      if (!result.any(
        (existing) => TrackNormalizer.isDuplicate(existing, song),
      )) {
        result.add(song);
      }
    }
    return result;
  }

  Future<void> _playSong(Song song, {bool openPlayer = false, List<Song>? customContext}) async {
    setState(() => _openingSongId = song.id);
    try {
      final contextList = customContext ?? _filteredSongs;
      await _audio.playSong(song, context: contextList);
      if (mounted) {
        setState(() {
          _playingSongId = song.id;
          _openingSongId = null;
        });
        if (openPlayer) {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const MusicPlayerPage()),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _openingSongId = null);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Playback error: ${e.toString()}')),
        );
      }
    }
  }

  Future<void> _playAll({bool shuffle = false}) async {
    if (_filteredSongs.isEmpty) return;
    final list = List<Song>.from(_filteredSongs);
    if (shuffle) {
      list.shuffle();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Shuffling ${widget.title} queue (${list.length} tracks)'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
    await _playSong(list.first, openPlayer: true, customContext: list);
  }

  String _formatDuration(int? seconds) {
    if (seconds == null || seconds <= 0) return '';
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: _loadInitial,
          color: AppColors.accent,
          backgroundColor: AppColors.surfaceElevated,
          child: CustomScrollView(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              _sliverHeader(),
              SliverToBoxAdapter(child: _filterAndActionRow()),
              if (_loading)
                _skeletonGrid()
              else if (_error != null)
                SliverFillRemaining(hasScrollBody: false, child: _errorWidget())
              else if (_filteredSongs.isEmpty)
                SliverFillRemaining(hasScrollBody: false, child: _emptyWidget())
              else ...[
                _songGrid(),
                if (_loadingMore)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                        child: CircularProgressIndicator(
                          color: AppColors.accent,
                          strokeWidth: 2.5,
                        ),
                      ),
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 100)),
              ],
            ],
          ),
        ),
      ),
      bottomSheet: _nowPlayingBar(),
    );
  }

  Widget _sliverHeader() {
    final heroImage =
        widget.bannerImageUrl ??
        (_songs.isNotEmpty ? _songs.first.imageUrl : '');

    return SliverAppBar(
      expandedHeight: 230,
      pinned: true,
      backgroundColor: AppColors.background,
      leading: IconButton(
        icon: Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.55),
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white12),
          ),
          child: const Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 16,
            color: Colors.white,
          ),
        ),
        onPressed: () => Navigator.pop(context),
      ),
      actions: [
        IconButton(
          icon: Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.55),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white12),
            ),
            child: const Icon(
              Icons.shuffle_rounded,
              size: 18,
              color: Colors.white,
            ),
          ),
          tooltip: 'Shuffle Play',
          onPressed: () => _playAll(shuffle: true),
        ),
        const SizedBox(width: 8),
      ],
      flexibleSpace: FlexibleSpaceBar(
        titlePadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        title: Text(
          widget.title,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            fontSize: 20,
            shadows: [Shadow(color: Colors.black, blurRadius: 10)],
          ),
        ),
        background: Stack(
          fit: StackFit.expand,
          children: [
            if (heroImage.isNotEmpty)
              Image.network(
                heroImage,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) =>
                    Container(color: AppColors.surface),
              )
            else
              Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF2C1034),
                      Color(0xFF0F0B18),
                      AppColors.background,
                    ],
                  ),
                ),
              ),
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withOpacity(0.3),
                    Colors.transparent,
                    AppColors.background.withOpacity(0.85),
                    AppColors.background,
                  ],
                  stops: const [0.0, 0.35, 0.8, 1.0],
                ),
              ),
            ),
            // Positioned(
            //   left: 20,
            //   bottom: 48,
            //   right: 20,
            //   child: Column(
            //     crossAxisAlignment: CrossAxisAlignment.start,
            //     mainAxisSize: MainAxisSize.min,
            //     children: [
            //       Container(
            //         padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            //         decoration: BoxDecoration(
            //           color: AppColors.accent.withOpacity(0.2),
            //           borderRadius: BorderRadius.circular(12),
            //           border: Border.all(color: AppColors.accent.withOpacity(0.5)),
            //         ),
            //         child: Text(
            //           widget.subtitle ?? 'FEATURED CATEGORY',
            //           style: const TextStyle(
            //             color: AppColors.accent,
            //             fontSize: 10,
            //             fontWeight: FontWeight.w800,
            //             letterSpacing: 1.2,
            //           ),
            //         ),
            //       ),
            //     ],
            //   ),
            // ),
          ],
        ),
      ),
    );
  }

  Widget _filterAndActionRow() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  style: const TextStyle(fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Filter in ${widget.title}...',
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      size: 20,
                      color: AppColors.muted,
                    ),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 18),
                            onPressed: () => _searchController.clear(),
                          )
                        : null,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    filled: true,
                    fillColor: AppColors.surface,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(color: Colors.white10),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(color: Colors.white10),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(color: AppColors.accent),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                onPressed: () => _playAll(shuffle: false),
                icon: const Icon(Icons.play_arrow_rounded, size: 22),
                label: const Text(
                  'Play',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Text(
                '${_filteredSongs.length} Tracks',
                style: const TextStyle(
                  color: AppColors.muted,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              const Icon(
                Icons.grid_view_rounded,
                size: 18,
                color: AppColors.accent,
              ),
              const SizedBox(width: 6),
              const Text(
                'Reels Grid',
                style: TextStyle(
                  color: AppColors.accent,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _songGrid() {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 14,
          crossAxisSpacing: 14,
          childAspectRatio: 0.74,
        ),
        delegate: SliverChildBuilderDelegate((context, index) {
          final song = _filteredSongs[index];
          return _reelsCard(song, index);
        }, childCount: _filteredSongs.length),
      ),
    );
  }

  Widget _reelsCard(Song song, int index) {
    final isOpening = _openingSongId == song.id;

    return StreamBuilder<List<Song>>(
      stream: _audio.queueStream,
      initialData: _audio.queue,
      builder: (context, queueSnap) {
        return StreamBuilder<int?>(
          stream: _audio.currentIndexStream,
          initialData: _audio.currentIndex,
          builder: (context, idxSnap) {
            final queue = queueSnap.data ?? const <Song>[];
            final currentIndex = idxSnap.data;
            final isPlayingThis =
                currentIndex != null &&
                currentIndex >= 0 &&
                currentIndex < queue.length &&
                TrackNormalizer.isDuplicate(queue[currentIndex], song);

            return Material(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _playSong(song, openPlayer: true),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Artwork Background
                    Image.network(
                      song.imageUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        color: AppColors.surfaceElevated,
                        child: const Icon(
                          Icons.music_note_rounded,
                          size: 48,
                          color: AppColors.muted,
                        ),
                      ),
                      loadingBuilder: (context, child, progress) {
                        if (progress == null) return child;
                        return Container(color: AppColors.surfaceElevated);
                      },
                    ),

                    // Modern Gradient Shade
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withOpacity(0.1),
                            Colors.transparent,
                            Colors.black.withOpacity(0.7),
                            Colors.black.withOpacity(0.95),
                          ],
                          stops: const [0.0, 0.4, 0.75, 1.0],
                        ),
                      ),
                    ),

                    // Active border glow
                    if (isPlayingThis)
                      Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: AppColors.accent,
                            width: 2.5,
                          ),
                        ),
                      ),

                    // Top Indicators
                    Positioned(
                      top: 10,
                      left: 10,
                      right: 10,
                      child: Row(
                        children: [
                          if (song.durationSeconds != null &&
                              song.durationSeconds! > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withOpacity(0.65),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.white10),
                              ),
                              child: Text(
                                _formatDuration(song.durationSeconds),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          const Spacer(),
                          if (isPlayingThis)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.accent,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.graphic_eq_rounded,
                                    size: 12,
                                    color: Colors.white,
                                  ),
                                  SizedBox(width: 4),
                                  Text(
                                    'PLAYING',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 9,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),

                    // Play Center Indicator on Opening
                    if (isOpening)
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.7),
                            shape: BoxShape.circle,
                          ),
                          child: const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              color: AppColors.accent,
                              strokeWidth: 2.5,
                            ),
                          ),
                        ),
                      ),

                    // Bottom Details
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: 12,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isPlayingThis
                                  ? AppColors.accent
                                  : Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              shadows: const [
                                Shadow(color: Colors.black, blurRadius: 4),
                              ],
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _skeletonGrid() {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 14,
          crossAxisSpacing: 14,
          childAspectRatio: 0.74,
        ),
        delegate: SliverChildBuilderDelegate((context, index) {
          return Container(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white10),
            ),
            child: const Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  color: AppColors.accent,
                  strokeWidth: 2,
                ),
              ),
            ),
          );
        }, childCount: 6),
      ),
    );
  }

  Widget _errorWidget() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              size: 48,
              color: Colors.redAccent,
            ),
            const SizedBox(height: 12),
            Text(
              _error ?? 'An error occurred',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 14),
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.accent),
              onPressed: _loadInitial,
              child: const Text('Try Again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyWidget() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.music_off_rounded,
              size: 48,
              color: AppColors.muted,
            ),
            const SizedBox(height: 12),
            const Text(
              'No songs found in this category.',
              style: TextStyle(color: AppColors.muted, fontSize: 14),
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.surfaceElevated,
              ),
              onPressed: () {
                _searchController.clear();
                _loadInitial();
              },
              child: const Text('Reset filter'),
            ),
          ],
        ),
      ),
    );
  }

  Widget? _nowPlayingBar() {
    return StreamBuilder<List<Song>>(
      stream: _audio.queueStream,
      initialData: _audio.queue,
      builder: (context, queueSnap) {
        return StreamBuilder<int?>(
          stream: _audio.currentIndexStream,
          initialData: _audio.currentIndex,
          builder: (context, idxSnap) {
            final queue = queueSnap.data ?? const <Song>[];
            final currentIndex = idxSnap.data;
            if (currentIndex == null ||
                currentIndex < 0 ||
                currentIndex >= queue.length) {
              return const SizedBox.shrink();
            }
            final currentSong = queue[currentIndex];

            return Container(
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Colors.white12),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black54,
                    blurRadius: 16,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: InkWell(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const MusicPlayerPage()),
                ),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.network(
                        currentSong.imageUrl,
                        width: 44,
                        height: 44,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          width: 44,
                          height: 44,
                          color: AppColors.surface,
                          child: const Icon(Icons.music_note_rounded, size: 20),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            currentSong.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                          Text(
                            currentSong.artist,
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
                    IconButton(
                      icon: const Icon(
                        Icons.open_in_full_rounded,
                        size: 20,
                        color: AppColors.accent,
                      ),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const MusicPlayerPage(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
