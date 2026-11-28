import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class FeaturesPage extends StatelessWidget {
  const FeaturesPage({super.key});

  static const _groups = <_FeatureGroup>[
    _FeatureGroup(
      title: 'Find your next favourite',
      subtitle: 'Explore music in the way that feels natural to you.',
      features: [
        _FeatureItem(Icons.search_rounded, 'Smart search',
            'Search for songs, artists and albums, then continue exploring from your results.'),
        _FeatureItem(Icons.explore_rounded, 'Discover',
            'Browse music through curated picks, categories and artwork-led collections.'),
        _FeatureItem(Icons.language_rounded, 'Languages & moods',
            'Explore Malayalam, Hindi, Tamil, Telugu and English music, or choose a mood.'),
        _FeatureItem(Icons.mic_external_on_rounded, 'Artist discovery',
            'Jump into tracks from popular artists and keep discovering related music.'),
      ],
    ),
    _FeatureGroup(
      title: 'Make listening yours',
      subtitle: 'A player with the controls and context close at hand.',
      features: [
        _FeatureItem(Icons.play_circle_fill_rounded, 'Music player',
            'Enjoy playback with track artwork, transport controls and a dedicated now-playing view.'),
        _FeatureItem(Icons.queue_music_rounded, 'Queue control',
            'See what is coming next, move tracks around and choose what plays next.'),
        _FeatureItem(Icons.lyrics_rounded, 'Lyrics',
            'Follow along with lyrics from the player when they are available for a track.'),
        _FeatureItem(Icons.favorite_rounded, 'Your library',
            'Keep liked songs and playlists together so your favourites are easy to revisit.'),
        _FeatureItem(Icons.graphic_eq_rounded, 'Audio settings',
            'Adjust available playback quality and audio options, including balance, mono and equalizer controls.'),
      ],
    ),
    _FeatureGroup(
      title: 'Your listening, over time',
      subtitle: 'Pick up where you left off and see your listening habits.',
      features: [
        _FeatureItem(Icons.history_rounded, 'Listening history',
            'Revisit recently played tracks and return to music you heard earlier.'),
        _FeatureItem(Icons.insights_rounded, 'Listening insights',
            'See listening time, daily activity, top tracks and your listening streak.'),
        _FeatureItem(Icons.widgets_rounded, 'Home widget',
            'Bring a snapshot of your listening activity to your device home screen where supported.'),
      ],
    ),
    _FeatureGroup(
      title: 'Listen together',
      subtitle: 'Connect your listening experience across devices.',
      features: [
        _FeatureItem(Icons.devices_rounded, 'Sync',
            'Use Loopin’s Sync experience to connect supported devices on your network.'),
        _FeatureItem(Icons.headphones_rounded, 'Listen Together',
            'Join shared listening experiences with other Loopin users.'),
        _FeatureItem(Icons.cloud_sync_rounded, 'Optional account sync',
            'Sign in to use account-based features such as syncing favourites and listening activity.'),
      ],
    ),
    _FeatureGroup(
      title: 'Make Loopin feel like yours',
      subtitle: 'Small details that make the app more comfortable to use.',
      features: [
        _FeatureItem(Icons.palette_outlined, 'Themes',
            'Choose the original Loopin look, AMOLED, Light, Neutral or Mood from Settings.'),
        _FeatureItem(Icons.devices_other_rounded, 'Cross-platform experience',
            'Loopin is built to bring its music experience to supported mobile, web and desktop environments. Some features depend on platform capabilities.'),
        _FeatureItem(Icons.person_outline_rounded, 'Optional profile',
            'Use Loopin without signing in, or sign in when you want account-based features.'),
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).extension<_UnusedPalette>();
    return Scaffold(
      appBar: AppBar(title: const Text('Explore Loopin')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
            children: [
              _hero(context),
              const SizedBox(height: 28),
              for (final group in _groups) ...[
                _group(context, group),
                const SizedBox(height: 24),
              ],
              _footnote(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _hero(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: AppColors.divider),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.accent.withValues(alpha: 0.16),
            AppColors.surface,
            AppColors.surfaceElevated,
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(Icons.graphic_eq_rounded,
                color: AppColors.accent, size: 30),
          ),
          const SizedBox(height: 18),
          Text('More than just play',
              style: textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w800,
                letterSpacing: -0.7,
              )),
          const SizedBox(height: 8),
          Text(
            'Discover music, shape your queue, keep your favourites close and make every listening session your own.',
            style: textTheme.bodyLarge?.copyWith(
              color: AppColors.muted,
              height: 1.55,
            ),
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: const [
              _PlatformPill(label: 'Mobile'),
              _PlatformPill(label: 'Web'),
              _PlatformPill(label: 'Desktop'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _group(BuildContext context, _FeatureGroup group) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(group.title,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                )),
        const SizedBox(height: 4),
        Text(group.subtitle,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: AppColors.muted,
                )),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.divider),
          ),
          child: Column(
            children: [
              for (var i = 0; i < group.features.length; i++) ...[
                _featureTile(group.features[i]),
                if (i != group.features.length - 1)
                  const Divider(height: 1, indent: 64, color: AppColors.divider),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _featureTile(_FeatureItem feature) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(feature.icon, color: AppColors.accent, size: 21),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(feature.title,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(feature.description,
                    style: const TextStyle(
                      color: AppColors.muted,
                      height: 1.45,
                      fontSize: 13,
                    )),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _footnote(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(18),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded,
              color: AppColors.muted, size: 19),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Feature availability can vary by platform, device, account status and whether a feature is supported for the current track or session.',
              style: TextStyle(
                color: AppColors.muted,
                fontSize: 12,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FeatureGroup {
  final String title;
  final String subtitle;
  final List<_FeatureItem> features;

  const _FeatureGroup({
    required this.title,
    required this.subtitle,
    required this.features,
  });
}

class _FeatureItem {
  final IconData icon;
  final String title;
  final String description;

  const _FeatureItem(this.icon, this.title, this.description);
}

class _PlatformPill extends StatelessWidget {
  final String label;
  const _PlatformPill({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: AppColors.divider),
      ),
      child: Text(label,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
    );
  }
}
