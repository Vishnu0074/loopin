import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';

import '../models/song.dart';
import '../services/audio_service.dart';
import '../services/app_storage.dart';
import '../services/debug_log_service.dart';
import '../services/lyrics_search_service.dart';
import '../services/youtube_music_catalog.dart';
import '../services/local_music_store.dart';
import '../services/recommendation_service.dart';
import '../services/smart_search_service.dart';
import '../theme/app_theme.dart';
import '../services/youtube_music_service.dart';
import 'music_player_page.dart';
import 'debug_console_page.dart';
import '../widgets/loopin_snackbar.dart';
import '../widgets/song_queue_menu.dart';

class DiscoverPage extends StatefulWidget {
  final String? initialQuery;

  const DiscoverPage({super.key, this.initialQuery});

  @override
  State<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends State<DiscoverPage> {
  final _controller = TextEditingController();
  final _searchFocusNode = FocusNode();
  final _searchTapRegionGroup = Object();
  final _api = YouTubeMusicCatalog();
  final _audio = GlobalAudioService();
  final _recommendations = RecommendationService();
  final MusicSearchProvider _smartSearch = SmartSearchService();
  final _lyricsSearch = LyricsSearchService();
  final _storage = AppStorage();
  final _log = LoopinDebugLogService.instance;

  List<Song> _suggestedSongs = const [];
  bool _loadingSuggestions = false;
  String? _suggestionError;

  List<Song> _songs = const [];
  bool _loading = false;
  String? _error;
  String? _openingId;
  int _searchGeneration = 0;
  bool _v2SearchEnabled = false;
  bool _smartDiscoverLoaded = false;
  bool _loadingSearchSuggestions = false;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _usingFallback = false;
  int _searchPage = 1;
  int _suggestionGeneration = 0;
  String? _continuationToken;
  Timer? _searchDebounce;
  List<String> _searchHistory = const [];
  List<String> _querySuggestions = const [];
  List<Song> _instantSongs = const [];
  bool _showSuggestionsPanel = false;
  List<YouTubeMusicEntity> _searchEntities = const [];
  Set<String> _lyricsMatchIds = const {};
  Map<String, String> _youtubeVideoIds = const {};
  YouTubeMusicEntity? _selectedEntity;

  static const _searchHistoryKey = 'home_search_history';
  static const _quickSearches = [
    'Malayalam hits',
    'A. R. Rahman',
    'Anirudh',
    'Vineeth Sreenivasan',
    'lofi',
    'romantic songs',
  ];

  @override
  void initState() {
    super.initState();
    _controller.text = widget.initialQuery ?? '';
    _searchFocusNode.addListener(_onSearchFocusChanged);
    unawaited(_initializePage());
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchFocusNode.removeListener(_onSearchFocusChanged);
    _searchFocusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _onSearchFocusChanged() {
    if (!mounted) return;
    if (_searchFocusNode.hasFocus &&
        _songs.isEmpty &&
        !_loading &&
        _searchEntities.isEmpty) {
      setState(() => _showSuggestionsPanel = true);
    }
  }

  void _closeSuggestionsPanel() {
    _searchFocusNode.unfocus();
    if (_showSuggestionsPanel) {
      setState(() => _showSuggestionsPanel = false);
    }
  }

  void _fillSearchQuery(String query) {
    _controller.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
    _onQueryChanged(query);
    _searchFocusNode.requestFocus();
  }

  Future<void> _initializePage() async {
    await _loadSearchHistory();
    if (!mounted) return;
    if (_controller.text.trim().isNotEmpty) {
      await _load(_controller.text);
    } else {
      await _loadSuggestions();
    }
  }

  Future<void> _loadSearchHistory() async {
    try {
      final raw = await _storage.read(key: _searchHistoryKey);
      if (raw == null || raw.isEmpty || !mounted) return;
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        setState(() {
          _searchHistory = decoded
              .map((item) => item.toString().trim())
              .where((item) => item.isNotEmpty)
              .take(10)
              .toList();
        });
      }
    } catch (error) {
      _log.warning('Could not load search history: $error');
    }
  }

  Future<void> _saveSearchHistory(String query) async {
    final clean = query.trim();
    if (clean.isEmpty) return;
    final next = <String>[
      clean,
      ..._searchHistory.where(
        (item) => item.toLowerCase() != clean.toLowerCase(),
      ),
    ].take(10).toList();
    if (mounted) setState(() => _searchHistory = next);
    try {
      await _storage.write(key: _searchHistoryKey, value: jsonEncode(next));
    } catch (error) {
      _log.warning('Could not save search history: $error');
    }
  }

  Future<void> _removeSearchHistory(String query) async {
    final next = _searchHistory
        .where((item) => item.toLowerCase() != query.toLowerCase())
        .toList();
    if (mounted) setState(() => _searchHistory = next);
    try {
      await _storage.write(key: _searchHistoryKey, value: jsonEncode(next));
    } catch (error) {
      _log.warning('Could not update search history: $error');
    }
  }

  void _onQueryChanged(String query) {
    ++_searchGeneration;
    _searchDebounce?.cancel();
    final requestId = ++_suggestionGeneration;
    final clean = query.trim();

    setState(() {
      if (_selectedEntity?.title != clean) _selectedEntity = null;
      _songs = const [];
      _searchEntities = const [];
      _loading = false;
      _error = null;
      _hasMore = false;
      _loadingMore = false;
      _usingFallback = false;
      _lyricsMatchIds = const {};
      _showSuggestionsPanel = _searchFocusNode.hasFocus || clean.isNotEmpty;
    });

    if (clean.isEmpty) {
      setState(() {
        _querySuggestions = const [];
        _instantSongs = const [];
        _loadingSearchSuggestions = false;
      });
      return;
    }

    final lower = clean.toLowerCase();
    final historyMatches = _searchHistory
        .where((item) => item.toLowerCase().contains(lower))
        .take(3)
        .toList();
    setState(() {
      _querySuggestions = historyMatches;
      _loadingSearchSuggestions = true;
    });

    _searchDebounce = Timer(const Duration(milliseconds: 280), () async {
      List<String> remoteSuggestions = const [];
      List<Song> instantSongs = const [];

      await Future.wait([
        if (_v2SearchEnabled && clean.length >= 2)
          _smartSearch
              .suggestions(clean)
              .then((value) => remoteSuggestions = value)
              .catchError((error) {
                _log.warning('Smart search suggestions failed: $error');
                return const <String>[];
              }),
        _api
            .searchPage(clean, limit: 6)
            .then((value) => instantSongs = value)
            .catchError((error) {
              _log.warning('Instant search suggestions failed: $error');
              return const <Song>[];
            }),
      ]);

      if (!mounted || requestId != _suggestionGeneration) return;

      final seen = <String>{for (final h in historyMatches) h.toLowerCase()};
      final merged = <String>[...historyMatches];

      if (remoteSuggestions.isNotEmpty) {
        for (final item in remoteSuggestions) {
          if (seen.add(item.toLowerCase())) {
            merged.add(item);
            if (merged.length >= 5) break;
          }
        }
      } else {
        for (final song in instantSongs) {
          for (final candidate in [song.title.trim(), song.artist.trim()]) {
            if (candidate.isEmpty) continue;
            if (seen.add(candidate.toLowerCase())) {
              merged.add(candidate);
              if (merged.length >= 4) break;
            }
          }
          if (merged.length >= 4) break;
        }
      }

      setState(() {
        _querySuggestions = merged;
        _instantSongs = instantSongs;
        _loadingSearchSuggestions = false;
      });
    });
  }

  void _toggleV2Search(bool enabled) {
    _searchDebounce?.cancel();
    ++_suggestionGeneration;
    setState(() {
      _v2SearchEnabled = enabled;
      _querySuggestions = const [];
      _instantSongs = const [];
      _showSuggestionsPanel = false;
      _searchEntities = const [];
      _selectedEntity = null;
      _continuationToken = null;
      _hasMore = false;
      _smartDiscoverLoaded = false;
    });
    if (_controller.text.trim().isNotEmpty) {
      _load(_controller.text);
    } else if (enabled) {
      _loadSmartDiscover();
    } else {
      setState(() {
        _suggestedSongs = const [];
        _suggestionError = null;
      });
      _loadSuggestions();
    }
  }

  Future<void> _loadSuggestions() async {
    if (_loadingSuggestions || _suggestedSongs.isNotEmpty) return;
    if (!mounted) return;
    setState(() {
      _loadingSuggestions = true;
      _suggestionError = null;
    });
    try {
      final songs = await _recommendations.loadDiscoverFeed(limit: 36);
      if (!mounted) return;
      setState(() {
        _suggestedSongs = songs;
        _loadingSuggestions = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _suggestionError = 'Personalized picks are unavailable right now.';
        _loadingSuggestions = false;
      });
    }
  }

  Future<void> _load(String query, {YouTubeMusicEntity? entity}) async {
    final generation = ++_searchGeneration;
    final clean = query.trim();
    if (clean.isEmpty) {
      if (!mounted) return;
      setState(() {
        _songs = const [];
        _error = null;
        _loading = false;
        _searchEntities = const [];
        _selectedEntity = null;
        _lyricsMatchIds = const {};
        _youtubeVideoIds = const {};
      });
      if (_v2SearchEnabled) {
        _loadSmartDiscover();
      } else {
        _loadSuggestions();
      }
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
      _songs = const [];
      _loadingMore = false;
      _searchEntities = const [];
      _lyricsMatchIds = const {};
      _youtubeVideoIds = const {};
      _selectedEntity = entity;
      _searchPage = 1;
      _continuationToken = null;
      _hasMore = false;
      _usingFallback = false;
    });
    try {
      final cached = (await LocalMusicStore().homepageSections())[clean] ??
          const <Song>[];
      if (cached.isNotEmpty && mounted && generation == _searchGeneration) {
        setState(() {
          _songs = cached;
          _loading = false;
        });
      }
    } catch (_) {}
    _searchDebounce?.cancel();
    ++_suggestionGeneration;
    _searchFocusNode.unfocus();
    setState(() {
      _querySuggestions = const [];
      _instantSongs = const [];
      _showSuggestionsPanel = false;
      _loadingSearchSuggestions = false;
    });

    unawaited(_saveSearchHistory(clean));
    FocusManager.instance.primaryFocus?.unfocus();

    try {
      if (_v2SearchEnabled) {
        final page = entity == null
            ? await _smartSearch.search(clean)
            : await _smartSearch.browse(entity);
        List<Song> lyricMatches = const [];
        try {
          lyricMatches = await _lyricsSearch.search(clean);
        } catch (error) {
          _log.warning('Local lyrics search failed: $error');
        }
        if (!mounted || generation != _searchGeneration) return;
        final freshSongs = _mergeSongs(page.songs, lyricMatches);
        final songs = freshSongs.isEmpty
            ? _songs
            : _mergeSongs(freshSongs, _songs);
        if (songs.isNotEmpty) {
          await LocalMusicStore().saveHomepageSection(clean, songs);
        }
        setState(() {
          _songs = songs;
          _searchEntities = page.entities;
          _lyricsMatchIds = {for (final song in lyricMatches) song.id};
          _youtubeVideoIds = page.videoIdsBySongId;
          _continuationToken = page.continuationToken;
          _hasMore = page.continuationToken != null || page.songs.length >= 20;
          _usingFallback = page.usedFallback;
          _loading = false;
        });
      } else {
        // Android and web use the same catalog search contract and two-page
        // result window. Ignore responses from an older query.
        final freshSongs = await _api.search(clean, pages: 2);
        if (!mounted || generation != _searchGeneration) return;
        final songs = freshSongs.isEmpty
            ? _songs
            : [...freshSongs, ..._songs];
        if (songs.isNotEmpty) {
          await LocalMusicStore().saveHomepageSection(clean, songs);
        }
        setState(() {
          _songs = songs;
          _loading = false;
        });
      }
    } catch (error) {
      if (!mounted || generation != _searchGeneration) return;
      _log.warning('Music search failed: $error');
      setState(() {
        _loading = false;
        _error = _songs.isEmpty ? 'We couldn’t load music right now.' : null;
      });
    }
  }

