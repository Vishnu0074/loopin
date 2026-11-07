import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/auth_bloc.dart';
import '../bloc/home_bloc.dart';
import '../models/song.dart';
import '../services/audio_service.dart';
import '../services/playlist_service.dart';
import '../theme/app_theme.dart';
import '../widgets/listening_streak_heatmap.dart';
import 'category_grid_page.dart';
import 'discover_page.dart';
import 'listening_history_page.dart';
import 'music_player_page.dart';
import 'settings_page.dart';

// ─────────────────────────────────────────────────────────────────────────────
// HomePage — thin shell: provides HomeBloc and delegates to _HomeView
// ─────────────────────────────────────────────────────────────────────────────
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => HomeBloc(PlaylistService())..add(const HomeStarted()),
      child: const _HomeView(),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// _HomeView — reads HomeBloc; all UI lives here
// ─────────────────────────────────────────────────────────────────────────────
class _HomeView extends StatelessWidget {
  const _HomeView();

  // ── Static data ────────────────────────────────────────────────────────────
  static const _languages = [
    ('Malayalam', 'Malayalam music'),
    ('Hindi', 'Hindi music'),
    ('Tamil', 'Tamil music'),
    ('Telugu', 'Telugu music'),
    ('English', 'English music'),
  ];

  static const _moods = [
    (
      Icons.nightlight_round,
      'Chill',
      'Late-night & laid-back',
      'chill music',
      Color(0xFF1A2340),
    ),
    (
      Icons.favorite_rounded,
      'Romantic',
      'For the feelings',
      'romantic songs',
      Color(0xFF2A1020),
    ),
    (
      Icons.fitness_center_rounded,
      'Workout',
      'Energy on repeat',
      'workout music',
      Color(0xFF1A2A10),
    ),
    (
      Icons.headphones_rounded,
      'Lofi',
      'Slow down',
      'lofi music',
      Color(0xFF1A1A2A),
    ),
    (
      Icons.trending_up_rounded,
      'Trending',
      "What's playing now",
      'trending music',
      Color(0xFF2A1A10),
    ),
  ];

  static const _artists = [
    ('A. R. Rahman', 'A. R. Rahman'),
    ('Anirudh', 'Anirudh Ravichander'),
    ('Sushin Shyam', 'Sushin Shyam'),
    ('Vineeth', 'Vineeth Sreenivasan'),
    ('Shaan Rahman', 'Shaan Rahman'),
  ];

