import 'package:flutter/material.dart';

import '../models/song.dart';
import '../services/audio_service.dart';
import '../theme/app_theme.dart';
import 'music_player_page.dart';
import 'search_page.dart';
import 'mini_player.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _audio = GlobalAudioService();

  static const _languages = [
    ('Malayalam', Icons.language_rounded),
    ('Hindi', Icons.music_note_rounded),
    ('Tamil', Icons.library_music_rounded),
    ('Telugu', Icons.graphic_eq_rounded),
    ('English', Icons.public_rounded),
  ];

  static const _moods = [
    ('Chill', 'Late-night & laid-back'),
    ('Romantic', 'For the feelings'),
    ('Workout', 'Energy on repeat'),
    ('Lofi', 'Slow down'),
    ('Trending', 'What is playing now'),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      bottomNavigationBar: const MiniPlayer(),
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: _header(context)),
            SliverToBoxAdapter(child: _sectionTitle('Made for you', 'See all')),
            SliverToBoxAdapter(child: _featured()),
            SliverToBoxAdapter(child: _sectionTitle('Browse by language', 'See all')),
            SliverToBoxAdapter(child: _languageRow()),
            SliverToBoxAdapter(child: _sectionTitle('Play by mood', 'See all')),
            SliverToBoxAdapter(child: _moodRow()),
            SliverToBoxAdapter(child: _sectionTitle('Popular artists', 'See all')),
            SliverToBoxAdapter(child: _artistsRow()),
            SliverToBoxAdapter(child: _sectionTitle('Recently played', 'See all')),
            SliverToBoxAdapter(child: _recentlyPlayed()),
            const SliverToBoxAdapter(child: SizedBox(height: 120)),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
      child: Row(
        children: [
          Image.asset('assets/images/Lloopin.png', height: 34),
          const Spacer(),
          IconButton(
            tooltip: 'Search',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SearchPage()),
            ),
            icon: const Icon(Icons.search_rounded),
          ),
          IconButton(
            tooltip: 'Settings',
            onPressed: () {},
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String title, String action) {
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
            onPressed: () {},
            child: Text(
              action,
              style: const TextStyle(color: AppColors.muted),
            ),
          ),
        ],
      ),
    );
  }

  Widget _featured() {
    return SizedBox(
      height: 190,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        scrollDirection: Axis.horizontal,
        children: [
          _featuredCard(
            'Malayalam Essentials',
            'A place to start',
            Icons.music_note_rounded,
          ),
          _featuredCard(
            'Night Drive',
            'Neon lights. Good music.',
            Icons.nightlight_round,
          ),
          _featuredCard(
            'Loopin Mix',
            'Your music, your loop.',
            Icons.all_inclusive_rounded,
          ),
        ],
      ),
    );
  }

  Widget _featuredCard(String title, String subtitle, IconData icon) {
    return Container(
      width: 285,
      margin: const EdgeInsets.only(right: 12),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          colors: [
            AppColors.surfaceElevated,
            AppColors.surface,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: Colors.white10),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -12,
            bottom: -18,
            child: Icon(
              icon,
              size: 120,
              color: AppColors.accent.withOpacity(.13),
            ),
          ),
          Column(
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
              Text(
                subtitle,
                style: const TextStyle(color: AppColors.muted),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _languageRow() {
    return SizedBox(
      height: 105,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        scrollDirection: Axis.horizontal,
        itemCount: _languages.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, index) {
          final item = _languages[index];
          return GestureDetector(
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => SearchPage(initialQuery: item.$1),
              ),
            ),
            child: Container(
              width: 88,
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Colors.white10),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(item.$2, color: AppColors.accent),
                  const SizedBox(height: 8),
                  Text(
                    item.$1,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _moodRow() {
    return SizedBox(
      height: 130,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        scrollDirection: Axis.horizontal,
        itemCount: _moods.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, index) {
          final mood = _moods[index];
          return Container(
            width: 150,
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Icon(
                  index.isEven
                      ? Icons.auto_awesome_rounded
                      : Icons.headphones_rounded,
                  color: AppColors.accent,
                ),
                const SizedBox(height: 10),
                Text(
                  mood.$1,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  mood.$2,
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _artistsRow() {
    const artists = [
      'A. R. Rahman',
      'Anirudh',
      'Sushin Shyam',
      'Vineeth Sreenivasan',
      'Shaan Rahman',
    ];

    return SizedBox(
      height: 125,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        scrollDirection: Axis.horizontal,
        itemCount: artists.length,
        separatorBuilder: (_, __) => const SizedBox(width: 18),
        itemBuilder: (_, index) {
          return GestureDetector(
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => SearchPage(initialQuery: artists[index]),
              ),
            ),
            child: SizedBox(
              width: 76,
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 34,
                    backgroundColor: AppColors.surfaceElevated,
                    child: Icon(
                      Icons.person_rounded,
                      color: index == 0 ? AppColors.accent : Colors.white54,
                      size: 30,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    artists[index],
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
              'Your recently played songs will appear here.',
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
    await _audio.playSong(song, context: contextSongs);
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const MusicPlayerPage(),
      ),
    );
  }
}
