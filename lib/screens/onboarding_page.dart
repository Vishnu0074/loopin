import 'dart:math' as math;

import 'package:flutter/material.dart';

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
        duration: const Duration(milliseconds: 420),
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
      body: Stack(
        children: [
          Positioned(
            top: -120,
            right: -90,
            child: IgnorePointer(
              child: Container(
                width: 320,
                height: 320,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      palette.accent.withValues(alpha: 0.10),
                      palette.accent.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(28, 14, 20, 4),
                      child: Row(
                        children: [
                          Text(
                            'LOOPIN',
                            style: TextStyle(
                              color: palette.accent,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 2.6,
                            ),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: widget.onComplete,
                            style: TextButton.styleFrom(
                              foregroundColor: palette.muted,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                            ),
                            child: const Text(
                              'Skip',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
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
                          _SpatialAudioSlide(),
                          _SharedListeningSlide(),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(28, 12, 28, 28),
                      child: Row(
                        children: [
                          Row(
                            children: List.generate(3, (index) {
                              final active = index == _pageIndex;
                              return AnimatedContainer(
                                duration: const Duration(milliseconds: 280),
                                curve: Curves.easeOutCubic,
                                margin: const EdgeInsets.only(right: 7),
                                width: active ? 22 : 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: active
                                      ? palette.text
                                      : palette.divider,
                                  borderRadius: BorderRadius.circular(3),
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
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 26,
                                vertical: 15,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(28),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _pageIndex == 2
                                      ? 'Get started'
                                      : 'Continue',
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.1,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const Icon(
                                  Icons.arrow_forward_rounded,
                                  size: 16,
                                ),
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
        ],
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
    _WheelEntry('Forgotten', 'A. R. Rahman', [Color(0xFF1E2028), Color(0xFF565E7D)]),
    _WheelEntry('Dreams', 'Billie Eilish', [Color(0xFF141E1B), Color(0xFF3E7B67)]),
    _WheelEntry('Horizon', 'Anirudh Ravichander', [Color(0xFF2B193D), Color(0xFF9E5B7B)]),
    _WheelEntry('Daylight', 'The Weeknd', [Color(0xFF101012), Color(0xFF3B3B44)]),
    _WheelEntry('Cassette', 'Shreya Ghoshal', [Color(0xFF1E2430), Color(0xFF6B7B93)]),
    _WheelEntry('Crimson', 'Sushin Shyam', [Color(0xFF341428), Color(0xFF83385D)]),
    _WheelEntry('Phantom', 'Dua Lipa', [Color(0xFF15202B), Color(0xFF2E6F95)]),
  ];

  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 20),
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
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                'Explore',
                style: TextStyle(
                  color: palette.text,
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1.1,
                ),
              ),
              const Spacer(),
              Icon(Icons.more_horiz_rounded, color: palette.muted, size: 22),
            ],
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final height = constraints.maxHeight;
                final width = constraints.maxWidth;
                final centerY = height / 2;
                final radiusY = (height * 0.45).clamp(130.0, 235.0);
                final curveX = (width * 0.26).clamp(48.0, 118.0);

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

                    items.sort((a, b) => b.absRel.compareTo(a.absRel));

                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (final item in items)
                          if (item.absRel <= 2.85)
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
          const SizedBox(height: 10),
          Text(
            'Music, effortlessly curated.',
            style: TextStyle(
              color: palette.text,
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.7,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Discover artists and tracks that adapt to your taste in real time.',
            style: TextStyle(
              color: palette.muted,
              fontSize: 13.5,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 12),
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
    final angle = rel * 0.43;
    final focus = (1.0 - (absRel / 0.58)).clamp(0.0, 1.0);
    final opacity = (1.0 - absRel * 0.30).clamp(0.12, 1.0);
    final scale = 0.76 + focus * 0.24;
    const discSize = 60.0;

    final y = centerY + math.sin(angle) * radiusY - (discSize / 2) - 8;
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
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            decoration: BoxDecoration(
              color: focus > 0.25
                  ? palette.surface.withValues(alpha: focus * 0.96)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(42),
              boxShadow: focus > 0.35
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.14 * focus),
                        blurRadius: 28,
                        spreadRadius: -4,
                        offset: const Offset(0, 10),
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
                        color: entry.discColors.last.withValues(alpha: 0.24),
                        blurRadius: 14,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: discSize * 0.68,
                        height: discSize * 0.68,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.10),
                            width: 0.8,
                          ),
                        ),
                      ),
                      Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: palette.background.withValues(alpha: 0.9),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.28),
                            width: 1.5,
                          ),
                        ),
                      ),
                    ],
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
                          letterSpacing: -0.2,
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
                if (focus > 0.5)
                  Opacity(
                    opacity: ((focus - 0.5) / 0.5).clamp(0.0, 1.0),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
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

class _SpatialAudioSlide extends StatefulWidget {
  const _SpatialAudioSlide();

  @override
  State<_SpatialAudioSlide> createState() => _SpatialAudioSlideState();
}

class _SpatialAudioSlideState extends State<_SpatialAudioSlide>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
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
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 6),
          Text(
            'Spatial',
            style: TextStyle(
              color: palette.text,
              fontSize: 34,
              fontWeight: FontWeight.w800,
              letterSpacing: -1.1,
            ),
          ),
          Expanded(
            child: Center(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  final angle = _controller.value * 2 * math.pi;
                  const orbitRadius = 104.0;
                  final dotX = math.cos(angle) * orbitRadius;
                  final dotY = math.sin(angle) * (orbitRadius * 0.48);

                  return SizedBox(
                    width: 260,
                    height: 260,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        for (final size in const [240.0, 176.0, 114.0])
                          Container(
                            width: size,
                            height: size,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: palette.divider.withValues(alpha: 0.7),
                                width: 1,
                              ),
                            ),
                          ),
                        Container(
                          width: 68,
                          height: 68,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: palette.surface,
                            border: Border.all(color: palette.divider),
                            boxShadow: [
                              BoxShadow(
                                color: palette.accent.withValues(alpha: 0.16),
                                blurRadius: 28,
                              ),
                            ],
                          ),
                          child: Icon(
                            Icons.surround_sound_rounded,
                            color: palette.accent,
                            size: 30,
                          ),
                        ),
                        Transform.translate(
                          offset: Offset(dotX, dotY),
                          child: Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: palette.accent,
                              boxShadow: [
                                BoxShadow(
                                  color: palette.accent.withValues(alpha: 0.55),
                                  blurRadius: 12,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final tag in const ['8D Sweep', 'Warmth EQ', 'Reverb', 'Ambience'])
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: palette.divider),
                  ),
                  child: Text(
                    tag,
                    style: TextStyle(
                      color: palette.text,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            'Sound that surrounds you.',
            style: TextStyle(
              color: palette.text,
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.7,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Shape your audio in real time with smooth left-to-right motion and studio effects.',
            style: TextStyle(
              color: palette.muted,
              fontSize: 13.5,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}

class _SharedListeningSlide extends StatefulWidget {
  const _SharedListeningSlide();

  @override
  State<_SharedListeningSlide> createState() => _SharedListeningSlideState();
}

class _SharedListeningSlideState extends State<_SharedListeningSlide>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat(reverse: true);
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
      padding: const EdgeInsets.symmetric(horizontal: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 6),
          Text(
            'Together',
            style: TextStyle(
              color: palette.text,
              fontSize: 34,
              fontWeight: FontWeight.w800,
              letterSpacing: -1.1,
            ),
          ),
          Expanded(
            child: Center(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  final pulse = Curves.easeInOut.transform(_controller.value);
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 240,
                        height: 120,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Container(
                              width: 112,
                              height: 2,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    palette.accent.withValues(alpha: 0.15),
                                    palette.accent.withValues(alpha: 0.75),
                                    palette.accent.withValues(alpha: 0.15),
                                  ],
                                ),
                              ),
                            ),
                            Positioned(
                              left: 26,
                              child: _node(
                                palette,
                                Icons.headphones_rounded,
                                scale: 1.0 + pulse * 0.05,
                              ),
                            ),
                            Positioned(
                              right: 26,
                              child: _node(
                                palette,
                                Icons.all_inclusive_rounded,
                                scale: 1.05 - pulse * 0.05,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: palette.background,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: palette.accent.withValues(alpha: 0.45),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: palette.accent,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'SYNCED',
                                    style: TextStyle(
                                      color: palette.accent,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.2,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: palette.surface,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: palette.divider),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.lyrics_outlined,
                              size: 16,
                              color: palette.accent,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Live Lyrics · Loopin Pool · Rooms',
                              style: TextStyle(
                                color: palette.text,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
          Text(
            'Every loop, in sync.',
            style: TextStyle(
              color: palette.text,
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.7,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Listen together in real-time rooms, follow live lyrics, and build your personal Pool.',
            style: TextStyle(
              color: palette.muted,
              fontSize: 13.5,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget _node(AppPalette palette, IconData icon, {required double scale}) {
    return Transform.scale(
      scale: scale,
      child: Container(
        width: 72,
        height: 72,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: palette.surface,
          border: Border.all(color: palette.divider),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.14),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Icon(icon, color: palette.text, size: 26),
      ),
    );
  }
}
