import 'dart:async';
import 'package:flutter/material.dart';

import '../models/song.dart';
import '../services/audio_service.dart';
import '../services/home_widget_service.dart';
import '../services/monochrome_api.dart';
import '../services/playlist_service.dart';
import '../services/service_config_service.dart';
import '../theme/app_theme.dart';
import 'music_player_page.dart';
import 'discover_page.dart';
import 'category_grid_page.dart';
import 'library_page.dart';
import 'settings_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _audio = GlobalAudioService();
  final Map<String, Future<String?>> _artworkCache = {};
  final _api = MonochromeApi();
  final _services = ServiceConfigService();
  final _playlistService = PlaylistService();
  StreamSubscription<int?>? _indexSub;

  Map<String, dynamic> _stats = const {};

  @override
  void initState() {
    super.initState();
    _loadStats();
    _indexSub = _audio.currentIndexStream.listen((_) {
      if (mounted) _loadStats();
    });
  }

  @override
  void dispose() {
    _indexSub?.cancel();
    super.dispose();
  }

  Future<void> _loadStats() async {
    try {
      final data = await _playlistService.stats();
      if (mounted) {
        setState(() => _stats = data);
      }
      final hours = (data['total_played_hours'] as num?)?.toInt() ?? 0;
      final mins = (data['daily_minutes'] as num?)?.toInt() ?? 0;
      final streak = (data['listening_streak_days'] as num?)?.toInt() ?? 0;
      final topSongs = (data['top_songs'] as List? ?? const [])
          .whereType<Map>()
          .toList();
      final topTrack = topSongs.isNotEmpty
          ? '${topSongs.first['title'] ?? ''} · ${topSongs.first['artist'] ?? ''}'
          : 'Keep listening on Loopin';
      final topPlays = topSongs.isNotEmpty
          ? (topSongs.first['plays']?.toString() ?? '★')
          : '★';
      await HomeWidgetService.updateStats(
        totalPlayedHours: hours,
        dailyMinutes: mins,
        listeningStreakDays: streak,
        topTrack: topTrack,
        topPlays: topPlays,
      );
    } catch (_) {}
  }

  static const _languages = [
    ('Malayalam', 'Malayalam music'),
    ('Hindi', 'Hindi music'),
    ('Tamil', 'Tamil music'),
    ('Telugu', 'Telugu music'),
    ('English', 'English music'),
  ];

  static const _moods = [
    ('Chill', 'Late-night & laid-back', 'chill music'),
    ('Romantic', 'For the feelings', 'romantic songs'),
    ('Workout', 'Energy on repeat', 'workout music'),
    ('Lofi', 'Slow down', 'lofi music'),
    ('Trending', 'What is playing now', 'trending music'),
  ];

  static const _artists = [
    ('A. R. Rahman', 'A. R. Rahman'),
    ('Anirudh', 'Anirudh Ravichander'),
    ('Sushin Shyam', 'Sushin Shyam'),
    ('Vineeth Sreenivasan', 'Vineeth Sreenivasan'),
    ('Shaan Rahman', 'Shaan Rahman'),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadStats,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(child: _header(context)),
              const SliverToBoxAdapter(child: SizedBox(height: 8)),
              SliverToBoxAdapter(
                child: _sectionTitle(
                  'Made for you',
                  'See all',
                  () => _openCategory(
                    'Made for you',
                    'Malayalam hits',
                    subtitle: 'Personalized Mix',
                  ),
                ),
              ),
              SliverToBoxAdapter(child: _featured()),
              SliverToBoxAdapter(child: _topSongs()),
              SliverToBoxAdapter(
                child: _sectionTitle(
                  'Browse by language',
                  'See all',
                  () => _openCategory(
                    'Browse by language',
                    'Indian music hits',
                    subtitle: 'Regional Hits',
                  ),
                ),
              ),
              SliverToBoxAdapter(child: _languageRow()),
              SliverToBoxAdapter(
                child: _sectionTitle(
                  'Play by mood',
                  'See all',
                  () => _openCategory(
                    'Play by mood',
                    'trending mood music',
                    subtitle: 'Curated Moods',
                  ),
                ),
              ),
              SliverToBoxAdapter(child: _moodRow()),
              SliverToBoxAdapter(
                child: _sectionTitle(
                  'Popular artists',
                  'See all',
                  () => _openCategory(
                    'Popular artists',
                    'top artists songs',
                    subtitle: 'Trending Artists',
                  ),
                ),
              ),
              SliverToBoxAdapter(child: _artistsRow()),
              SliverToBoxAdapter(
                child: _sectionTitle(
                  'Current queue',
                  'See all',
                  () => _openLibrary(),
                ),
              ),
              SliverToBoxAdapter(child: _recentlyPlayed()),
              const SliverToBoxAdapter(child: SizedBox(height: 20)),
              SliverToBoxAdapter(child: _usageStats()),
              const SliverToBoxAdapter(child: SizedBox(height: 120)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      child: Row(
        children: [
          Image.asset('assets/images/Lloopin.png', height: 34),
          const Spacer(),
          IconButton(
            tooltip: 'Search',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const DiscoverPage()),
            ),
            icon: const Icon(Icons.search_rounded),
          ),
          IconButton(
            tooltip: 'Settings',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SettingsPage()),
            ),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
    );
  }

  Widget _topSongs() {
    final topSongs = (_stats['top_songs'] as List? ?? const [])
        .whereType<Map>()
        .toList();
    if (topSongs.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Top on repeat', 'See all', () => _openLibrary()),
        SizedBox(
          height: 218,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            scrollDirection: Axis.horizontal,
            itemCount: topSongs.take(10).length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final item = topSongs[index];
              final title = item['title']?.toString() ?? 'Unknown track';
              final artist = item['artist']?.toString() ?? 'Unknown artist';
              final id = item['song_id']?.toString() ??
                  item['id']?.toString() ??
                  '';
              final imageUrl = item['image_url']?.toString() ??
                  item['imageUrl']?.toString() ??
                  '';
              final plays = (item['plays'] as num?)?.toInt() ?? 0;
              final song = Song(
                id: id.isNotEmpty ? id : 'top_${title.hashCode}',
                title: title,
                artist: artist,
                imageUrl: imageUrl,
                mediaUrl: item['media_url']?.toString() ?? '',
              );

              return SizedBox(
                width: 148,
                child: Material(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(18),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _play(song, const []),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Stack(
                          children: [
                            SizedBox(
                              width: 148,
                              height: 140,
                              child: imageUrl.isNotEmpty
                                  ? Image.network(
                                      imageUrl,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => _topSongPlaceholder(),
                                    )
                                  : _topSongPlaceholder(),
                            ),
                            Positioned(
                              right: 8,
                              bottom: 8,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.72),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '$plays plays',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(10, 9, 10, 2),
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.text,
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Text(
                            artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10,
                              color: AppColors.muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _topSongPlaceholder() => Container(
        color: AppColors.surfaceElevated,
        alignment: Alignment.center,
        child: const Icon(Icons.music_note_rounded, size: 34, color: AppColors.muted),
      );

  Widget _usageStats() {
    final hours = _stats['total_played_hours'] ?? 0;
    final daily = _stats['daily_minutes'] ?? 0;
    final streak = _stats['listening_streak_days'] ?? 0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppColors.divider),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header Row with Title Badge & Streak Badge
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: AppColors.accent.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.insights_rounded,
                          size: 16,
                          color: AppColors.accent,
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'LISTENING ACTIVITY',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.2,
                              color: AppColors.accent,
                            ),
                          ),
                          Text(
                            'Your music pulse',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  if (streak > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.divider),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.local_fire_department_rounded,
                            size: 15,
                            color: AppColors.accent,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '$streak d streak',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: AppColors.text,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),

              // 3 Metric Cards
              Row(
                children: [
                  Expanded(
                    child: _statCard(
                      icon: Icons.headphones_rounded,
                      label: 'Total Played',
                      value: '$hours h',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _statCard(
                      icon: Icons.graphic_eq_rounded,
                      label: 'Today',
                      value: '$daily min',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _statCard(
                      icon: Icons.queue_music_rounded,
                      label: 'Songs played',
                      value: '${_stats['total_plays'] ?? 0}',
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _statCard(
                      icon: Icons.local_fire_department_rounded,
                      label: 'Day streak',
                      value: '$streak d',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _statCard(
                      icon: Icons.bolt_rounded,
                      label: 'Hour streak',
                      value: '${_stats['listening_streak_hours'] ?? 0} h',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statCard({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: AppColors.accent, size: 16),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.text,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(
              color: AppColors.muted,
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String title, String action, VoidCallback onAction) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      child: Row(
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
          ),
          const Spacer(),
          TextButton(
            onPressed: onAction,
            child: Text(action, style: const TextStyle(color: AppColors.muted)),
          ),
        ],
      ),
    );
  }

  Widget _featured() {
    const cards = [
      ('Malayalam Essentials', 'A place to start', 'Malayalam hits'),
      ('Night Drive', 'Neon lights. Good music.', 'night drive music'),
      ('Loopin Mix', 'Your music, your loop.', 'lofi music'),
    ];

    return SizedBox(
      height: 190,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        scrollDirection: Axis.horizontal,
        itemCount: cards.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, index) {
          final card = cards[index];
          return _featuredCard(card.$1, card.$2, card.$3);
        },
      ),
    );
  }

  Widget _featuredCard(String title, String subtitle, String query) {
    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: () => _openCategory(title, query, subtitle: subtitle),
      child: Container(
        width: 285,
        margin: const EdgeInsets.only(right: 0),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.white10),
          color: AppColors.surfaceElevated,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            _categoryImage(query),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withOpacity(.08),
                    Colors.black.withOpacity(.82),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'LOOPIN',
                    style: TextStyle(
                      color: AppColors.accent,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 2,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(subtitle, style: const TextStyle(color: Colors.white70)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _languageRow() {
    return SizedBox(
      height: 112,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        scrollDirection: Axis.horizontal,
        itemCount: _languages.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, index) {
          final item = _languages[index];
          return InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => _openCategory(
              item.$1,
              item.$2,
              subtitle: '${item.$1} Music & Hits',
            ),
            child: Container(
              width: 104,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Colors.white10),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _categoryImage(item.$2),
                  _imageOverlay(),
                  Align(
                    alignment: Alignment.bottomLeft,
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Text(
                        item.$1,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _openCategory(
    String title,
    String query, {
    String? subtitle,
    String? bannerImageUrl,
  }) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CategoryGridPage(
          title: title,
          query: query,
          subtitle: subtitle,
          bannerImageUrl: bannerImageUrl,
        ),
      ),
    );
  }

  void _openDiscover(String query) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => DiscoverPage(initialQuery: query)),
    );
  }

  void _openLibrary() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const LibraryPage()),
    );
  }

  Widget _moodRow() {
    return SizedBox(
      height: 138,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        scrollDirection: Axis.horizontal,
        itemCount: _moods.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, index) {
          final mood = _moods[index];
          return InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => _openCategory(mood.$1, mood.$3, subtitle: mood.$2),
            child: Container(
              width: 160,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white10),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _categoryImage(mood.$3),
                  _imageOverlay(),
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(
                          mood.$1,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          mood.$2,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11,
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
      ),
    );
  }

  Widget _artistsRow() {
    return SizedBox(
      height: 138,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        scrollDirection: Axis.horizontal,
        itemCount: _artists.length,
        separatorBuilder: (_, __) => const SizedBox(width: 18),
        itemBuilder: (_, index) {
          final artist = _artists[index];
          return InkWell(
            borderRadius: BorderRadius.circular(44),
            onTap: () => _openCategory(
              artist.$1,
              artist.$2,
              subtitle: 'Top Tracks by ${artist.$1}',
            ),
            child: SizedBox(
              width: 86,
              child: Column(
                children: [
                  ClipOval(
                    child: SizedBox(
                      width: 72,
                      height: 72,
                      child: _categoryImage(artist.$2),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    artist.$1,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _categoryImage(String query) {
    return FutureBuilder<String?>(
      future: _artworkFuture(query),
      builder: (context, snapshot) {
        final url = snapshot.data;
        if (url == null || url.isEmpty) {
          return Container(color: AppColors.surfaceElevated);
        }

        return Image.network(
          url,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, __, ___) {
            return Container(color: AppColors.surfaceElevated);
          },
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;
            return Container(color: AppColors.surfaceElevated);
          },
        );
      },
    );
  }

  Widget _imageOverlay() {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withOpacity(.02),
            Colors.black.withOpacity(.78),
          ],
        ),
      ),
    );
  }

  Future<String?> _artworkFuture(String query) {
    return _artworkCache.putIfAbsent(query, () => _fetchArtwork(query));
  }

  Future<String?> _fetchArtwork(String query) async {
    if (!await _services.enabled('search')) return null;
    try {
      final songs = await _api.search(query);
      for (final song in songs) {
        if (song.imageUrl.isNotEmpty) return song.imageUrl;
      }
    } catch (_) {}
    return null;
  }

  Widget _recentlyPlayed() {
    return StreamBuilder<List<Song>>(
      stream: _audio.queueStream,
      initialData: _audio.queue,
      builder: (context, snapshot) {
        final songs = snapshot.data ?? const <Song>[];
        if (songs.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            child: Text(
              'Your current queue will appear here.',
              style: TextStyle(color: AppColors.muted),
            ),
          );
        }

        return SizedBox(
          height: 110,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            scrollDirection: Axis.horizontal,
            itemCount: songs.take(6).length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (_, index) {
              final song = songs[index];
              return GestureDetector(
                onTap: () => _play(song, songs),
                child: SizedBox(
                  width: 190,
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network(
                          song.imageUrl,
                          width: 70,
                          height: 70,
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
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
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
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _play(Song song, List<Song> contextSongs) async {
    _audio.playSong(song, context: contextSongs).catchError((_) {});
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => MusicPlayerPage(initialSong: song)),
    );
  }
}
