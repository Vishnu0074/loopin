import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:just_audio/just_audio.dart';

import '../bloc/library_bloc.dart';
import '../models/playlist.dart';
import '../models/song.dart';
import '../services/app_storage.dart';
import '../services/app_update_service.dart';
import '../services/audio_service.dart';
import '../services/auth_service.dart';
import '../services/external_link_service.dart';
import '../services/home_widget_service.dart';
import '../services/youtube_music_catalog.dart';
import '../services/playlist_service.dart';
import '../services/local_music_store.dart';
import '../services/recommendation_service.dart';
import '../theme/app_theme.dart';
import '../widgets/animated_morphing_eq.dart';
import '../widgets/loopin_snackbar.dart';
import '../widgets/custom_bottom_sheet.dart';
import 'music_player_page.dart';
import 'listening_history_page.dart';
import 'discover_page.dart';
import 'category_grid_page.dart';
import 'library_page.dart';
import 'playlists_page.dart';
import 'settings_page.dart';
import 'sync_page.dart';
import 'loopin_pool_page.dart';
import '../widgets/listening_streak_heatmap.dart';

class HomePage extends StatefulWidget {
  final Map<String, dynamic>? initialPreferences;

  const HomePage({super.key, this.initialPreferences});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final _audio = GlobalAudioService();
  final _auth = AuthService();
  final _storage = AppStorage();
  final _playlistService = PlaylistService();
  final _recommendations = RecommendationService();
  static const _searchHistoryKey = 'home_search_history';
  static const _homeStatsCacheKey = 'home_cached_stats_v1';
  static const _homePreferencesCacheKey = 'home_cached_preferences_v1';
  static const _homeRemoteRefreshKey = 'home_remote_refresh_at_v1';
  static const _homeRemoteRefreshInterval = Duration(minutes: 30);
  static const _searchTapRegionGroup = 'home_search';
  List<String> _preferredArtists = const [];
  List<String> _preferredLanguages = const [];
  List<String> _searchHistory = const [];
  List<String> _querySuggestions = const [];
  Map<String, dynamic> _stats = const {};
  bool _statsLoading = false;
  DateTime? _statsLoadedAt;
  Map<String, List<Song>> _homepageSections = const {};
  List<Playlist> _publicPlaylists = const [];
  bool _publicPlaylistsLoading = false;
  bool _publicPlaylistsLoaded = false;
  String? _loadingHeroCard;

