import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/external_link_service.dart';
import '../theme/app_palette.dart';
import '../theme/app_theme.dart';

class OnboardingPage extends StatefulWidget {
  final VoidCallback onComplete;

  const OnboardingPage({super.key, required this.onComplete});

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  final _pageController = PageController();
  int _pageIndex = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _next() {
    if (_pageIndex < 2) {
      _pageController.animateToPage(
        _pageIndex + 1,
        duration: const Duration(milliseconds: 360),
        curve: Curves.easeOutCubic,
      );
    } else {
      widget.onComplete();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final onAccent =
        ThemeData.estimateBrightnessForColor(palette.accent) == Brightness.dark
            ? Colors.white
            : Colors.black;

    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 16, 4),
                  child: Row(
                    children: [
                      Text(
                        'LOOPIN',
                        style: TextStyle(
                          color: palette.accent,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 2.0,
                        ),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: widget.onComplete,
                        style: TextButton.styleFrom(
                          foregroundColor: palette.muted,
                        ),
                        child: const Text(
                          'Skip',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: PageView(
                    controller: _pageController,
                    onPageChanged: (index) =>
                        setState(() => _pageIndex = index),
                    children: const [
                      _ExploreWheelSlide(),
                      _FeaturesSlide(),
                      _CreatorSlide(),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                  child: Row(
                    children: [
                      Row(
                        children: List.generate(3, (index) {
                          final active = index == _pageIndex;
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 240),
                            curve: Curves.easeOutCubic,
                            margin: const EdgeInsets.only(right: 7),
                            width: active ? 24 : 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: active
                                  ? palette.accent
                                  : palette.divider,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          );
                        }),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: _next,
                        style: FilledButton.styleFrom(
                          backgroundColor: palette.accent,
                          foregroundColor: onAccent,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 14,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(24),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _pageIndex == 2 ? 'Get started' : 'Continue',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(Icons.arrow_forward_rounded, size: 17),
                          ],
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

class _WheelEntry {
  final String title;
  final String artist;
  final List<Color> discColors;

  const _WheelEntry(this.title, this.artist, this.discColors);
}

class _ExploreWheelSlide extends StatefulWidget {
  const _ExploreWheelSlide();

  @override
  State<_ExploreWheelSlide> createState() => _ExploreWheelSlideState();
}

class _ExploreWheelSlideState extends State<_ExploreWheelSlide>
    with SingleTickerProviderStateMixin {
  static const _entries = [
    _WheelEntry('Forgotten', 'A. R. Rahman', [Color(0xFF2D3250), Color(0xFF7077A1)]),
    _WheelEntry('Dreams', 'Billie Eilish', [Color(0xFF1F2421), Color(0xFF49A078)]),
    _WheelEntry('Horizon', 'Anirudh Ravichander', [Color(0xFF3A1C71), Color(0xFFD76D77)]),
    _WheelEntry('Daylight', 'The Weeknd', [Color(0xFF111111), Color(0xFF434343)]),
    _WheelEntry('Cassette', 'Shreya Ghoshal', [Color(0xFF2B2D42), Color(0xFF8D99AE)]),
    _WheelEntry('Crimson', 'Sushin Shyam', [Color(0xFF4A1942), Color(0xFF893168)]),
    _WheelEntry('Phantom', 'Dua Lipa', [Color(0xFF1B262C), Color(0xFF3282B8)]),
  ];

  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                'Explore',
                style: TextStyle(
                  color: palette.text,
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                ),
              ),
              const Spacer(),
              Icon(Icons.more_horiz_rounded, color: palette.muted),
            ],
          ),
          const SizedBox(height: 6),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final height = constraints.maxHeight;
                final width = constraints.maxWidth;
                final centerY = height / 2;
                final radiusY = (height * 0.44).clamp(130.0, 230.0);
                final curveX = (width * 0.24).clamp(48.0, 110.0);

                return AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) {
                    final total = _entries.length;
                    final progress = _controller.value * total;
                    final items = <({int index, double rel, double absRel})>[];

                    for (var i = 0; i < total; i++) {
                      var rel = (i - progress) % total;
                      if (rel > total / 2) rel -= total;
                      if (rel < -total / 2) rel += total;
                      items.add((index: i, rel: rel, absRel: rel.abs()));
                    }

                    // Paint outer items first so the focused center pill sits on top.
                    items.sort((a, b) => b.absRel.compareTo(a.absRel));

                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (final item in items)
                          if (item.absRel <= 2.9)
                            _buildWheelRow(
                              palette: palette,
                              entry: _entries[item.index],
                              rel: item.rel,
                              absRel: item.absRel,
                              centerY: centerY,
                              radiusY: radiusY,
                              curveX: curveX,
                              maxWidth: width,
                            ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Music that moves with you.',
            style: TextStyle(
              color: palette.text,
              fontSize: 20,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Discover artists, mixes, and tracks tailored to your listening.',
            style: TextStyle(
              color: palette.muted,
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _buildWheelRow({
    required AppPalette palette,
    required _WheelEntry entry,
    required double rel,
    required double absRel,
    required double centerY,
    required double radiusY,
    required double curveX,
    required double maxWidth,
  }) {
    final angle = rel * 0.44;
    final focus = (1.0 - (absRel / 0.65)).clamp(0.0, 1.0);
    final opacity = (1.0 - absRel * 0.28).clamp(0.14, 1.0);
    final scale = 0.78 + focus * 0.22;
    final discSize = 62.0;

    final y = centerY + math.sin(angle) * radiusY - (discSize / 2);
    final x = (1.0 - math.cos(angle)) * curveX;

    return Positioned(
      top: y,
      left: x,
      width: (maxWidth - x).clamp(180.0, maxWidth),
      child: Opacity(
        opacity: opacity,
        child: Transform.scale(
          scale: scale,
          alignment: Alignment.centerLeft,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: focus > 0.2
                  ? palette.surface.withValues(alpha: focus * 0.95)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(40),
              border: focus > 0.2
                  ? Border.all(
                      color: palette.divider.withValues(alpha: focus),
                    )
                  : null,
              boxShadow: focus > 0.35
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.16 * focus),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              children: [
                Container(
                  width: discSize,
                  height: discSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: entry.discColors,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: entry.discColors.last.withValues(alpha: 0.28),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Center(
                    child: Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: palette.background.withValues(alpha: 0.85),
                        border: Border.all(color: Colors.white24, width: 1.5),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        entry.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.text,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        entry.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.muted,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                if (focus > 0.45)
                  Opacity(
                    opacity: ((focus - 0.45) / 0.55).clamp(0.0, 1.0),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: palette.surfaceElevated,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: palette.divider),
                      ),
                      child: Text(
                        'Play',
                        style: TextStyle(
                          color: palette.text,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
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

class _FeaturesSlide extends StatelessWidget {
  const _FeaturesSlide();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    const features = [
      (
        Icons.surround_sound_rounded,
        '3D Audio & Effects',
        'Smooth left-to-right spatial sweep, warm EQ, reverb, and ambience.',
      ),
      (
        Icons.headphones_rounded,
        'Listen Together',
        'Host or join live rooms and keep playback synced with friends.',
      ),
      (
        Icons.lyrics_outlined,
        'Synced Lyrics & Pool',
        'Follow live verses and build your own infinite Loopin Pool.',
      ),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 16),
          Text(
            'Built for listening',
            style: TextStyle(
              color: palette.text,
              fontSize: 30,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Everything you need, kept calm and minimal.',
            style: TextStyle(color: palette.muted, fontSize: 14),
          ),
          const Spacer(),
          for (var i = 0; i < features.length; i++) ...[
            if (i > 0) const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: palette.divider),
              ),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: palette.accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(features[i].$1, color: palette.accent, size: 22),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          features[i].$2,
                          style: TextStyle(
                            color: palette.text,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          features[i].$3,
                          style: TextStyle(
                            color: palette.muted,
                            fontSize: 12.5,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          const Spacer(flex: 2),
        ],
      ),
    );
  }
}

class _CreatorSlide extends StatelessWidget {
  const _CreatorSlide();

  static const _socials = [
    (
      Icons.code_rounded,
      'GitHub',
      'github.com/Vishnu0074',
      'https://github.com/Vishnu0074',
    ),
    (
      Icons.auto_awesome_rounded,
      'Loopin Source',
      'github.com/Vishnu0074/loopin',
      'https://github.com/Vishnu0074/loopin',
    ),
    (
      Icons.work_outline_rounded,
      'LinkedIn',
      'linkedin.com/in/vishnu0074',
      'https://www.linkedin.com/in/vishnu0074',
    ),
    (
      Icons.camera_alt_outlined,
      'Instagram',
      '@vishnu0074',
      'https://www.instagram.com/vishnu0074',
    ),
    (
      Icons.alternate_email_rounded,
      'X (Twitter)',
      '@vishnu0074',
      'https://x.com/vishnu0074',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 16),
          Text(
            'Crafted by Vishnu',
            style: TextStyle(
              color: palette.text,
              fontSize: 30,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Designed and built independently. Connect below.',
            style: TextStyle(color: palette.muted, fontSize: 14),
          ),
          const SizedBox(height: 22),
          Expanded(
            child: ListView.separated(
              itemCount: _socials.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final item = _socials[index];
                return Material(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => ExternalLinkService.open(context, item.$4),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: palette.divider),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: palette.accent.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              item.$1,
                              color: palette.accent,
                              size: 19,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.$2,
                                  style: TextStyle(
                                    color: palette.text,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  item.$3,
                                  style: TextStyle(
                                    color: palette.muted,
                                    fontSize: 12,
                                    decoration: TextDecoration.underline,
                                    decorationColor: palette.muted.withValues(
                                      alpha: 0.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.open_in_new_rounded,
                            size: 17,
                            color: palette.muted,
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
      ),
    );
  }
}
