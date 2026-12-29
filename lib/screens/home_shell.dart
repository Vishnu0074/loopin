import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../bloc/library_bloc.dart';
import '../services/playlist_service.dart';
import '../theme/app_theme.dart';
import '../widgets/animated_morphing_eq.dart';
import '../widgets/loopin_snackbar.dart';
import 'discover_page.dart';
import 'home.dart';
import 'library_page.dart';
import 'mini_player.dart';
import 'listen_together_page.dart';

class HomeShell extends StatefulWidget {
  final Map<String, dynamic>? initialPreferences;
  const HomeShell({super.key, this.initialPreferences});
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  bool _isNavCollapsed = false;
  bool _isMiniPlayerExpanded = false;
  late final LibraryBloc _libraryBloc;
  late final PageController _pageController;
  bool _libraryLoaded = false;
  DateTime? _lastBackPressAt;

  @override
  void initState() {
    super.initState();
    _libraryBloc = LibraryBloc(PlaylistService());
    _pageController = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _pageController.dispose();
    _libraryBloc.close();
    super.dispose();
  }

  List<Widget> get _pages => [
    HomePage(initialPreferences: widget.initialPreferences),
    const ListenTogetherPage(),
    const DiscoverPage(),
    const LibraryPage(),
  ];

  void _onTabChanged(int value) {
    if (value == 3 && !_libraryLoaded) {
      _libraryLoaded = true;
      _libraryBloc.add(const LibraryRequested());
    }
    setState(() {
      _index = value;
      _isNavCollapsed = false;
    });
  }