  List<Song> _mergeSongs(List<Song> primary, List<Song> additional) {
    final seen = <String>{};
    return [...primary, ...additional]
        .where((song) => seen.add(song.id))
        .toList();
  }

  Future<void> _loadMore() async {
    if (!_v2SearchEnabled || _loadingMore || !_hasMore) return;
    final generation = _searchGeneration;
    final nextPage = _searchPage + 1;
    setState(() => _loadingMore = true);
    try {
      final entity = _selectedEntity;
      final page = entity == null
          ? await _smartSearch.search(
              _controller.text.trim(),
              page: nextPage,
              continuationToken: _continuationToken,
            )
          : await _smartSearch.browse(
              entity,
              page: nextPage,
              continuationToken: _continuationToken,
            );
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _songs = _mergeSongs(_songs, page.songs);
        _searchEntities = [
          ..._searchEntities,
          ...page.entities.where(
            (entity) => !_searchEntities.any(
              (existing) => existing.browseId == entity.browseId,
            ),
          ),
        ];
        _youtubeVideoIds = {
          ..._youtubeVideoIds,
          ...page.videoIdsBySongId,
        };
        _continuationToken = page.continuationToken;
        _searchPage = nextPage;
        _hasMore = page.continuationToken != null || page.songs.length >= 20;
        _usingFallback = _usingFallback || page.usedFallback;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted || generation != _searchGeneration) return;
      _log.warning('Could not load more search results: $error');
      setState(() => _loadingMore = false);
      LoopinSnackBar.show(
        context,
        'Could not load more results. Try again.',
        type: LoopinSnackBarType.error,
      );
    }
  }

  Future<void> _loadSmartDiscover() async {
    final generation = ++_searchGeneration;
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
      _songs = const [];
    });
    try {
      final songs = await _smartSearch.discover();
      if (!mounted || generation != _searchGeneration) return;
      if (songs.isNotEmpty) {
        setState(() {
          _suggestedSongs = songs;
          _smartDiscoverLoaded = true;
          _loading = false;
          _loadingSuggestions = false;
          _suggestionError = null;
        });
        return;
      }
    } catch (error) {
      _log.warning('YouTube Music discovery failed: $error');
    }

    try {
      final fallback = await _recommendations.loadDiscoverFeed(limit: 36);
      if (!mounted || generation != _searchGeneration) return;
      setState(() {
        _suggestedSongs = fallback;
        _smartDiscoverLoaded = false;
        _loading = false;
        _loadingSuggestions = false;
        _suggestionError = fallback.isEmpty
            ? 'Personalized picks are unavailable right now.'
            : null;
      });
    } catch (error) {
      if (!mounted || generation != _searchGeneration) return;
      _log.warning('Discover fallback failed: $error');
      setState(() {
        _smartDiscoverLoaded = false;
        _loading = false;
        _loadingSuggestions = false;
        _suggestionError = 'Music discovery is unavailable right now.';
      });
    }
  }

  Future<void> _indexLyrics(Song song) async {
    try {
      await _lyricsSearch.indexSong(
        song,
        youtubeVideoId: _youtubeVideoIds[song.id],
      );
    } catch (error) {
      _log.info('Could not index lyrics for ${song.title}: $error');
    }
  }

  Future<void> _play(Song song) async {
    setState(() => _openingId = song.id);
    unawaited(_indexLyrics(song));
    // Search results are discovery input, not a playlist. Let the backend
    // build Up Next from listening history, top repeats and track metadata.
    _audio.playSong(song).catchError((e) {
      if (mounted) {
        final msg = e
            .toString()
            .replaceFirst('Bad state: ', '')
            .replaceFirst('Exception: ', '');
        LoopinSnackBar.show(
          context,
          msg.isNotEmpty
              ? msg
              : 'This track could not be played. Try another one.',
          type: LoopinSnackBarType.error,
        );
      }
    });

    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => MusicPlayerPage(initialSong: song)),
    );

    if (mounted) setState(() => _openingId = null);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Discover'),
        actions: [
          IconButton(
            tooltip: 'Diagnostics',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const DebugConsolePage()),
            ),
            icon: const Icon(Icons.bug_report_outlined),
          ),
          IconButton(
            tooltip: 'Queue',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const MusicPlayerPage()),
            ),
            icon: const Icon(Icons.queue_music_rounded),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final isDesktop = width >= 900;
          final columns = width >= 1350
              ? 4
              : (width >= 900 ? 3 : (width >= 560 ? 3 : 2));
          final horizontalPadding = isDesktop ? 32.0 : 16.0;

          return RefreshIndicator(
            onRefresh: () => _load(_controller.text),
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(child: _hero(horizontalPadding)),
                SliverToBoxAdapter(
                  child: _searchBox(horizontalPadding, isDesktop),
                ),
                if (_controller.text.trim().isEmpty && !_loading) ...[
                  SliverToBoxAdapter(
                    child: _personalizedSection(horizontalPadding),
                  ),
                  if (_suggestedSongs.isEmpty && !_loadingSuggestions)
                    SliverToBoxAdapter(
                      child: _quickSearchSection(horizontalPadding),
                    ),
                ],
                if (!_loading && _usingFallback && _songs.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPadding,
                        0,
                        horizontalPadding,
                        12,
                      ),
                      child: Text(
                        'YouTube Music is unavailable; showing catalog results.',
                        style: TextStyle(color: AppColors.muted, fontSize: 12),
                      ),
                    ),
                  ),
                if (!_loading && _searchEntities.isNotEmpty)
                  SliverToBoxAdapter(
                    child: _searchEntitiesSection(horizontalPadding),
                  ),
                if (_loading)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_error != null)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _emptyState(
                      icon: Icons.cloud_off_rounded,
                      title: 'Nothing loaded',
                      message: _error!,
                      action: 'View diagnostics',
                      onAction: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const DebugConsolePage(),
                        ),
                      ),
                    ),
                  )
                else if (_songs.isEmpty &&
                    _searchEntities.isEmpty &&
                    _controller.text.trim().isNotEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _emptyState(
                      icon: Icons.music_note_rounded,
                      title: 'Find your next repeat',
                      message:
                          'Search for a song, artist or album and build your listening queue.',
                    ),
                  )
                else if (_songs.isEmpty &&
                    _searchEntities.isNotEmpty &&
                    _controller.text.trim().isNotEmpty)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(
                        child: Text('Choose an artist, album or playlist.'),
                      ),
                    ),
                  )
                else if (_songs.isNotEmpty)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      horizontalPadding,
                      4,
                      horizontalPadding,
                      20,
                    ),
                    sliver: SliverMasonryGrid.count(
                      crossAxisCount: columns,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childCount: _songs.length,
                      itemBuilder: (context, index) =>
                          _songCard(_songs[index], index),
                    ),
                  ),
                if (!_loading && _hasMore && _songs.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPadding,
                        4,
                        horizontalPadding,
                        20,
                      ),
                      child: Center(
                        child: OutlinedButton(
                          onPressed: _loadingMore ? null : _loadMore,
                          child: _loadingMore
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Load more'),
                        ),
                      ),
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 120)),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _hero(double horizontalPadding) {
    return Padding(
      padding: EdgeInsets.fromLTRB(horizontalPadding, 8, horizontalPadding, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'What do you want to hear?',
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            'Explore songs, artists and albums. Tap any track to start a queue.',
            style: TextStyle(color: AppColors.muted, height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _searchBox(double horizontalPadding, bool isDesktop) {
    final showSuggestions =
        _showSuggestionsPanel &&
        (_controller.text.trim().isNotEmpty ||
            _loadingSearchSuggestions ||
            _instantSongs.isNotEmpty ||
            _searchHistory.isNotEmpty);

    return Padding(
      padding: EdgeInsets.fromLTRB(horizontalPadding, 0, horizontalPadding, 20),
      child: Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: isDesktop ? 650 : double.infinity,
          ),
          child: TapRegion(
            groupId: _searchTapRegionGroup,
            onTapOutside: (_) {
              if (_showSuggestionsPanel) _closeSuggestionsPanel();
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _controller,
                        focusNode: _searchFocusNode,
                        textInputAction: TextInputAction.search,
                        onTap: () {
                          if (!_showSuggestionsPanel) {
                            setState(() => _showSuggestionsPanel = true);
                          }
                        },
                        onChanged: _onQueryChanged,
                        onSubmitted: _load,
                        decoration: InputDecoration(
                          hintText: 'Search music...',
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: _controller.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Clear',
                                  onPressed: () {
                                    _controller.clear();
                                    _onQueryChanged('');
                                    _load('');
                                  },
                                  icon: const Icon(Icons.close_rounded),
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Semantics(
                      button: true,
                      toggled: _v2SearchEnabled,
                      label: 'YouTube Music smart search',
                      child: Tooltip(
                        message: _v2SearchEnabled
                            ? 'Turn off smart search'
                            : 'Turn on YouTube Music smart search',
                        child: Material(
                          color: _v2SearchEnabled
                              ? AppColors.accent.withValues(alpha: .16)
                              : Colors.white.withValues(alpha: .06),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                              color: _v2SearchEnabled
                                  ? AppColors.accent.withValues(alpha: .55)
                                  : Colors.white.withValues(alpha: .14),
                            ),
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () => _toggleV2Search(!_v2SearchEnabled),
                            child: SizedBox(
                              height: 56,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.auto_awesome_rounded,
                                      size: 17,
                                      color: _v2SearchEnabled
                                          ? AppColors.accent
                                          : Colors.white60,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'V2',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                        color: _v2SearchEnabled
                                            ? AppColors.accent
                                            : Colors.white70,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (showSuggestions) ...[
                  const SizedBox(height: 10),
                  _buildSuggestionsPanel(context),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _querySuggestionRow(String text, {bool isHistory = false}) {
    return InkWell(
      onTap: () {
        _controller.text = text;
        _load(text);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Icon(
              isHistory ? Icons.history_rounded : Icons.search_rounded,
              size: 18,
              color: AppColors.muted,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppColors.text,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (isHistory)
              IconButton(
                tooltip: 'Remove from history',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                icon: Icon(
                  Icons.close_rounded,
                  size: 16,
                  color: AppColors.muted,
                ),
                onPressed: () => _removeSearchHistory(text),
              ),
            IconButton(
              tooltip: 'Fill search',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
              icon: Icon(
                Icons.north_west_rounded,
                size: 16,
                color: AppColors.muted,
              ),
              onPressed: () => _fillSearchQuery(text),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSuggestionsPanel(BuildContext context) {
    final query = _controller.text.trim();
    final panelContent = ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.5,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (query.isEmpty)
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 6),
                itemCount: _searchHistory.length,
                itemBuilder: (_, index) =>
                    _querySuggestionRow(_searchHistory[index], isHistory: true),
              ),
            )
          else if (_loadingSearchSuggestions &&
              _instantSongs.isEmpty &&
              _querySuggestions.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.accent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Searching for "$query"...',
                    style: TextStyle(color: AppColors.muted, fontSize: 13),
                  ),
                ],
              ),
            )
          else if (_instantSongs.isEmpty && _querySuggestions.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'No instant matches for "$query"',
                    style: TextStyle(color: AppColors.muted, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: () => _load(query),
                    icon: const Icon(Icons.travel_explore_rounded, size: 18),
                    label: const Text('Search everywhere on Loopin'),
                  ),
                ],
              ),
            )
          else
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 6),
                children: [
                  for (final suggestion in _querySuggestions)
                    _querySuggestionRow(
                      suggestion,
                      isHistory: _searchHistory.any(
                        (h) => h.toLowerCase() == suggestion.toLowerCase(),
                      ),
                    ),
                  if (_querySuggestions.isNotEmpty && _instantSongs.isNotEmpty)
                    Divider(
                      height: 8,
                      thickness: 0.6,
                      color: AppColors.divider,
                    ),
                  for (final song in _instantSongs)
                    ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 2,
                      ),
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: song.imageUrl.isNotEmpty
                            ? Image.network(
                                song.imageUrl,
                                width: 42,
                                height: 42,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    _coverPlaceholder(),
                              )
                            : _coverPlaceholder(),
                      ),
                      title: Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.text,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.muted,
                          fontSize: 11.5,
                        ),
                      ),
                      trailing: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.accent.withValues(alpha: 0.15),
                        ),
                        child: Icon(
                          Icons.play_arrow_rounded,
                          size: 18,
                          color: AppColors.accent,
                        ),
                      ),
                      onTap: () {
                        if (query.isNotEmpty) {
                          unawaited(_saveSearchHistory(query));
                        }
                        _closeSuggestionsPanel();
                        unawaited(_play(song));
                      },
                    ),
                ],
              ),
            ),
          if (query.isNotEmpty)
            Container(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.25),
                border: Border(
                  top: BorderSide(
                    color: Colors.white.withValues(alpha: 0.08),
                    width: 1,
                  ),
                ),
              ),
              child: InkWell(
                onTap: () => _load(query),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.search_rounded,
                        size: 18,
                        color: AppColors.accent,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'See all results for "$query"',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.text,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: 16,
                        color: AppColors.muted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated.withValues(alpha: 0.54),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.divider, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: kIsWeb
            ? panelContent
            : BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
                child: panelContent,
              ),
      ),
    );
  }

  Widget _coverPlaceholder() {
    return Container(
      width: 42,
      height: 42,
      color: Colors.white10,
      child: Icon(Icons.music_note_rounded, size: 20, color: AppColors.muted),
    );
  }

  Widget _searchEntitiesSection(double horizontalPadding) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        horizontalPadding,
        0,
        horizontalPadding,
        16,
      ),
      child: SizedBox(
        height: 112,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: _searchEntities.length,
          separatorBuilder: (_, __) => const SizedBox(width: 10),
          itemBuilder: (context, index) {
            final entity = _searchEntities[index];
            final label = switch (entity.type) {
              YouTubeMusicEntityType.artist => 'Artist',
              YouTubeMusicEntityType.album => 'Album',
              YouTubeMusicEntityType.playlist => 'Playlist',
            };
            final fallbackIcon = switch (entity.type) {
              YouTubeMusicEntityType.artist => Icons.person_rounded,
              YouTubeMusicEntityType.album => Icons.album_rounded,
              YouTubeMusicEntityType.playlist => Icons.queue_music_rounded,
            };
            final isArtist = entity.type == YouTubeMusicEntityType.artist;
            return SizedBox(
              width: 258,
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Colors.white.withValues(alpha: .08)),
                ),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(18),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      _controller.text = entity.title;
                      _load(entity.title, entity: entity);
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(
                              isArtist ? 36 : 12,
                            ),
                            child: SizedBox(
                              width: 66,
                              height: 66,
                              child: entity.imageUrl.isEmpty
                                  ? ColoredBox(
                                      color: AppColors.accent.withValues(
                                        alpha: .12,
                                      ),
                                      child: Icon(
                                        fallbackIcon,
                                        color: AppColors.accent,
                                        size: 28,
                                      ),
                                    )
                                  : Image.network(
                                      entity.imageUrl,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => ColoredBox(
                                        color: AppColors.accent.withValues(
                                          alpha: .12,
                                        ),
                                        child: Icon(
                                          fallbackIcon,
                                          color: AppColors.accent,
                                          size: 28,
                                        ),
                                      ),
                                    ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  label.toUpperCase(),
                                  style: TextStyle(
                                    color: AppColors.accent,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  entity.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (entity.subtitle.isNotEmpty) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    entity.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: AppColors.muted,
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                            color: Colors.white.withValues(alpha: .45),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _personalizedSection(double horizontalPadding) {
    final songs = _suggestedSongs;
    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= 1350
        ? 4
        : (width >= 900 ? 3 : (width >= 560 ? 3 : 2));
    return Padding(
      padding: EdgeInsets.fromLTRB(horizontalPadding, 0, horizontalPadding, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _smartDiscoverLoaded
                          ? 'Trending on YouTube Music'
                          : 'Picked for you',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      _smartDiscoverLoaded
                          ? 'Discover popular music'
                          : 'Based on what you listen to',
                      style: TextStyle(color: AppColors.muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Refresh suggestions',
                onPressed: _loadingSuggestions || _loading
                    ? null
                    : () {
                        setState(() {
                          _suggestedSongs = const [];
                        });
                        if (_v2SearchEnabled) {
                          _loadSmartDiscover();
                        } else {
                          _smartDiscoverLoaded = false;
                          _loadSuggestions();
                        }
                      },
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          if (_loadingSuggestions && songs.isEmpty)
            const Padding(
              padding: EdgeInsets.all(28),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_suggestionError != null && songs.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                _suggestionError!,
                style: TextStyle(color: AppColors.muted),
              ),
            )
          else if (songs.isNotEmpty) ...[
            const SizedBox(height: 12),
            MasonryGridView.count(
              crossAxisCount: columns,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: songs.length,
              itemBuilder: (context, index) => _songCard(songs[index], index),
            ),
          ],
        ],
      ),
    );
  }

  Widget _quickSearchSection(double horizontalPadding) {
    return Padding(
      padding: EdgeInsets.fromLTRB(horizontalPadding, 0, horizontalPadding, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Try something',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _quickSearches
                .map(
                  (query) => ActionChip(
                    label: Text(query),
                    onPressed: () {
                      _controller.text = query;
                      _load(query);
                    },
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _songCard(Song song, int index) {
    final opening = _openingId == song.id;
    // Alternating portrait proportions create a balanced masonry rhythm.
    const heights = [1.45, 1.18, 1.32, 1.52, 1.24, 1.38];
    final artwork = Image.network(
      song.imageUrl,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, __, ___) => Container(
        color: AppColors.surfaceElevated,
        child: Center(
          child: Icon(
            Icons.music_note_rounded,
            color: AppColors.muted,
            size: 34,
          ),
        ),
      ),
    );

    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _play(song),
        child: AspectRatio(
          aspectRatio: 1 / heights[index % heights.length],
          child: Stack(
            fit: StackFit.expand,
            children: [
              artwork,
              // Smooth progressive blur fading in across the lower half.
              ShaderMask(
                shaderCallback: (bounds) => const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.transparent,
                    Colors.black,
                  ],
                  stops: [0.0, 0.42, 0.78],
                ).createShader(bounds),
                blendMode: BlendMode.dstIn,
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                  child: artwork,
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.14),
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.42),
                      Colors.black.withValues(alpha: 0.78),
                    ],
                    stops: const [0.0, 0.35, 0.68, 1.0],
                  ),
                ),
              ),
              Positioned(top: 8, right: 8, child: SongQueueMenu(song: song)),
              if (_lyricsMatchIds.contains(song.id))
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.62),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      'Lyrics match',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              if (opening)
                const Center(
                  child: SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              Positioned(
                left: 12,
                right: 12,
                bottom: 12,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            song.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                              fontSize: 13.5,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.78),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      Icons.play_circle_fill_rounded,
                      color: opening ? Colors.white54 : Colors.white,
                      size: 32,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _emptyState({
    required IconData icon,
    required String title,
    required String message,
    String? action,
    VoidCallback? onAction,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 48, color: Colors.white24),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.muted, height: 1.4),
            ),
            if (action != null) ...[
              const SizedBox(height: 18),
              FilledButton(onPressed: onAction, child: Text(action)),
            ],
          ],
        ),
      ),
    );
  }
}
