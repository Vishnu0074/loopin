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

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  late final LibraryBloc _libraryBloc;
  bool _libraryLoaded = false;

  @override
  void initState() {
    super.initState();
    _libraryBloc = LibraryBloc(PlaylistService());
  }

  @override
  void dispose() {
    _libraryBloc.close();
    super.dispose();
  }

  static const _pages = <Widget>[HomePage(), DiscoverPage(), LibraryPage()];

  void _selectTab(int value) {
    if (value == 2 && !_libraryLoaded) {
      _libraryLoaded = true;
      _libraryBloc.add(const LibraryRequested());
    }
    setState(() => _index = value);
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider.value(
      value: _libraryBloc,
      child: LayoutBuilder(builder: (context, constraints) {
        final desktop = constraints.maxWidth >= 900;
        final isWide = constraints.maxWidth >= 1150;
        final content = IndexedStack(index: _index, children: _pages);
        if (desktop) {
          return Scaffold(
            body: Row(children: [
              NavigationRail(
                extended: isWide,
                minWidth: 88,
                minExtendedWidth: 200,
                selectedIndex: _index,
                onDestinationSelected: _selectTab,
                labelType: isWide ? NavigationRailLabelType.none : NavigationRailLabelType.all,
                leading: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.graphic_eq_rounded, color: Colors.pinkAccent, size: 30),
                    if (isWide) ...[
                      const SizedBox(width: 12),
                      const Text('Loopin', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 1.5, color: Colors.white)),
                    ],
                  ]),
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
            NavigationBar(selectedIndex: _index, onDestinationSelected: _selectTab, destinations: const [
              NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Home'),
              NavigationDestination(icon: Icon(Icons.explore_outlined), selectedIcon: Icon(Icons.explore_rounded), label: 'Discover'),
              NavigationDestination(icon: Icon(Icons.library_music_outlined), selectedIcon: Icon(Icons.library_music_rounded), label: 'Library'),
            ]),
          ]),
        );
      }),
    );
  }
}