  void _selectTab(int value) {
    _onTabChanged(value);
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        value,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification is ScrollUpdateNotification) {
      final delta = notification.scrollDelta ?? 0;
      if (notification.metrics.pixels <= 16) {
        if (_isNavCollapsed) {
          setState(() => _isNavCollapsed = false);
        }
        return false;
      }
      if (delta > 6 && !_isNavCollapsed) {
        setState(() => _isNavCollapsed = true);
      } else if (delta < -6 && _isNavCollapsed) {
        setState(() => _isNavCollapsed = false);
      }
    }
    return false;
  }

  void _handleBackPress() {
    final now = DateTime.now();
    final last = _lastBackPressAt;
    if (last != null && now.difference(last) <= const Duration(seconds: 2)) {
      SystemNavigator.pop();
      return;
    }
    _lastBackPressAt = now;
    LoopinSnackBar.show(context, 'Press again to close the app.');
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider.value(
      value: _libraryBloc,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          _handleBackPress();
        },
        child: LayoutBuilder(
          builder: (context, constraints) {
            final desktop = constraints.maxWidth >= 900;
            final isWide = constraints.maxWidth >= 1150;
            final content = PageView(
              controller: _pageController,
              physics: desktop
                  ? const NeverScrollableScrollPhysics()
                  : const BouncingScrollPhysics(),
              onPageChanged: _onTabChanged,
              children: _pages
                  .map((page) => _KeepAlivePage(child: page))
                  .toList(),
            );
            if (desktop) {
              return Scaffold(
                body: Row(
                  children: [
                    NavigationRail(
                      extended: isWide,
                      minWidth: 88,
                      minExtendedWidth: 200,
                      selectedIndex: _index,
                      onDestinationSelected: _selectTab,
                      labelType: isWide
                          ? NavigationRailLabelType.none
                          : NavigationRailLabelType.all,
                      leading: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 24,
                          horizontal: 16,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const AnimatedMorphingEq(
                              color: Colors.pinkAccent,
                              size: 30,
                            ),
                            if (isWide) ...[
                              const SizedBox(width: 12),
                              const Text(
                                'Loopin',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.5,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      destinations: const [
                        NavigationRailDestination(
                          icon: Icon(Icons.home_outlined),
                          selectedIcon: Icon(Icons.home_rounded),
                          label: Text('Home'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.headphones_outlined),
                          selectedIcon: Icon(Icons.headphones_rounded),
                          label: Text('Together'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.search_outlined),
                          selectedIcon: Icon(Icons.search_rounded),
                          label: Text('Discover'),
                        ),
                        NavigationRailDestination(
                          icon: Icon(Icons.library_music_outlined),
                          selectedIcon: Icon(Icons.library_music_rounded),
                          label: Text('Library'),
                        ),
                      ],
                    ),
                    const VerticalDivider(
                      width: 1,
                      thickness: 1,
                      color: Colors.white10,
                    ),
                    Expanded(child: content),
                  ],
                ),
                bottomNavigationBar: const MiniPlayer(),
              );
            }
            final bottomInset = MediaQuery.paddingOf(context).bottom;
            final bottomMargin = bottomInset > 0 ? bottomInset + 4 : 14.0;
            final miniPlayerBottom =
                (_isNavCollapsed && !_isMiniPlayerExpanded)
                    ? (bottomMargin - 6).clamp(0.0, double.infinity)
                    : (64.0 + bottomMargin + 6.0);

            return Scaffold(
              body: Stack(
                children: [
                  Positioned.fill(
                    child: NotificationListener<ScrollNotification>(
                      onNotification: _handleScrollNotification,
                      child: content,
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: _FloatingPillNavigationBar(
                      selectedIndex: _index,
                      isCollapsed: _isNavCollapsed,
                      onDestinationSelected: _selectTab,
                      onExpand: () => setState(() => _isNavCollapsed = false),
                    ),
                  ),
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 420),
                    curve: Curves.easeInOutCubic,
                    left: 0,
                    right: 0,
                    bottom: miniPlayerBottom,
                    child: MiniPlayer(
                      onExpandedChanged: (expanded) {
                        if (mounted) {
                          setState(() => _isMiniPlayerExpanded = expanded);
                        }
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _KeepAlivePage extends StatefulWidget {
  final Widget child;
  const _KeepAlivePage({required this.child});

  @override
  State<_KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<_KeepAlivePage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

class _FloatingPillNavigationBar extends StatelessWidget {
  final int selectedIndex;
  final bool isCollapsed;
  final ValueChanged<int> onDestinationSelected;
  final VoidCallback onExpand;

  const _FloatingPillNavigationBar({
    required this.selectedIndex,
    required this.isCollapsed,
    required this.onDestinationSelected,
    required this.onExpand,
  });

  static const _items = [
    _NavItem(
      label: 'Home',
      icon: Icons.home_outlined,
      selectedIcon: Icons.home_rounded,
    ),
    _NavItem(
      label: 'Together',
      icon: Icons.headphones_outlined,
      selectedIcon: Icons.headphones_rounded,
    ),
    _NavItem(
      label: 'Discover',
      icon: Icons.search_outlined,
      selectedIcon: Icons.search_rounded,
    ),
    _NavItem(
      label: 'Library',
      icon: Icons.library_music_outlined,
      selectedIcon: Icons.library_music_rounded,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final bottomMargin = bottomInset > 0 ? bottomInset + 4 : 14.0;
    final palette = context.palette;
    final activeItem = _items[selectedIndex.clamp(0, _items.length - 1)];
    final isLight = palette.brightness == Brightness.light;

    return LayoutBuilder(
      builder: (context, constraints) {
        final expandedWidth = (constraints.maxWidth - 40).clamp(64.0, 420.0);
        final targetWidth = isCollapsed ? 64.0 : expandedWidth;

        return AnimatedAlign(
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeInOutCubic,
          alignment: isCollapsed
              ? Alignment.bottomLeft
              : Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 6, 20, bottomMargin),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 420),
              curve: Curves.easeInOutCubic,
              width: targetWidth,
              height: 64,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(32),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isLight ? 0.12 : 0.45),
                    blurRadius: isLight ? 20 : 24,
                    spreadRadius: 0,
                    offset: const Offset(0, 8),
                  ),
                  BoxShadow(
                    color: palette.accent.withValues(
                      alpha: isLight ? 0.10 : 0.12,
                    ),
                    blurRadius: 20,
                    spreadRadius: -4,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(32),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 0,
                      vertical: isCollapsed ? 0 : 6,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(32),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: isLight
                            ? [
                                palette.surface.withValues(alpha: 0.88),
                                palette.surfaceElevated.withValues(alpha: 0.78),
                              ]
                            : [
                                const Color(0xFF222228).withValues(alpha: 0.45),
                                const Color(0xFF141418).withValues(alpha: 0.30),
                              ],
                      ),
                      border: Border.all(
                        color: isLight
                            ? palette.divider
                            : Colors.white.withValues(alpha: 0.16),
                        width: 1.2,
                      ),
                    ),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 280),
                      switchInCurve: Curves.easeInOutCubic,
                      switchOutCurve: Curves.easeInOutCubic,
                      child: isCollapsed
                          ? Material(
                              key: const ValueKey('collapsed_nav'),
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: onExpand,
                                borderRadius: BorderRadius.circular(32),
                                splashColor: palette.accent.withValues(
                                  alpha: 0.22,
                                ),
                                child: Center(
                                  child: Container(
                                    width: 44,
                                    height: 44,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: palette.accent.withValues(
                                        alpha: 0.18,
                                      ),
                                      border: Border.all(
                                        color: palette.accent.withValues(
                                          alpha: 0.38,
                                        ),
                                        width: 1.2,
                                      ),
                                    ),
                                    child: Icon(
                                      activeItem.selectedIcon,
                                      size: 22,
                                      color: palette.accent,
                                    ),
                                  ),
                                ),
                              ),
                            )
                          : SingleChildScrollView(
                              key: const ValueKey('expanded_nav'),
                              scrollDirection: Axis.horizontal,
                              physics: const NeverScrollableScrollPhysics(),
                              child: SizedBox(
                                width: expandedWidth,
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceEvenly,
                                  children: List.generate(_items.length, (
                                    index,
                                  ) {
                                    final item = _items[index];
                                    final isSelected = selectedIndex == index;
                                    return _PillTabItem(
                                      item: item,
                                      isSelected: isSelected,
                                      onTap: () =>
                                          onDestinationSelected(index),
                                    );
                                  }),
                                ),
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _NavItem {
  final String label;
  final IconData icon;
  final IconData selectedIcon;

  const _NavItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
  });
}

class _PillTabItem extends StatelessWidget {
  final _NavItem item;
  final bool isSelected;
  final VoidCallback onTap;

  const _PillTabItem({
    required this.item,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Tooltip(
      message: item.label,
      waitDuration: const Duration(milliseconds: 600),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(24),
          splashColor: palette.accent.withValues(alpha: 0.18),
          highlightColor: palette.accent.withValues(alpha: 0.08),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.symmetric(
              horizontal: isSelected ? 16 : 10,
              vertical: 8,
            ),
            decoration: BoxDecoration(
              color: isSelected
                  ? palette.accent.withValues(alpha: 0.18)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                color: isSelected
                    ? palette.accent.withValues(alpha: 0.38)
                    : Colors.transparent,
                width: 1.2,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isSelected ? item.selectedIcon : item.icon,
                  size: 22,
                  color: isSelected ? palette.accent : palette.muted,
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutCubic,
                  child: isSelected
                      ? Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Text(
                            item.label,
                            style: TextStyle(
                              color: palette.text,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.3,
                            ),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