  // ── Navigation helpers ─────────────────────────────────────────────────────
  void _openCategory(
    BuildContext context,
    String title,
    String query, {
    String subtitle = '',
  }) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            CategoryGridPage(title: title, query: query, subtitle: subtitle),
      ),
    );
  }

  void _openDiscover(BuildContext context, String query) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => DiscoverPage(initialQuery: query)),
    );
  }

  void _openLibrary(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const DiscoverPage()),
    );
  }

  void _play(BuildContext context, Song song, [List<Song> ctx = const []]) {
    GlobalAudioService().playSong(song, context: ctx).catchError((_) {});
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => MusicPlayerPage(initialSong: song)),
    );
  }

  // ── Build ──────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: BlocBuilder<HomeBloc, HomeState>(
          builder: (context, state) {
            return RefreshIndicator(
              color: AppColors.accent,
              backgroundColor: AppColors.surface,
              onRefresh: () async =>
                  context.read<HomeBloc>().add(const HomeRefreshed()),
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  // ── Header ─────────────────────────────────────────────
                  SliverToBoxAdapter(
                    child: _HomeHeader(
                      onSearch: () => _openDiscover(context, ''),
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 4)),

                  // ── Greeting banner ────────────────────────────────────
                  SliverToBoxAdapter(child: _GreetingBanner(state: state)),
                  const SliverToBoxAdapter(child: SizedBox(height: 8)),

                  // ── Made for you ───────────────────────────────────────
                  SliverToBoxAdapter(
                    child: _SectionTitle(
                      title: 'Made for you',
                      action: 'See all',
                      onAction: () => _openCategory(
                        context,
                        'Made for you',
                        'Malayalam hits',
                        subtitle: 'Personalized Mix',
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: _FeaturedRow(onPlay: (s) => _play(context, s)),
                  ),

                  // ── Top on repeat (from stats) ─────────────────────────
                  if (state.topSongs.isNotEmpty) ...[
                    SliverToBoxAdapter(
                      child: _SectionTitle(
                        title: 'Top on repeat',
                        action: 'See all',
                        onAction: () => _openLibrary(context),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: _TopSongsRow(
                        songs: state.topSongs,
                        onPlay: (s) => _play(context, s),
                      ),
                    ),
                  ],

                  // ── Browse by language ─────────────────────────────────
                  SliverToBoxAdapter(
                    child: _SectionTitle(
                      title: 'Browse by language',
                      action: 'See all',
                      onAction: () => _openCategory(
                        context,
                        'Browse by language',
                        'Indian music hits',
                        subtitle: 'Regional Hits',
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: _LanguageRow(
                      languages: _languages,
                      onTap: (name, query) =>
                          _openCategory(context, name, query),
                    ),
                  ),

                  // ── Play by mood ───────────────────────────────────────
                  SliverToBoxAdapter(
                    child: _SectionTitle(
                      title: 'Play by mood',
                      action: 'See all',
                      onAction: () => _openCategory(
                        context,
                        'Play by mood',
                        'trending mood music',
                        subtitle: 'Curated Moods',
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: _MoodRow(
                      moods: _moods,
                      onTap: (name, query) =>
                          _openCategory(context, name, query),
                    ),
                  ),

                  // ── Popular artists ────────────────────────────────────
                  SliverToBoxAdapter(
                    child: _SectionTitle(
                      title: 'Popular artists',
                      action: 'See all',
                      onAction: () => _openCategory(
                        context,
                        'Popular artists',
                        'top artists songs',
                        subtitle: 'Trending Artists',
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: _ArtistsRow(
                      artists: _artists,
                      onTap: (name, query) => _openCategory(
                        context,
                        name,
                        query,
                        subtitle: 'Top Tracks by $name',
                      ),
                    ),
                  ),

                  // ── Recently played ────────────────────────────────────
                  SliverToBoxAdapter(
                    child: _SectionTitle(
                      title: 'Recently played',
                      action: 'View all',
                      onAction: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const ListeningHistoryPage(),
                        ),
                      ),
                    ),
                  ),
                  const SliverToBoxAdapter(child: RecentListeningSection()),
                  const SliverToBoxAdapter(child: SizedBox(height: 20)),

                  // ── Listening activity stats ───────────────────────────
                  SliverToBoxAdapter(
                    child: _StatsCard(
                      state: state,
                      onPlay: (s) => _play(context, s),
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 20)),

                  // ── Heatmap ────────────────────────────────────────────
                  SliverToBoxAdapter(child: _HeatmapSection(state: state)),
                  const SliverToBoxAdapter(child: SizedBox(height: 120)),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Header
// ─────────────────────────────────────────────────────────────────────────────
class _HomeHeader extends StatelessWidget {
  final VoidCallback onSearch;
  const _HomeHeader({required this.onSearch});

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final isDesktop = w >= 900;
    final hPad = isDesktop ? 32.0 : 20.0;

    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 10),
      child: Row(
        children: [
          Image.asset('assets/images/Lloopin.png', height: isDesktop ? 38 : 32),
          if (isDesktop) ...[
            const SizedBox(width: 14),
            Text(
              'Good music, endlessly looped.',
              style: TextStyle(
                color: AppColors.muted.withValues(alpha: 0.8),
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          const Spacer(),
          _HeaderIconButton(
            tooltip: 'Search',
            icon: Icons.search_rounded,
            onTap: onSearch,
          ),
          const SizedBox(width: 4),
          _HeaderIconButton(
            tooltip: 'Settings',
            icon: Icons.settings_outlined,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SettingsPage()),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderIconButton extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  const _HeaderIconButton({
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.divider),
          ),
          child: Icon(icon, size: 20, color: AppColors.text),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Greeting banner
// ─────────────────────────────────────────────────────────────────────────────
class _GreetingBanner extends StatelessWidget {
  final HomeState state;
  const _GreetingBanner({required this.state});

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final isDesktop = w >= 900;
    final hPad = isDesktop ? 32.0 : 20.0;
    final authState = context.watch<AuthBloc>().state;
    final String? firstName = authState is AuthAuthenticated
        ? authState.user.firstName.isNotEmpty
              ? authState.user.firstName
              : authState.user.username
        : null;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: hPad),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.all(isDesktop ? 24 : 18),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF1E0C17), Color(0xFF130D15), Color(0xFF0D0D0D)],
            stops: [0.0, 0.5, 1.0],
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    firstName != null
                        ? '${_greeting()}, $firstName'
                        : _greeting(),
                    style: AppFonts.display(
                      fontSize: isDesktop ? 48 : 38,
                      fontWeight: FontWeight.w700,
                      height: 1.1,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    state.streakDays > 0
                        ? '${state.streakDays}-day streak · ${state.dailyMinutes} min today'
                        : 'Start your listening streak today.',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.55),
                      fontSize: 13,
                      fontFamily: 'Tangerine',
                      fontFamilyFallback: const ['cursive', 'serif'],
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            if (state.isLoading)
              const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.accent,
                ),
              )
            else if (state.streakDays > 0)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppColors.accent.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppColors.accent.withValues(alpha: 0.3),
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.local_fire_department_rounded,
                      color: AppColors.accent,
                      size: 20,
                    ),
                    Text(
                      '${state.streakDays}d',
                      style: const TextStyle(
                        color: AppColors.accent,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Section title
// ─────────────────────────────────────────────────────────────────────────────
class _SectionTitle extends StatelessWidget {
  final String title;
  final String action;
  final VoidCallback onAction;
  const _SectionTitle({
    required this.title,
    required this.action,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final isDesktop = w >= 900;
    final hPad = isDesktop ? 32.0 : 20.0;

    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, 20, hPad, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: AppFonts.display(
                fontSize: isDesktop ? 38 : 32,
                fontWeight: FontWeight.w700,
                height: 1.0,
              ),
            ),
          ),
          GestureDetector(
            onTap: onAction,
            child: Text(
              action,
              style: const TextStyle(
                color: AppColors.accent,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Featured row — 3 curated category cards
// ─────────────────────────────────────────────────────────────────────────────
class _FeaturedRow extends StatelessWidget {
  final void Function(Song) onPlay;
  const _FeaturedRow({required this.onPlay});

  static const _items = [
    (
      Icons.music_note_rounded,
      'Malayalam Hits',
      'Regional favourites',
      'Malayalam hits',
      Color(0xFF1A0A14),
    ),
    (
      Icons.trending_up_rounded,
      'Trending Now',
      'Top charts today',
      'trending music India',
      Color(0xFF0A1420),
    ),
    (
      Icons.auto_awesome_rounded,
      'Fresh Picks',
      'New releases',
      'new songs 2024',
      Color(0xFF0A1A0A),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final isDesktop = w >= 900;
    final hPad = isDesktop ? 32.0 : 20.0;
    final cardH = isDesktop ? 160.0 : 130.0;

    Widget card(
      IconData icon,
      String title,
      String sub,
      String query,
      Color bg,
    ) {
      return GestureDetector(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) =>
                CategoryGridPage(title: title, query: query, subtitle: sub),
          ),
        ),
        child: Container(
          height: cardH,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Stack(
            children: [
              Positioned(
                right: -16,
                bottom: -16,
                child: Icon(
                  icon,
                  size: 90,
                  color: Colors.white.withValues(alpha: 0.07),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(icon, size: 16, color: AppColors.accent),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      sub,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.6),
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
    }

    if (isDesktop) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: hPad),
        child: Row(
          children: [
            for (var i = 0; i < _items.length; i++) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(
                child: card(
                  _items[i].$1,
                  _items[i].$2,
                  _items[i].$3,
                  _items[i].$4,
                  _items[i].$5,
                ),
              ),
            ],
          ],
        ),
      );
    }

    return SizedBox(
      height: cardH,
      child: ListView.separated(
        padding: EdgeInsets.symmetric(horizontal: hPad),
        scrollDirection: Axis.horizontal,
        itemCount: _items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, i) => SizedBox(
          width: 190,
          child: card(
            _items[i].$1,
            _items[i].$2,
            _items[i].$3,
            _items[i].$4,
            _items[i].$5,
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Top songs row
// ─────────────────────────────────────────────────────────────────────────────
class _TopSongsRow extends StatelessWidget {
  final List<Map<String, dynamic>> songs;
  final void Function(Song) onPlay;
  const _TopSongsRow({required this.songs, required this.onPlay});

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final isDesktop = w >= 900;
    final hPad = isDesktop ? 32.0 : 20.0;
    final items = songs.take(10).toList();

    return SizedBox(
      height: 218,
      child: ListView.separated(
        padding: EdgeInsets.symmetric(horizontal: hPad),
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final item = items[index];
          final song = HomeBloc.songFromMap(item);
          final plays = (item['plays'] as num?)?.toInt() ?? 0;
          final imageUrl = song.imageUrl;

          return SizedBox(
            width: 148,
            child: Material(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(18),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => onPlay(song),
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
                                  errorBuilder: (_, __, ___) => _placeholder(),
                                )
                              : _placeholder(),
                        ),
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.72),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '$plays plays',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 9,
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
                        song.title,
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
                        song.artist,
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
    );
  }

  Widget _placeholder() => Container(
    color: AppColors.surfaceElevated,
    alignment: Alignment.center,
    child: const Icon(
      Icons.music_note_rounded,
      size: 34,
      color: AppColors.muted,
    ),
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Language row
// ─────────────────────────────────────────────────────────────────────────────
class _LanguageRow extends StatelessWidget {
  final List<(String, String)> languages;
  final void Function(String name, String query) onTap;
  const _LanguageRow({required this.languages, required this.onTap});

  static const _languageCodes = ['ML', 'HI', 'TA', 'TE', 'EN'];

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final isDesktop = w >= 900;
    final hPad = isDesktop ? 32.0 : 20.0;

    Widget chip(int i) {
      final (name, query) = languages[i];
      return GestureDetector(
        onTap: () => onTap(name, query),
        child: Container(
          constraints: const BoxConstraints(minWidth: 90),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.divider),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.divider),
                ),
                child: Text(
                  i < _languageCodes.length ? _languageCodes[i] : '',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.accent,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                name,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (isDesktop) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: hPad),
        child: Row(
          children: [
            for (var i = 0; i < languages.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(child: chip(i)),
            ],
          ],
        ),
      );
    }

    return SizedBox(
      height: 90,
      child: ListView.separated(
        padding: EdgeInsets.symmetric(horizontal: hPad),
        scrollDirection: Axis.horizontal,
        itemCount: languages.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (_, i) => chip(i),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Mood row
// ─────────────────────────────────────────────────────────────────────────────
class _MoodRow extends StatelessWidget {
  final List<(IconData, String, String, String, Color)> moods;
  final void Function(String name, String query) onTap;
  const _MoodRow({required this.moods, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final isDesktop = w >= 900;
    final hPad = isDesktop ? 32.0 : 20.0;

    Widget card(
      IconData icon,
      String name,
      String sub,
      String query,
      Color bg, {
      double? width,
    }) {
      return GestureDetector(
        onTap: () => onTap(name, query),
        child: Container(
          width: width,
          height: 130,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Stack(
            children: [
              Positioned(
                right: -10,
                top: -10,
                child: Icon(
                  icon,
                  size: 70,
                  color: Colors.white.withValues(alpha: 0.06),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Icon(icon, size: 20, color: AppColors.accent),
                    const SizedBox(height: 6),
                    Text(
                      name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      sub,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.55),
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (isDesktop) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: hPad),
        child: Row(
          children: [
            for (var i = 0; i < moods.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(
                child: card(
                  moods[i].$1,
                  moods[i].$2,
                  moods[i].$3,
                  moods[i].$4,
                  moods[i].$5,
                ),
              ),
            ],
          ],
        ),
      );
    }

    return SizedBox(
      height: 130,
      child: ListView.separated(
        padding: EdgeInsets.symmetric(horizontal: hPad),
        scrollDirection: Axis.horizontal,
        itemCount: moods.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (_, i) => card(
          moods[i].$1,
          moods[i].$2,
          moods[i].$3,
          moods[i].$4,
          moods[i].$5,
          width: 155,
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Artists row
// ─────────────────────────────────────────────────────────────────────────────
class _ArtistsRow extends StatelessWidget {
  final List<(String, String)> artists;
  final void Function(String name, String query) onTap;
  const _ArtistsRow({required this.artists, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final isDesktop = w >= 900;
    final hPad = isDesktop ? 32.0 : 20.0;
    final avatarSize = isDesktop ? 86.0 : 70.0;

    Widget chip(String name, String query) {
      return GestureDetector(
        onTap: () => onTap(name, query),
        child: SizedBox(
          width: isDesktop ? null : 82,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: avatarSize,
                height: avatarSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.surfaceElevated,
                  border: Border.all(color: AppColors.divider, width: 1.5),
                ),
                child: const Icon(
                  Icons.person_rounded,
                  size: 32,
                  color: AppColors.muted,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                name,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: isDesktop ? 12 : 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (isDesktop) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: hPad),
        child: SizedBox(
          height: 130,
          child: Row(
            children: [
              for (var i = 0; i < artists.length; i++) ...[
                if (i > 0) const SizedBox(width: 16),
                Expanded(child: chip(artists[i].$1, artists[i].$2)),
              ],
            ],
          ),
        ),
      );
    }

    return SizedBox(
      height: 118,
      child: ListView.separated(
        padding: EdgeInsets.symmetric(horizontal: hPad),
        scrollDirection: Axis.horizontal,
        itemCount: artists.length,
        separatorBuilder: (_, __) => const SizedBox(width: 16),
        itemBuilder: (_, i) => chip(artists[i].$1, artists[i].$2),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Stats card
// ─────────────────────────────────────────────────────────────────────────────
class _StatsCard extends StatelessWidget {
  final HomeState state;
  final void Function(Song) onPlay;
  const _StatsCard({required this.state, required this.onPlay});

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final isDesktop = w >= 960;
    final hPad = isDesktop ? 32.0 : 20.0;

    final metricRow = Row(
      children: [
        Expanded(
          child: _StatTile(
            icon: Icons.headphones_rounded,
            label: 'Total Played',
            value: '${state.totalPlayedHours}h',
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _StatTile(
            icon: Icons.graphic_eq_rounded,
            label: 'Today',
            value: '${state.dailyMinutes}m',
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _StatTile(
            icon: Icons.bolt_rounded,
            label: 'Streak',
            value: '${state.streakDays}d',
          ),
        ),
      ],
    );

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: hPad),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppColors.divider),
        ),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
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
                        letterSpacing: 1.1,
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
                const Spacer(),
                if (state.streakDays > 0)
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
                          '${state.streakDays}d streak',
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

            if (isDesktop)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 5, child: metricRow),
                  if (state.topSongs.isNotEmpty) ...[
                    const SizedBox(width: 24),
                    Expanded(
                      flex: 6,
                      child: _TopRepeatedTracks(
                        songs: state.topSongs,
                        onPlay: onPlay,
                      ),
                    ),
                  ],
                ],
              )
            else ...[
              metricRow,
              if (state.topSongs.isNotEmpty) ...[
                const SizedBox(height: 18),
                _TopRepeatedTracks(songs: state.topSongs, onPlay: onPlay),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  const _StatTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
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
}

class _TopRepeatedTracks extends StatelessWidget {
  final List<Map<String, dynamic>> songs;
  final void Function(Song) onPlay;
  const _TopRepeatedTracks({required this.songs, required this.onPlay});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(Icons.repeat_rounded, size: 14, color: AppColors.muted),
            SizedBox(width: 6),
            Text(
              'Top on Repeat',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.3,
                color: AppColors.text,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        for (final entry in songs.take(2).toList().asMap().entries)
          _TopTrackRow(rank: entry.key + 1, item: entry.value, onPlay: onPlay),
      ],
    );
  }
}

class _TopTrackRow extends StatelessWidget {
  final int rank;
  final Map<String, dynamic> item;
  final void Function(Song) onPlay;
  const _TopTrackRow({
    required this.rank,
    required this.item,
    required this.onPlay,
  });

  @override
  Widget build(BuildContext context) {
    final song = HomeBloc.songFromMap(item);
    final plays = item['plays']?.toString() ?? '0';

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.divider),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => onPlay(song),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: rank == 1
                        ? AppColors.accent.withValues(alpha: 0.15)
                        : AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: rank == 1
                          ? AppColors.accent.withValues(alpha: 0.35)
                          : AppColors.divider,
                    ),
                  ),
                  child: Text(
                    '#$rank',
                    style: TextStyle(
                      color: rank == 1 ? AppColors.accent : AppColors.muted,
                      fontWeight: FontWeight.w800,
                      fontSize: 11,
                    ),
                  ),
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
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                          color: AppColors.text,
                        ),
                      ),
                      if (song.artist.isNotEmpty)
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
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.play_arrow_rounded,
                        size: 13,
                        color: AppColors.accent,
                      ),
                      const SizedBox(width: 2),
                      Text(
                        '$plays plays',
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Heatmap section
// ─────────────────────────────────────────────────────────────────────────────
class _HeatmapSection extends StatelessWidget {
  final HomeState state;
  const _HeatmapSection({required this.state});

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final isDesktop = w >= 960;
    final hPad = isDesktop ? 32.0 : 20.0;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: hPad),
      child: ListeningStreakHeatmap(
        dailyPlays: state.dailyPlays,
        streakDays: state.streakDays,
        totalPlays: state.totalPlays,
      ),
    );
  }
}