  bool _isSearchOpen = false;
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  Timer? _searchDebounce;
  List<Song> _suggestions = const [];
  bool _suggestionsLoading = false;
  int _searchRequestId = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final initial = widget.initialPreferences;
    unawaited(_initializeHomepage(skipPreferences: initial != null));
    _loadSearchHistory();
    unawaited(_maybeShowAppUpdateModal());
  }

  Future<void> _initializeHomepage({bool skipPreferences = false}) async {
    await _restoreHomepageCache();
    if (!mounted) return;
    // The gate's fresh response wins over an older persisted preference cache.
    final initial = widget.initialPreferences;
    if (initial != null) _applyPreferences(initial);
    await _refreshHomepageIfDue(skipPreferences: skipPreferences);
  }

  Future<void> _loadPublicPlaylists() async {
    if (_publicPlaylistsLoading) return;
    if (mounted) {
      setState(() => _publicPlaylistsLoading = true);
    } else {
      _publicPlaylistsLoading = true;
    }
    try {
      final list = await _playlistService.publicList();
      if (mounted) {
        setState(() {
          _publicPlaylists = list.take(3).toList();
          _publicPlaylistsLoaded = true;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _publicPlaylistsLoaded = true);
      }
    } finally {
      if (mounted) {
        setState(() => _publicPlaylistsLoading = false);
      } else {
        _publicPlaylistsLoading = false;
      }
    }
  }

  void _openPlaylistsPage() {
    final libraryBloc = context.read<LibraryBloc>();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BlocProvider.value(
          value: libraryBloc,
          child: const PlaylistsPage(),
        ),
      ),
    );
  }

  void _openPublicPlaylist(Playlist playlist) {
    final libraryBloc = context.read<LibraryBloc>();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => BlocProvider.value(
          value: libraryBloc,
          child: PlaylistDetailPage(playlist: playlist),
        ),
      ),
    );
  }

  Future<void> _restoreHomepageCache() async {
    try {
      final sections = await LocalMusicStore().homepageSections();
      if (mounted && sections.isNotEmpty) {
        setState(() => _homepageSections = sections);
        for (final entry in sections.entries) {
          if (entry.value.isNotEmpty && entry.value.first.imageUrl.isNotEmpty) {
            _CategoryThumbnail._cache[entry.key] = entry.value.first.imageUrl;
          }
        }
      }
    } catch (_) {}
    try {
      final rawStats = await _storage.read(key: _homeStatsCacheKey);
      if (rawStats != null && rawStats.isNotEmpty) {
        final cached = Map<String, dynamic>.from(jsonDecode(rawStats) as Map);
        if (mounted) setState(() => _stats = cached);
      }
    } catch (_) {}
    try {
      final rawPreferences = await _storage.read(key: _homePreferencesCacheKey);
      if (rawPreferences == null || rawPreferences.isEmpty) return;
      final cached = Map<String, dynamic>.from(
        jsonDecode(rawPreferences) as Map,
      );
      if (!mounted) return;
      setState(() {
        _preferredArtists = (cached['preferred_artists'] as List? ?? const [])
            .map((value) => value.toString())
            .toList();
        _preferredLanguages =
            (cached['preferred_languages'] as List? ?? const [])
                .map((value) => value.toString())
                .toList();
      });
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Keep cached homepage content visible and refresh remote data at most
      // once every 30 minutes, even if the app is repeatedly backgrounded.
      unawaited(_refreshHomepageIfDue());
    }
  }

  Future<void> _refreshHomepageIfDue({
    bool force = false,
    bool skipPreferences = false,
  }) async {
    final now = DateTime.now();
    if (!force) {
      final raw = await _storage.read(key: _homeRemoteRefreshKey);
      final lastRefresh = raw == null ? null : DateTime.tryParse(raw);
      final cachedSections = await LocalMusicStore().homepageSections();
      final requiredQueries = <String>{
        ..._featuredCards.map((card) => card.$3),
        ..._displayedLanguages.map((language) => language.$2),
        ..._displayedArtists.map((artist) => artist.$2),
      };
      final hasAllSections = requiredQueries.every(
        cachedSections.containsKey,
      );
      if (hasAllSections &&
          lastRefresh != null &&
          now.difference(lastRefresh) < _homeRemoteRefreshInterval) {
        return;
      }
    }

    // Persist the attempt before starting requests so overlapping lifecycle
    // events cannot fan out duplicate API calls.
    await _storage.write(
      key: _homeRemoteRefreshKey,
      value: now.toIso8601String(),
    );
    await Future.wait([
      _loadStats(force: true),
      if (!skipPreferences && widget.initialPreferences == null)
        _loadPreferredArtists(),
    ]);
    await _loadHomepageSections();
  }

  Future<void> _maybeShowAppUpdateModal() async {
    await AppUpdateService().checkForUpdate();
    if (!mounted) return;
    final update = AppUpdateService().consumePendingUpdate();
    if (update == null) return;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;

    final title = update.title.isNotEmpty
        ? update.title
        : 'New Update Available';
    final hasApk = update.apkAvailable && update.apkUrl.isNotEmpty;

    var showDetails = false;

    await showCustomBottomSheet<void>(
      context: context,
      barrierLabel: 'Dismiss update modal',
      contentPadding: const EdgeInsets.fromLTRB(24, 34, 24, 24),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const _RotatingUpdateBadge(),
            const SizedBox(height: 18),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
            if (update.shortDescription.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                update.shortDescription,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppColors.muted,
                  fontSize: 13.5,
                  height: 1.45,
                ),
              ),
            ],
            if (update.detailedDescription.isNotEmpty) ...[
              const SizedBox(height: 6),
              TextButton(
                onPressed: () =>
                    setModalState(() => showDetails = !showDetails),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.accent,
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                child: Text(
                  showDetails ? 'View less' : 'View more',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                child: showDetails
                    ? Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 160),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.04),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: SingleChildScrollView(
                              child: Text(
                                update.detailedDescription,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.72),
                                  fontSize: 12.5,
                                  height: 1.5,
                                ),
                              ),
                            ),
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
            const SizedBox(height: 26),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  if (hasApk) {
                    ExternalLinkService.open(context, update.apkUrl);
                  }
                },
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Text(
                  hasApk ? 'Update now' : 'Done',
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            if (hasApk) ...[
              const SizedBox(height: 6),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.muted,
                  minimumSize: const Size(0, 34),
                ),
                child: const Text('Later', style: TextStyle(fontSize: 13)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchDebounce?.cancel();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _openSearch() {
    setState(() {
      _isSearchOpen = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocusNode.requestFocus();
    });
  }

  Future<void> _loadSearchHistory() async {
    try {
      final raw = await _storage.read(key: _searchHistoryKey);
      if (raw == null || raw.isEmpty || !mounted) return;
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        setState(() {
          _searchHistory = decoded
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .take(10)
              .toList();
        });
      }
    } catch (_) {}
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
    } catch (_) {}
  }

  Future<void> _removeSearchHistory(String query) async {
    final next = _searchHistory
        .where((item) => item.toLowerCase() != query.toLowerCase())
        .toList();
    if (mounted) setState(() => _searchHistory = next);
    try {
      await _storage.write(key: _searchHistoryKey, value: jsonEncode(next));
    } catch (_) {}
  }

  void _fillSearchQuery(String query) {
    _searchController.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
    _onSearchChanged(query);
    _searchFocusNode.requestFocus();
  }

  void _closeSearch() {
    _searchDebounce?.cancel();
    _searchRequestId++;
    _searchFocusNode.unfocus();
    setState(() {
      _isSearchOpen = false;
      _suggestionsLoading = false;
      _suggestions = const [];
      _querySuggestions = const [];
      _searchController.clear();
    });
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    final requestId = ++_searchRequestId;
    final query = value.trim();
    if (query.isEmpty) {
      setState(() {
        _suggestions = const [];
        _querySuggestions = const [];
        _suggestionsLoading = false;
      });
      return;
    }
    final lower = query.toLowerCase();
    final historyMatches = _searchHistory
        .where((item) => item.toLowerCase().contains(lower))
        .take(3)
        .toList();
    setState(() {
      _querySuggestions = historyMatches;
      _suggestionsLoading = true;
    });
    _searchDebounce = Timer(const Duration(milliseconds: 280), () async {
      try {
        final songs = await YouTubeMusicCatalog().searchPage(query, limit: 6);
        if (!mounted || requestId != _searchRequestId) return;
        final seen = <String>{for (final h in historyMatches) h.toLowerCase()};
        final derived = <String>[...historyMatches];
        for (final song in songs) {
          for (final candidate in [song.title.trim(), song.artist.trim()]) {
            if (candidate.isEmpty) continue;
            final key = candidate.toLowerCase();
            if (seen.add(key)) {
              derived.add(candidate);
              if (derived.length >= 4) break;
            }
          }
          if (derived.length >= 4) break;
        }
        setState(() {
          _suggestions = songs;
          _querySuggestions = derived;
          _suggestionsLoading = false;
        });
      } catch (_) {
        if (!mounted || requestId != _searchRequestId) return;
        setState(() {
          _suggestions = const [];
          _suggestionsLoading = false;
        });
      }
    });
  }

  void _submitSearch(String query) {
    final clean = query.trim();
    if (clean.isNotEmpty) {
      unawaited(_saveSearchHistory(clean));
    }
    _closeSearch();
    if (clean.isNotEmpty) {
      _openDiscover(clean);
    }
  }

  Future<void> _loadStats({bool force = false}) async {
    if (_statsLoading) return;
    final lastLoaded = _statsLoadedAt;
    if (!force &&
        lastLoaded != null &&
        DateTime.now().difference(lastLoaded) < const Duration(minutes: 5)) {
      return;
    }
    _statsLoading = true;
    try {
      final data = await _playlistService.stats();
      _statsLoadedAt = DateTime.now();
      await _storage.write(key: _homeStatsCacheKey, value: jsonEncode(data));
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
      if (!mounted) return;
      await HomeWidgetService.updateStats(
        totalPlayedHours: hours,
        dailyMinutes: mins,
        listeningStreakDays: streak,
        topTrack: topTrack,
        topPlays: topPlays,
      );
    } catch (_) {
      // Keep the last rendered snapshot; retry only on an explicit refresh.
    } finally {
      _statsLoading = false;
    }
  }

  void _applyPreferences(Map<String, dynamic> data) {
    final artists = (data['preferred_artists'] as List? ?? const [])
        .map((value) => value.toString().trim())
        .where((value) => value.isNotEmpty)
        .toList();
    final languages = (data['preferred_languages'] as List? ?? const [])
        .map((value) => value.toString().trim())
        .where((value) => value.isNotEmpty)
        .toList();
    if (!mounted) {
      _preferredArtists = artists;
      _preferredLanguages = languages;
      return;
    }
    setState(() {
      _preferredArtists = artists;
      _preferredLanguages = languages;
    });
  }

  Future<void> _loadPreferredArtists() async {
    try {
      final data = await _auth.get('/auth/preferences/');
      if (!mounted) return;
      _applyPreferences(data);
      final artists = _preferredArtists;
      final languages = _preferredLanguages;
      await _storage.write(
        key: _homePreferencesCacheKey,
        value: jsonEncode({
          'preferred_artists': artists,
          'preferred_languages': languages,
        }),
      );
    } catch (_) {
      // Fall back to default artists when preferences are unavailable.
    }
  }

  List<(String, String)> get _displayedArtists {
    final result = <(String, String)>[];
    final seen = <String>{};
    for (final name in _preferredArtists) {
      if (seen.add(name.toLowerCase())) {
        result.add((name, name));
      }
    }
    for (final fallback in _artists) {
      if (result.length >= _artists.length) break;
      final nameKey = fallback.$1.toLowerCase();
      final queryKey = fallback.$2.toLowerCase();
      if (!seen.contains(nameKey) && !seen.contains(queryKey)) {
        seen.add(nameKey);
        seen.add(queryKey);
        result.add(fallback);
      }
    }
    return result;
  }

  List<(String, String)> get _displayedLanguages {
    final result = <(String, String)>[];
    final seen = <String>{};
    for (final language in _preferredLanguages) {
      final name = language.trim();
      if (name.isNotEmpty && seen.add(name.toLowerCase())) {
        result.add((name, '$name music'));
      }
    }
    for (final language in _languages) {
      if (seen.add(language.$1.toLowerCase())) result.add(language);
    }
    return result;
  }

  static const _languages = [
    ('Malayalam', 'Malayalam music'),
    ('Hindi', 'Hindi music'),
    ('Tamil', 'Tamil music'),
    ('Telugu', 'Telugu music'),
    ('English', 'English music'),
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
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 900;
    final hPad = isDesktop ? 32.0 : 20.0;
    final showSuggestions =
        _isSearchOpen &&
        (_searchController.text.trim().isNotEmpty ||
            _suggestionsLoading ||
            _suggestions.isNotEmpty ||
            _searchHistory.isNotEmpty);

    return PopScope(
      canPop: !_isSearchOpen,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_isSearchOpen) {
          _closeSearch();
        }
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Stack(
            children: [
              NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  if (notification is ScrollStartNotification &&
                      notification.metrics.axis == Axis.vertical &&
                      _isSearchOpen) {
                    _closeSearch();
                  }
                  return false;
                },
                child: RefreshIndicator(
                  onRefresh: () async {
                    await _loadStats(force: true);
                    await _loadPreferredArtists();
                    await _loadHomepageSections();
                  },
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      SliverToBoxAdapter(child: _header(context)),
                      const SliverToBoxAdapter(child: SizedBox(height: 6)),
                      SliverToBoxAdapter(child: _homeHeroCards()),
                      const SliverToBoxAdapter(child: SizedBox(height: 10)),
                      SliverToBoxAdapter(
                        child: _sectionTitle(
                          _preferredLanguages.isNotEmpty
                              ? 'Your language hits'
                              : 'Featured hits',
                          'See all',
                          () {
                            final primary = _preferredLanguages.isNotEmpty
                                ? _preferredLanguages.first
                                : 'Malayalam';
                            final query = _preferredLanguages.isNotEmpty
                                ? '$primary hits'
                                : 'Malayalam Tamil Hindi English hits';
                            final subtitle = _preferredLanguages.isNotEmpty
                                ? 'Popular $primary tracks'
                                : 'Malayalam, Tamil, Hindi & Hollywood';
                            _openCategory(
                              _preferredLanguages.isNotEmpty
                                  ? '$primary hits'
                                  : 'Featured hits',
                              query,
                              subtitle: subtitle,
                            );
                          },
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
                      // SliverToBoxAdapter(
                      //   child: _sectionTitle(
                      //     'Public playlists',
                      //     'See all',
                      //     _openPlaylistsPage,
                      //   ),
                      // ),
                      // SliverToBoxAdapter(child: _publicPlaylistsSection()),
                      SliverToBoxAdapter(
                        child: _sectionTitle(
                          _preferredArtists.isNotEmpty
                              ? 'Your artists'
                              : 'Popular artists',
                          'See all',
                          () => _openCategory(
                            _preferredArtists.isNotEmpty
                                ? 'Your artists'
                                : 'Popular artists',
                            _preferredArtists.isNotEmpty
                                ? _preferredArtists.first
                                : 'top artists songs',
                            subtitle: _preferredArtists.isNotEmpty
                                ? 'Selected Artists'
                                : 'Trending Artists',
                          ),
                        ),
                      ),
                      SliverToBoxAdapter(child: _artistsRow()),
                      SliverToBoxAdapter(
                        child: _sectionTitle(
                          'Recently played',
                          'View all',
                          () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const ListeningHistoryPage(),
                            ),
                          ),
                        ),
                      ),
                      const SliverToBoxAdapter(child: RecentListeningSection()),
                      const SliverToBoxAdapter(child: SizedBox(height: 20)),
                      SliverToBoxAdapter(child: _usageStats()),
                      const SliverToBoxAdapter(child: SizedBox(height: 20)),
                      SliverToBoxAdapter(
                        child: _listeningStreakHeatmapSection(),
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 120)),
                    ],
                  ),
                ),
              ),
              if (showSuggestions)
                Positioned(
                  top: isDesktop ? 76 : 72,
                  left: hPad,
                  right: hPad,
                  child: TapRegion(
                    groupId: _searchTapRegionGroup,
                    child: _buildSuggestionsOverlay(context, isDesktop),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 900;
    final hPad = isDesktop ? 32.0 : 20.0;

    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, 18, hPad, 12),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) {
          return FadeTransition(
            opacity: animation,
            child: SizeTransition(
              sizeFactor: animation,
              axis: Axis.horizontal,
              child: child,
            ),
          );
        },
        child: _isSearchOpen
            ? TapRegion(
                groupId: _searchTapRegionGroup,
                onTapOutside: (_) {
                  if (_isSearchOpen) _closeSearch();
                },
                child: _buildSearchHeader(context, isDesktop),
              )
            : _buildStandardHeader(context, isDesktop),
      ),
    );
  }

  Widget _buildStandardHeader(BuildContext context, bool isDesktop) {
    return Row(
      key: const ValueKey('standard_header'),
      children: [
        Image.asset('assets/images/Lloopin.png', height: isDesktop ? 38 : 34),
        if (isDesktop) ...[
          const SizedBox(width: 14),
          Text(
            'Good music, endlessly looped.',
            style: TextStyle(
              color: AppColors.muted,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
        const Spacer(),
        IconButton(
          tooltip: 'Search',
          onPressed: _openSearch,
          icon: const Icon(Icons.search_rounded),
        ),
        IconButton(
          tooltip: 'Settings',
          onPressed: () async {
            await Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SettingsPage()),
            );
            if (mounted) _loadPreferredArtists();
          },
          icon: const Icon(Icons.settings_outlined),
        ),
      ],
    );
  }

  Widget _buildSearchHeader(BuildContext context, bool isDesktop) {
    final hasQuery = _searchController.text.trim().isNotEmpty;
    final accentContrast =
        ThemeData.estimateBrightnessForColor(AppColors.accent) ==
            Brightness.dark
        ? Colors.white
        : Colors.black;

    return Row(
      key: const ValueKey('search_header'),
      children: [
        Expanded(
          child: ListenableBuilder(
            listenable: _searchFocusNode,
            builder: (context, _) {
              final focused = _searchFocusNode.hasFocus;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                height: 48,
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: focused
                        ? AppColors.accent.withValues(alpha: 0.75)
                        : AppColors.divider,
                    width: focused ? 1.4 : 1.0,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.accent.withValues(
                        alpha: focused ? 0.14 : 0.0,
                      ),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.18),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Close search',
                      splashRadius: 18,
                      icon: Icon(
                        Icons.arrow_back_rounded,
                        size: 20,
                        color: AppColors.text,
                      ),
                      onPressed: _closeSearch,
                    ),
                    Container(width: 1, height: 18, color: AppColors.divider),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        focusNode: _searchFocusNode,
                        style: TextStyle(
                          color: AppColors.text,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                        cursorColor: AppColors.accent,
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          filled: false,
                          hintText: 'Search songs, albums, artists...',
                          hintStyle: TextStyle(
                            color: AppColors.muted,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w400,
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 10,
                          ),
                        ),
                        onChanged: _onSearchChanged,
                        onSubmitted: _submitSearch,
                      ),
                    ),
                    if (_suggestionsLoading)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.accent,
                          ),
                        ),
                      )
                    else if (hasQuery)
                      IconButton(
                        tooltip: 'Clear',
                        splashRadius: 16,
                        icon: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: AppColors.muted,
                        ),
                        onPressed: () {
                          _searchController.clear();
                          _onSearchChanged('');
                        },
                      ),
                    Padding(
                      padding: const EdgeInsets.only(right: 5),
                      child: Material(
                        color: hasQuery
                            ? AppColors.accent
                            : AppColors.accent.withValues(alpha: 0.14),
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => _submitSearch(_searchController.text),
                          child: Tooltip(
                            message: 'Search everywhere',
                            child: SizedBox(
                              width: 36,
                              height: 36,
                              child: Icon(
                                hasQuery
                                    ? Icons.arrow_forward_rounded
                                    : Icons.search_rounded,
                                size: 18,
                                color: hasQuery
                                    ? accentContrast
                                    : AppColors.accent,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _querySuggestionRow(String text, {required bool isHistory}) {
    return InkWell(
      onTap: () => _submitSearch(text),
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

  Widget _buildSuggestionsOverlay(BuildContext context, bool isDesktop) {
    final query = _searchController.text.trim();
    final overlayContent = ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.52,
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
          else if (_suggestionsLoading &&
              _suggestions.isEmpty &&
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
          else if (_suggestions.isEmpty && _querySuggestions.isEmpty)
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
                    onPressed: () => _submitSearch(query),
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
                  if (_querySuggestions.isNotEmpty && _suggestions.isNotEmpty)
                    Divider(
                      height: 8,
                      thickness: 0.6,
                      color: AppColors.divider,
                    ),
                  for (final song in _suggestions)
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
                        unawaited(_saveSearchHistory(query));
                        _closeSearch();
                        unawaited(GlobalAudioService().playSong(song));
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => MusicPlayerPage(initialSong: song),
                          ),
                        );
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
                onTap: () => _submitSearch(query),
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
            ? overlayContent
            : BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 5, sigmaY: 5),
                child: overlayContent,
              ),
      ),
    );
  }

  Widget _coverPlaceholder() {
    return Container(
      width: 42,
      height: 42,
      color: AppColors.surfaceElevated,
      alignment: Alignment.center,
      child: Icon(Icons.music_note_rounded, color: AppColors.muted, size: 20),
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
              final id =
                  item['song_id']?.toString() ?? item['id']?.toString() ?? '';
              final imageUrl =
                  item['image_url']?.toString() ??
                  item['imageUrl']?.toString() ??
                  '';
              final plays = (item['plays'] as num?)?.toInt() ?? 0;
              final rawMedia = item['media_url']?.toString() ?? '';
              final song = Song(
                id: id.isNotEmpty ? id : 'top_${title.hashCode}',
                title: title,
                artist: artist,
                imageUrl: imageUrl,
                mediaUrl: rawMedia.contains('/catalog/music/stream/')
                    ? ''
                    : rawMedia,
              );

              return SizedBox(
                width: 164,
                child: Material(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(28),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _play(song, const []),
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(28),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            AppColors.surfaceElevated.withValues(alpha: 0.85),
                            AppColors.surface,
                          ],
                        ),
                      ),
                      child: Stack(
                        clipBehavior: Clip.hardEdge,
                        children: [
                          if (imageUrl.isNotEmpty)
                            Positioned.fill(
                              child: Opacity(
                                opacity: 0.18,
                                child: Image.network(
                                  imageUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) =>
                                      const SizedBox.shrink(),
                                ),
                              ),
                            ),
                          Positioned(
                            top: -46,
                            left: 10,
                            right: 10,
                            child: Center(
                              child: Container(
                                width: 144,
                                height: 144,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.28,
                                      ),
                                      blurRadius: 14,
                                      offset: const Offset(0, 5),
                                    ),
                                  ],
                                ),
                                child: ClipOval(
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      imageUrl.isNotEmpty
                                          ? Image.network(
                                              imageUrl,
                                              fit: BoxFit.cover,
                                              errorBuilder: (_, __, ___) =>
                                                  _topSongPlaceholder(),
                                            )
                                          : _topSongPlaceholder(),
                                      Center(
                                        child: Container(
                                          width: 44,
                                          height: 44,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: Colors.white.withValues(
                                              alpha: 0.22,
                                            ),
                                            border: Border.all(
                                              color: Colors.white.withValues(
                                                alpha: 0.55,
                                              ),
                                              width: 1.5,
                                            ),
                                          ),
                                          child: Center(
                                            child: Container(
                                              width: 24,
                                              height: 24,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                color: AppColors.surface,
                                                border: Border.all(
                                                  color: AppColors.divider,
                                                  width: 1.5,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 22, 12, 14),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    for (final h in const [
                                      5.0,
                                      9.0,
                                      13.0,
                                      8.0,
                                      5.0,
                                    ])
                                      Container(
                                        width: 2,
                                        height: h,
                                        margin: const EdgeInsets.symmetric(
                                          horizontal: 1.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.accent.withValues(
                                            alpha: 0.85,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            2,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: AppColors.muted,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.text,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text.rich(
                                  TextSpan(
                                    children: [
                                      TextSpan(
                                        text: '#${index + 1}',
                                        style: TextStyle(
                                          color: AppColors.text,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      TextSpan(
                                        text: ' · $plays plays',
                                        style: TextStyle(
                                          color: AppColors.muted,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12),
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
            },
          ),
        ),
      ],
    );
  }

  Widget _topSongPlaceholder() => Container(
    color: AppColors.surfaceElevated,
    alignment: Alignment.center,
    child: Icon(Icons.music_note_rounded, size: 34, color: AppColors.muted),
  );

  Widget _buildTrackProgressBar(Song song) {
    return StreamBuilder<int?>(
      stream: _audio.currentIndexStream,
      initialData: _audio.currentIndex,
      builder: (context, indexSnap) {
        final curIdx = indexSnap.data;
        final queue = _audio.queue;
        final isPlayingSong =
            curIdx != null &&
            curIdx >= 0 &&
            curIdx < queue.length &&
            (queue[curIdx].id == song.id ||
                (queue[curIdx].title.toLowerCase() ==
                        song.title.toLowerCase() &&
                    queue[curIdx].artist.toLowerCase() ==
                        song.artist.toLowerCase()));

        if (!isPlayingSong) return const SizedBox.shrink();

        return FutureBuilder<AudioPlayer>(
          future: _audio.player,
          builder: (context, playerSnap) {
            final player = playerSnap.data;
            if (player == null) return const SizedBox.shrink();

            return StreamBuilder<Duration>(
              stream: _audio.positionStream,
              initialData: Duration.zero,
              builder: (context, posSnap) {
                return StreamBuilder<Duration?>(
                  stream: player.durationStream,
                  initialData: player.duration,
                  builder: (context, durSnap) {
                    final pos = posSnap.data ?? Duration.zero;
                    final dur = durSnap.data ?? Duration.zero;
                    final progress = dur.inMilliseconds > 0
                        ? (pos.inMilliseconds / dur.inMilliseconds).clamp(
                            0.0,
                            1.0,
                          )
                        : 0.0;

                    return Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 2.5,
                          backgroundColor: Colors.white12,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            context.palette.accent,
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  String _formatListeningTime(int totalMinutes) {
    final safeMinutes = totalMinutes < 0 ? 0 : totalMinutes;
    return '${safeMinutes}m';
  }

  Widget _usageStats() {
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 960;
    final hPad = isDesktop ? 32.0 : 20.0;
    final totalMinutes =
        (_stats['total_played_minutes'] as num?)?.toInt() ??
        (((_stats['total_played_hours'] as num?)?.toDouble() ?? 0) * 60)
            .round();
    final listeningTime = _formatListeningTime(totalMinutes);
    final daily = (_stats['daily_minutes'] as num?)?.toInt() ?? 0;
    final streak = _stats['listening_streak_days'] ?? 0;
    final topSongs = (_stats['top_songs'] as List? ?? const [])
        .whereType<Map>()
        .toList();

    final metricCards = [
      Expanded(
        child: _statCard(
          icon: Icons.headphones_rounded,
          label: 'Total Played',
          value: listeningTime,
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: _statCard(
          iconWidget: AnimatedMorphingEq(size: 16, color: AppColors.accent),
          label: 'Today',
          value: '$daily min',
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: _statCard(
          icon: Icons.bolt_rounded,
          label: 'Streak',
          value: '$streak d',
        ),
      ),
    ];

    final topTrackWidgets = topSongs.take(2).toList().asMap().entries.map((
      entry,
    ) {
      final rank = entry.key + 1;
      final item = entry.value;
      final title = item['title']?.toString() ?? 'Unknown';
      final artist = item['artist']?.toString() ?? '';
      final plays = item['plays']?.toString() ?? '0';
      final id = item['song_id']?.toString() ?? item['id']?.toString() ?? '';
      final imageUrl =
          item['image_url']?.toString() ?? item['imageUrl']?.toString() ?? '';
      final rawMedia = item['media_url']?.toString() ?? '';
      final song = Song(
        id: id.isNotEmpty ? id : 'top_${title.hashCode}',
        title: title,
        artist: artist,
        imageUrl: imageUrl,
        mediaUrl: rawMedia.contains('/catalog/music/stream/') ? '' : rawMedia,
      );

      return Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.divider),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _play(song, const []),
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
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                            color: AppColors.text,
                          ),
                        ),
                        if (artist.isNotEmpty)
                          Text(
                            artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.muted,
                              fontSize: 11,
                            ),
                          ),
                        _buildTrackProgressBar(song),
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
                        Icon(
                          Icons.play_arrow_rounded,
                          size: 14,
                          color: AppColors.accent,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          '$plays plays',
                          style: TextStyle(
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
    }).toList();

    final palette = context.palette;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: hPad),
      child: Container(
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: palette.divider),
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
                          color: palette.accent.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.insights_rounded,
                          size: 16,
                          color: palette.accent,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'LISTENING ACTIVITY',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.2,
                              color: palette.accent,
                            ),
                          ),
                          Text(
                            'Your music pulse',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: palette.muted,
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
                          Icon(
                            Icons.local_fire_department_rounded,
                            size: 15,
                            color: AppColors.accent,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '$streak d streak',
                            style: TextStyle(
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
                    Expanded(flex: 5, child: Row(children: metricCards)),
                    const SizedBox(width: 24),
                    Expanded(
                      flex: 6,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                topSongs.isNotEmpty
                                    ? Icons.repeat_rounded
                                    : Icons.auto_awesome_rounded,
                                size: 15,
                                color: AppColors.muted,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                topSongs.isNotEmpty
                                    ? 'Top on Repeat'
                                    : 'Your Listening Overview',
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
                          if (topSongs.isNotEmpty)
                            ...topTrackWidgets
                          else
                            _desktopListeningHighlights(),
                        ],
                      ),
                    ),
                  ],
                )
              else ...[
                Row(children: metricCards),
                if (topSongs.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Icon(
                        Icons.repeat_rounded,
                        size: 15,
                        color: AppColors.muted,
                      ),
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
                  ...topTrackWidgets,
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _desktopListeningHighlights() {
    final totalPlays = (_stats['total_plays'] as num?)?.toInt() ?? 0;
    final totalLikes = (_stats['total_likes'] as num?)?.toInt() ?? 0;
    final dailyMinutes = (_stats['daily_minutes'] as num?)?.toInt() ?? 0;
    final totalMinutes =
        (_stats['total_played_minutes'] as num?)?.toInt() ??
        (((_stats['total_played_hours'] as num?)?.toDouble() ?? 0) * 60)
            .round();

    Widget highlight(IconData icon, String label, String value) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 15),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.divider),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 17, color: AppColors.accent),
              const SizedBox(height: 10),
              Text(
                value,
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(fontSize: 11, color: AppColors.muted),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Your listening habits at a glance.',
          style: TextStyle(fontSize: 12, color: AppColors.muted),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            highlight(
              Icons.play_circle_outline_rounded,
              'Total plays',
              '$totalPlays',
            ),
            const SizedBox(width: 10),
            highlight(
              Icons.favorite_border_rounded,
              'Liked songs',
              '$totalLikes',
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            highlight(
              Icons.headphones_rounded,
              'Listening time',
              _formatListeningTime(totalMinutes),
            ),
            const SizedBox(width: 10),
            highlight(Icons.bolt_rounded, 'Today', '${dailyMinutes}m'),
          ],
        ),
      ],
    );
  }

  Widget _listeningStreakHeatmapSection() {
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 960;
    final hPad = isDesktop ? 32.0 : 20.0;
    final dailyPlays = Map<String, dynamic>.from(
      _stats['daily_plays'] as Map? ?? const {},
    );
    final streak = (_stats['listening_streak_days'] as num?)?.toInt() ?? 0;
    final totalPlays = (_stats['total_plays'] as num?)?.toInt() ?? 0;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: hPad),
      child: ListeningStreakHeatmap(
        dailyPlays: dailyPlays,
        streakDays: streak,
        totalPlays: totalPlays,
      ),
    );
  }

  Widget _statCard({
    IconData? icon,
    Widget? iconWidget,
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
            child: iconWidget ?? Icon(icon, color: AppColors.accent, size: 16),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.text,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              color: AppColors.muted,
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _playCollectionCard({
    required String cardKey,
    required Future<List<Song>> Function() loader,
    required String emptyMessage,
  }) async {
    if (_loadingHeroCard != null) return;
    setState(() => _loadingHeroCard = cardKey);
    try {
      final songs = await loader();
      if (!mounted) return;
      if (songs.isEmpty) {
        CustomSnackBar.show(context, message: emptyMessage);
        return;
      }
      await _play(songs.first, songs);
    } catch (error) {
      if (!mounted) return;
      CustomSnackBar.show(
        context,
        message: 'Could not load playlist: $error',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _loadingHeroCard = null);
    }
  }

  Widget _homeHeroCards() {
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 900;
    final hPad = isDesktop ? 32.0 : 20.0;

    final cards = [
      _heroActionCard(
        cardKey: 'mix',
        badge: 'FOR YOU',
        title: 'Loopin Mix',
        subtitle: 'Personalized collection tuned to your vibe',
        actionLabel: 'Play mix',
        icon: Icons.auto_awesome_rounded,
        leadingWidget: AnimatedMorphingEq(size: 16, color: AppColors.accent),
        gradientColors: [
          AppColors.accent.withValues(alpha: 0.24),
          AppColors.surfaceElevated,
        ],
        onTap: () => _playCollectionCard(
          cardKey: 'mix',
          loader: () => _recommendations.loadPersonalMix(limit: 25),
          emptyMessage: 'Play a few tracks first to build your Loopin Mix.',
        ),
      ),
      _heroActionCard(
        cardKey: 'repeat',
        badge: 'SHUFFLED',
        title: 'Loopin Repeat',
        subtitle: 'Songs you heard & loved, freshly shuffled',
        actionLabel: 'Shuffle & play',
        icon: Icons.repeat_rounded,
        gradientColors: [
          AppColors.surfaceElevated,
          AppColors.accent.withValues(alpha: 0.16),
        ],
        onTap: () => _playCollectionCard(
          cardKey: 'repeat',
          loader: () => _recommendations.loadRepeatPlaylist(limit: 25),
          emptyMessage:
              'Listen to or like a few songs to unlock Loopin Repeat.',
        ),
      ),
      _heroActionCard(
        cardKey: 'pool',
        badge: 'YOUR ROTATION',
        title: 'Loopin Pool',
        subtitle: 'Build a collection that never stops looping',
        actionLabel: 'Open Pool',
        icon: Icons.all_inclusive_rounded,
        isPlayAction: false,
        gradientColors: [
          AppColors.accent.withValues(alpha: 0.20),
          AppColors.surfaceElevated,
        ],
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const LoopinPoolPage()),
        ),
      ),
      _heroActionCard(
        cardKey: 'connect',
        badge: 'MULTI-DEVICE',
        title: 'Loopin Connect',
        subtitle: 'Sync playback live across nearby devices',
        actionLabel: 'Open Connect',
        icon: Icons.sensors_rounded,
        isPlayAction: false,
        gradientColors: [AppColors.surface, AppColors.surfaceElevated],
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const SyncPage()),
        ),
      ),
    ];

    if (isDesktop) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: hPad),
        child: SizedBox(
          height: 158,
          child: Row(
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(width: 14),
                Expanded(child: cards[i]),
              ],
            ],
          ),
        ),
      );
    }

    return SizedBox(
      height: 158,
      child: ListView.separated(
        padding: EdgeInsets.symmetric(horizontal: hPad),
        scrollDirection: Axis.horizontal,
        itemCount: cards.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, index) => SizedBox(width: 248, child: cards[index]),
      ),
    );
  }

  Widget _heroActionCard({
    required String cardKey,
    required String badge,
    required String title,
    required String subtitle,
    required String actionLabel,
    required IconData icon,
    required List<Color> gradientColors,
    required VoidCallback onTap,
    Widget? leadingWidget,
    bool isPlayAction = true,
  }) {
    final loading = _loadingHeroCard == cardKey;
    final accentContrast =
        ThemeData.estimateBrightnessForColor(AppColors.accent) ==
            Brightness.dark
        ? Colors.white
        : Colors.black;

    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: loading ? null : onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.accent.withValues(alpha: 0.24)),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: gradientColors,
            ),
          ),
          child: Stack(
            children: [
              Positioned(
                right: -14,
                top: -14,
                child: Icon(
                  icon,
                  size: 96,
                  color: AppColors.accent.withValues(alpha: 0.11),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surface.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: AppColors.divider),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          leadingWidget ??
                              Icon(icon, size: 12, color: AppColors.accent),
                          const SizedBox(width: 5),
                          Text(
                            badge,
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.9,
                              color: AppColors.text,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.text,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.muted,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Text(
                          loading ? 'Loading...' : actionLabel,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.accent,
                          ),
                        ),
                        const Spacer(),
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            color: AppColors.accent,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: loading
                              ? SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: accentContrast,
                                  ),
                                )
                              : Icon(
                                  isPlayAction
                                      ? Icons.play_arrow_rounded
                                      : Icons.arrow_forward_rounded,
                                  size: 19,
                                  color: accentContrast,
                                ),
                        ),
                      ],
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

  Widget _sectionTitle(String title, String action, VoidCallback onAction) {
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 900;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        isDesktop ? 32 : 20,
        8,
        isDesktop ? 32 : 20,
        12,
      ),
      child: Row(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: isDesktop ? 23 : 21,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Spacer(),
          TextButton(
            onPressed: onAction,
            child: Text(action, style: TextStyle(color: AppColors.muted)),
          ),
        ],
      ),
    );
  }

  List<(String, String, String)> get _featuredCards {
    if (_preferredLanguages.isNotEmpty) {
      final cards = <(String, String, String)>[];
      final seen = <String>{};
      for (final raw in _preferredLanguages) {
        final lang = raw.trim();
        if (lang.isEmpty || !seen.add(lang.toLowerCase())) continue;
        final lower = lang.toLowerCase();
        if (lower == 'english' || lower == 'hollywood') {
          cards.add((
            'Hollywood Hits',
            'Global English essentials',
            'English hits',
          ));
        } else {
          cards.add(('$lang Hits', 'Top $lang essentials', '$lang hits'));
        }
      }
      if (cards.isNotEmpty) return cards;
    }
    return const [
      ('Malayalam Hits', 'Essentials & trending', 'Malayalam hits'),
      ('Tamil Hits', 'Chart-toppers & classics', 'Tamil hits'),
      ('Hindi Hits', 'Bollywood & indie', 'Hindi hits'),
      ('Hollywood Hits', 'Global English essentials', 'English hits'),
    ];
  }

  Widget _featured() {
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 900;
    final hPad = isDesktop ? 32.0 : 20.0;
    final cards = _featuredCards;

    if (isDesktop && cards.length <= 4) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: hPad),
        child: SizedBox(
          height: 200,
          child: Row(
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(width: 14),
                Expanded(
                  child: _featuredCard(
                    cards[i].$1,
                    cards[i].$2,
                    cards[i].$3,
                    fillWidth: true,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return SizedBox(
      height: isDesktop ? 200 : 190,
      child: ListView.separated(
        padding: EdgeInsets.symmetric(horizontal: hPad),
        scrollDirection: Axis.horizontal,
        itemCount: cards.length,
        separatorBuilder: (_, __) => SizedBox(width: isDesktop ? 14 : 12),
        itemBuilder: (_, index) {
          final card = cards[index];
          return _featuredCard(card.$1, card.$2, card.$3);
        },
      ),
    );
  }

  Widget _featuredCard(
    String title,
    String subtitle,
    String query, {
    bool fillWidth = false,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: () => _openCategory(title, query, subtitle: subtitle),
      child: Container(
        width: fillWidth ? null : 285,
        margin: const EdgeInsets.only(right: 0),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          color: AppColors.surfaceElevated,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(child: _categoryImage(query)),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.08),
                    Colors.black.withValues(alpha: 0.82),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Loopin',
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
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 900;
    final hPad = isDesktop ? 32.0 : 20.0;

    Widget card(String name, String query, {double? fixedWidth}) {
      return InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _openCategory(name, query, subtitle: '$name Music & Hits'),
        child: Container(
          width: fixedWidth,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _categoryImage(query),
              _imageOverlay(),
              Align(
                alignment: Alignment.bottomLeft,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(
                    name,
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
    }

    if (isDesktop) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: hPad),
        child: SizedBox(
          height: 120,
          child: Row(
            children: [
              for (var i = 0; i < _displayedLanguages.length; i++) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(child: card(_displayedLanguages[i].$1, _displayedLanguages[i].$2)),
              ],
            ],
          ),
        ),
      );
    }

    return SizedBox(
      height: 112,
      child: ListView.separated(
        padding: EdgeInsets.symmetric(horizontal: hPad),
        scrollDirection: Axis.horizontal,
        itemCount: _displayedLanguages.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, index) =>
            card(_displayedLanguages[index].$1, _displayedLanguages[index].$2, fixedWidth: 104),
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
          bannerImageUrl:
              bannerImageUrl ?? _CategoryThumbnail.thumbnailFor(query),
          initialSongs: _homepageSections[query] ?? const [],
        ),
      ),
    );
  }

  Future<void> _loadHomepageSections() async {
    final queries = <String>{
      ..._featuredCards.map((card) => card.$3),
      ..._displayedLanguages.map((language) => language.$2),
      ..._displayedArtists.map((artist) => artist.$2),
    }.where((query) => query.trim().isNotEmpty).toList();

    final cached = await LocalMusicStore().homepageSections();
    if (cached.isNotEmpty && mounted) {
      setState(() => _homepageSections = {..._homepageSections, ...cached});
    }

    final results = await Future.wait(queries.map((query) async {
      try {
        final songs = await YouTubeMusicCatalog().searchPage(query, limit: 8);
        if (songs.isNotEmpty) return MapEntry(query, songs);
      } catch (_) {}
      return null;
    }));

    final updated = <String, List<Song>>{...cached, ..._homepageSections};
    for (final result in results) {
      if (result != null && result.value.isNotEmpty) {
        updated[result.key] = result.value;
        if (result.value.first.imageUrl.isNotEmpty) {
          _CategoryThumbnail._cache[result.key] = result.value.first.imageUrl;
        }
      }
    }
    if (updated.isNotEmpty) {
      await LocalMusicStore().saveHomepageSections(updated);
      if (mounted) setState(() => _homepageSections = updated);
    }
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

  Widget _publicPlaylistsSection() {
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 900;
    final hPad = isDesktop ? 32.0 : 20.0;
    final palette = context.palette;

    if (!_publicPlaylistsLoaded && !_publicPlaylistsLoading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_publicPlaylistsLoaded && !_publicPlaylistsLoading) {
          unawaited(_loadPublicPlaylists());
        }
      });
    }

    if (_publicPlaylistsLoading && _publicPlaylists.isEmpty) {
      return Padding(
        padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 16),
        child: Column(
          children: List.generate(
            3,
            (_) => Container(
              height: 72,
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: palette.divider),
              ),
            ),
          ),
        ),
      );
    }

    // if (_publicPlaylists.isEmpty) {
    //   return Padding(
    //     padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 16),
    //     child: Material(
    //       color: Colors.transparent,
    //       child: InkWell(
    //         borderRadius: BorderRadius.circular(16),
    //         onTap: _openPlaylistsPage,
    //         child: Ink(
    //           padding: const EdgeInsets.all(16),
    //           decoration: BoxDecoration(
    //             color: palette.surface,
    //             borderRadius: BorderRadius.circular(16),
    //             border: Border.all(color: palette.divider),
    //           ),
    //           child: Row(
    //             children: [
    //               _publicPlaylistFallback(palette),
    //               const SizedBox(width: 12),
    //               Expanded(
    //                 child: Column(
    //                   crossAxisAlignment: CrossAxisAlignment.start,
    //                   children: [
    //                     Text(
    //                       'No public playlists yet',
    //                       style: TextStyle(
    //                         color: palette.text,
    //                         fontSize: 14.5,
    //                         fontWeight: FontWeight.w700,
    //                       ),
    //                     ),
    //                     const SizedBox(height: 2),
    //                     Text(
    //                       'Explore or share playlists with the community.',
    //                       style: TextStyle(
    //                         color: palette.muted,
    //                         fontSize: 12.5,
    //                       ),
    //                     ),
    //                   ],
    //                 ),
    //               ),
    //               Icon(Icons.chevron_right_rounded, color: palette.muted),
    //             ],
    //           ),
    //         ),
    //       ),
    //     ),
    //   );
    // }

    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 16),
      child: Column(
        children: _publicPlaylists.take(3).map((p) {
          final songLabel = p.songCount == 1
              ? '1 song'
              : '${p.songCount} songs';
          final ownerLabel = (p.owner != null && p.owner!.isNotEmpty)
              ? ' · by ${p.owner}'
              : '';
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => _openPublicPlaylist(p),
                child: Ink(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: palette.divider),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: p.imageUrl != null && p.imageUrl!.isNotEmpty
                            ? Image.network(
                                p.imageUrl!,
                                width: 52,
                                height: 52,
                                cacheWidth: 120,
                                cacheHeight: 120,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    _publicPlaylistFallback(palette),
                              )
                            : _publicPlaylistFallback(palette),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.text,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '$songLabel$ownerLabel',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.muted,
                                fontSize: 12.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, color: palette.muted),
                    ],
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _publicPlaylistFallback(dynamic palette) {
    return Container(
      width: 52,
      height: 52,
      color: palette.surfaceElevated,
      child: Icon(Icons.public_rounded, color: palette.accent, size: 22),
    );
  }

  Widget _artistsRow() {
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= 900;
    final hPad = isDesktop ? 32.0 : 20.0;
    final artists = _displayedArtists;

    Widget card(String name, String query) {
      return InkWell(
        borderRadius: BorderRadius.circular(44),
        onTap: () =>
            _openCategory(name, query, subtitle: 'Top Tracks by $name'),
        child: SizedBox(
          width: (isDesktop && artists.length <= 6)
              ? null
              : (isDesktop ? 100 : 86),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipOval(
                child: SizedBox(
                  width: isDesktop ? 86 : 72,
                  height: isDesktop ? 86 : 72,
                  child: _categoryImage(query),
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

    if (isDesktop && artists.length <= 6) {
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: hPad),
        child: SizedBox(
          height: 145,
          child: Row(
            children: [
              for (var i = 0; i < artists.length; i++) ...[
                if (i > 0) const SizedBox(width: 16),
                Expanded(child: card(artists[i].$1, artists[i].$2)),
              ],
            ],
          ),
        ),
      );
    }

    return SizedBox(
      height: isDesktop ? 145 : 138,
      child: ListView.separated(
        padding: EdgeInsets.symmetric(horizontal: hPad),
        scrollDirection: Axis.horizontal,
        itemCount: artists.length,
        separatorBuilder: (_, __) => SizedBox(width: isDesktop ? 22 : 18),
        itemBuilder: (_, index) => card(artists[index].$1, artists[index].$2),
      ),
    );
  }

  Widget _categoryImage(String query) {
    return _CategoryThumbnail(query: query);
  }

  Widget _imageOverlay() {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.02),
            Colors.black.withValues(alpha: 0.78),
          ],
        ),
      ),
    );
  }

  Future<void> _play(Song song, List<Song> contextSongs) async {
    try {
      await _audio.playSong(song, context: contextSongs);
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => MusicPlayerPage(initialSong: song)),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not play "${song.title}": $error')),
      );
    }
  }
}

