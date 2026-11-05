import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../bloc/library_bloc.dart';
import '../services/playlist_service.dart';

import 'discover_page.dart';
import 'home.dart';
import 'library_page.dart';
import 'mini_player.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _index = 0;
  LibraryBloc? _libraryBloc;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The bloc is owned by the child provider; the resume hook is dispatched
    // from the content subtree instead (see _HomeShellContent).
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  static const _pages = <Widget>[
    HomePage(),
    DiscoverPage(),
    LibraryPage(),
  ];

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => LibraryBloc(PlaylistService())..add(const LibraryRequested()),
      child: _HomeShellContent(index: _index, onIndexChanged: (value) => setState(() => _index = value)),
    );
  }
}

class _HomeShellContent extends StatelessWidget {
  final int index;
  final ValueChanged<int> onIndexChanged;
  const _HomeShellContent({required this.index, required this.onIndexChanged});

  static const _pages = <Widget>[HomePage(), DiscoverPage(), LibraryPage()];

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _libraryBloc?.add(const LibraryRefreshed());
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) {
        final bloc = LibraryBloc(PlaylistService())..add(const LibraryRequested());
        _libraryBloc = bloc;
        return bloc;
      },
      child: _HomeShellContent(index: _index, onIndexChanged: (value) => setState(() => _index = value)),
    );
  }
}

class _HomeShellContent extends StatelessWidget {
  final int index;
  final ValueChanged<int> onIndexChanged;
  const _HomeShellContent({required this.index, required this.onIndexChanged});

  static const _pages = <Widget>[HomePage(), DiscoverPage(), LibraryPage()];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final desktop = constraints.maxWidth >= 900;
      final isWide = constraints.maxWidth >= 1150;
      final content = IndexedStack(index: index, children: _pages);
      if (desktop) {
        return Scaffold(
          body: Row(children: [
            NavigationRail(
              extended: isWide,
              minWidth: 88,
              minExtendedWidth: 200,
              selectedIndex: index,
              onDestinationSelected: onIndexChanged,
              labelType: isWide ? NavigationRailLabelType.none : NavigationRailLabelType.all,
              leading: Padding(
                padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.graphic_eq_rounded, color: Colors.pinkAccent, size: 30),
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
                NavigationRailDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: Text('Home')),
                NavigationRailDestination(icon: Icon(Icons.explore_outlined), selectedIcon: Icon(Icons.explore_rounded), label: Text('Discover')),
                NavigationRailDestination(icon: Icon(Icons.library_music_outlined), selectedIcon: Icon(Icons.library_music_rounded), label: Text('Library')),
              ],
            ),
            const VerticalDivider(width: 1, thickness: 1, color: Colors.white10),
            Expanded(child: content),
          ]),
          bottomNavigationBar: const MiniPlayer(),
        );
      }
      return Scaffold(
        body: content,
        bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
          const MiniPlayer(),
          NavigationBar(selectedIndex: index, onDestinationSelected: onIndexChanged, destinations: const [
            NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Home'),
            NavigationDestination(icon: Icon(Icons.explore_outlined), selectedIcon: Icon(Icons.explore_rounded), label: 'Discover'),
            NavigationDestination(icon: Icon(Icons.library_music_outlined), selectedIcon: Icon(Icons.library_music_rounded), label: 'Library'),
          ]),
        ]),
      );
    });
  }
}