class _CategoryThumbnail extends StatefulWidget {
  final String query;
  const _CategoryThumbnail({required this.query});

  static final Map<String, String> _cache = {};

  static final Set<String> _pending = {};

  static String? thumbnailFor(String query) => _cache[query.trim()];

  @override
  State<_CategoryThumbnail> createState() => _CategoryThumbnailState();
}

class _CategoryThumbnailState extends State<_CategoryThumbnail> {
  @override
  void initState() {
    super.initState();
    _resolveThumbnail();
  }

  @override
  void didUpdateWidget(covariant _CategoryThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query) {
      _resolveThumbnail();
    }
  }

  void _resolveThumbnail() {
    final query = widget.query.trim();
    if (query.isEmpty ||
        _CategoryThumbnail._cache.containsKey(query) ||
        _CategoryThumbnail._pending.contains(query)) {
      return;
    }
    _CategoryThumbnail._pending.add(query);
    LocalMusicStore().homepageSections().then((sections) {
      _CategoryThumbnail._pending.remove(query);
      final songs = sections[query] ?? const <Song>[];
      if (mounted && songs.isNotEmpty && songs.first.imageUrl.isNotEmpty) {
        setState(() {
          _CategoryThumbnail._cache[query] = songs.first.imageUrl;
        });
      }
    }).catchError((_) {
      _CategoryThumbnail._pending.remove(query);
    });
  }

  @override
  Widget build(BuildContext context) {
    final url = _CategoryThumbnail._cache[widget.query.trim()];

    if (url != null && url.isNotEmpty) {
      return Image.network(
        url,
        width: double.infinity,
        height: double.infinity,
        fit: BoxFit.cover,
        alignment: Alignment.center,
        filterQuality: FilterQuality.medium,
        loadingBuilder: (context, child, loadingProgress) {
          if (loadingProgress == null) return child;
          return _placeholder();
        },
        errorBuilder: (_, __, ___) => _placeholder(),
      );
    }

    return _placeholder();
  }

  Widget _placeholder() {
    return Container(
      color: AppColors.surfaceElevated,
      alignment: Alignment.center,
      child: AnimatedMorphingEq(
        size: 30,
        color: AppColors.muted.withValues(alpha: 0.45),
      ),
    );
  }
}

class _RotatingUpdateBadge extends StatefulWidget {
  const _RotatingUpdateBadge();

  @override
  State<_RotatingUpdateBadge> createState() => _RotatingUpdateBadgeState();
}

class _RotatingUpdateBadgeState extends State<_RotatingUpdateBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 12),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [
        RotationTransition(
          turns: _controller,
          child: Icon(
            Icons.filter_vintage_outlined,
            size: 76,
            color: AppColors.accent.withValues(alpha: 0.24),
          ),
        ),
        Icon(Icons.music_note_rounded, size: 32, color: AppColors.accent),
      ],
    );
  }
}
