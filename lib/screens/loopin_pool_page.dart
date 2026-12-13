import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../models/song.dart';
import '../services/app_storage.dart';
import '../services/audio_service.dart';
import '../services/youtube_music_catalog.dart';
import '../services/playlist_service.dart';
import '../theme/app_theme.dart';

class LoopinPoolPage extends StatefulWidget {
  const LoopinPoolPage({super.key});

  @override
  State<LoopinPoolPage> createState() => _LoopinPoolPageState();
}

class _LoopinPoolPageState extends State<LoopinPoolPage> {
  final _playlists = PlaylistService();
  final _storage = AppStorage();
  static const _poolCacheKey = 'loopin_pool_cache';
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  List<Map<String, dynamic>> _songs = [];
  List<Song> _searchResults = [];
  List<Song> _mostReplayed = [];
  final Set<String> _pendingSongIds = {};
  int? _poolId;
  bool _loading = true;
  bool _loadingMostReplayed = true;
  bool _searching = false;
  bool _playing = false;
  String? _error;
  String? _searchError;
  Timer? _debounce;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _initLoad();
    _loadMostReplayed();
  }

  Future<void> _initLoad() async {
    final hadCache = await _restoreCache();
    await _load(showSpinner: !hadCache);
  }

  Future<bool> _restoreCache() async {
    try {
      final raw = await _storage.read(key: _poolCacheKey);
      if (raw == null || raw.isEmpty || !mounted) return false;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return false;
      final cachedId = (decoded['id'] as num?)?.toInt();
      final cachedSongs = (decoded['songs'] as List? ?? const [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      if (cachedId == null) return false;
      setState(() {
        _poolId = cachedId;
        _songs = cachedSongs;
        _loading = false;
        _error = null;
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _saveCache() async {
    final id = _poolId;
    if (id == null) return;
    try {
      await _storage.write(
        key: _poolCacheKey,
        value: jsonEncode({'id': id, 'songs': _songs}),
      );
    } catch (_) {}
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _load({bool showSpinner = true}) async {
    if (showSpinner) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final data = await _playlists.getOrCreatePool();
      if (!mounted) return;
      setState(() {
        _poolId = (data['id'] as num).toInt();
        _songs = (data['songs'] as List? ?? const [])
            .whereType<Map>()
            .map((row) => Map<String, dynamic>.from(row))
            .toList();
        _loading = false;
        _error = null;
      });
      unawaited(_saveCache());
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (showSpinner || _songs.isEmpty) {
          _error = error.toString();
        }
      });
    }
  }

  Future<void> _loadMostReplayed() async {
    if (mounted) setState(() => _loadingMostReplayed = true);
    try {
      final songs = await _playlists.mostReplayed(limit: 8);
      if (mounted) {
        setState(() {
          _mostReplayed = songs;
          _loadingMostReplayed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingMostReplayed = false);
      // Pool editing and playback remain available if history is unavailable.
    }
  }

  void _search(String query) {
    _debounce?.cancel();
    final request = ++_request;
    final clean = query.trim();
    if (clean.isEmpty) {
      setState(() {
        _searchResults = [];
        _searching = false;
        _searchError = null;
      });
      return;
    }
    setState(() {
      _searching = true;
      _searchError = null;
    });
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      if (!mounted || request != _request) return;
      try {
        final results = await YouTubeMusicCatalog().search(clean, pages: 2, limit: 20);
        if (!mounted || request != _request) return;
        setState(() {
          _searchResults = results
              .where((song) => !Song.isBlockedAlbum(song.album))
              .toList();
          _searching = false;
          _searchError = null;
        });
      } catch (_) {
        if (!mounted || request != _request) return;
        setState(() {
          _searchResults = [];
          _searching = false;
          _searchError = 'Could not search songs right now.';
        });
      }
    });
  }

  Song _toSong(Map<String, dynamic> row) => Song(
    id: row['song_id']?.toString() ?? row['id']?.toString() ?? '',
    title: row['title']?.toString() ?? 'Unknown Title',
    artist: row['artist']?.toString() ?? 'Unknown Artist',
    album: row['album']?.toString(),
    imageUrl: Song.highQualityArtworkUrl(row['image_url']?.toString()),
    mediaUrl: '',
  );

  bool _contains(String id) => _songs.any((row) =>
      (row['song_id'] ?? row['id'])?.toString() == id);

  Map<String, dynamic> _toRow(Song song) => {
    'song_id': song.id,
    'id': song.id,
    'title': song.title,
    'artist': song.artist,
    'album': song.album ?? '',
    'image_url': song.imageUrl,
  };

  Future<void> _addSong(Song song, {bool showFeedback = true}) async {
    final id = _poolId;
    if (id == null ||
        _pendingSongIds.contains(song.id) ||
        _contains(song.id)) {
      return;
    }
    final optimisticRow = _toRow(song);
    setState(() {
      _pendingSongIds.add(song.id);
      _songs = [..._songs, optimisticRow];
    });
    unawaited(_saveCache());
    try {
      await _playlists.addPoolSong(id, song);
      if (mounted && showFeedback) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${song.title} added to Loopin Pool')),
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _songs = _songs
              .where((r) => (r['song_id'] ?? r['id'])?.toString() != song.id)
              .toList();
        });
        unawaited(_saveCache());
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    } finally {
      if (mounted) setState(() => _pendingSongIds.remove(song.id));
    }
  }

  Future<void> _removeSong(Map<String, dynamic> row) async {
    final id = _poolId;
    final songId = (row['song_id'] ?? row['id'])?.toString() ?? '';
    if (id == null || songId.isEmpty || _pendingSongIds.contains(songId)) {
      return;
    }
    final previous = List<Map<String, dynamic>>.of(_songs);
    setState(() {
      _pendingSongIds.add(songId);
      _songs = _songs
          .where((r) => (r['song_id'] ?? r['id'])?.toString() != songId)
          .toList();
    });
    unawaited(_saveCache());
    try {
      await _playlists.removePoolSong(id, songId);
    } catch (error) {
      if (mounted) {
        setState(() => _songs = previous);
        unawaited(_saveCache());
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    } finally {
      if (mounted) setState(() => _pendingSongIds.remove(songId));
    }
  }

  Future<void> _playPool({Song? startSong}) async {
    if (_playing || (_songs.isEmpty && startSong == null)) return;
    setState(() => _playing = true);
    try {
      if (startSong != null && !_contains(startSong.id)) {
        await _addSong(startSong, showFeedback: false);
      }
      final songs = _songs.map(_toSong).toList();
      if (songs.isEmpty) return;
      final startIndex = startSong == null
          ? 0
          : songs.indexWhere((song) => song.id == startSong.id);
      await GlobalAudioService().playPool(
        songs,
        initialIndex: startIndex < 0 ? 0 : startIndex,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    } finally {
      if (mounted) setState(() => _playing = false);
    }
  }

  Widget _songTile(Song song, {Widget? trailing}) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: song.imageUrl.isEmpty
            ? Container(width: 48, height: 48, color: AppColors.surfaceElevated,
                child: const Icon(Icons.music_note_rounded))
            : Image.network(song.imageUrl, width: 48, height: 48, fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(width: 48, height: 48,
                    color: AppColors.surfaceElevated,
                    child: const Icon(Icons.music_note_rounded))),
      ),
      title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: TextStyle(color: AppColors.muted, fontSize: 12)),
      trailing: trailing,
      onTap: () => _playPool(startSong: song),
    );
  }

  Widget _trailingSpinner() => const Padding(
    padding: EdgeInsets.all(12),
    child: SizedBox(
      width: 18,
      height: 18,
      child: CircularProgressIndicator(strokeWidth: 2),
    ),
  );

  Widget _addTrailingButton(Song song, {required String addedTooltip}) {
    if (_pendingSongIds.contains(song.id)) return _trailingSpinner();
    final added = _contains(song.id);
    return IconButton(
      tooltip: added ? addedTooltip : 'Add to Pool',
      onPressed: added ? null : () => _addSong(song),
      icon: Icon(
        added ? Icons.check_circle : Icons.add_circle_outline,
        color: AppColors.accent,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Loopin Pool', style: TextStyle(fontWeight: FontWeight.w800)),
        backgroundColor: AppColors.background,
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading
                ? null
                : () {
                    _load();
                    _loadMostReplayed();
                  },
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: _load, child: const Text('Retry')),
                  ]),
                ))
              : RefreshIndicator(
                  onRefresh: () async { await _load(); await _loadMostReplayed(); },
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(22),
                          gradient: LinearGradient(
                            colors: [AppColors.accent.withValues(alpha: .24), AppColors.surfaceElevated],
                            begin: Alignment.topLeft, end: Alignment.bottomRight,
                          ),
                          border: Border.all(color: AppColors.accent.withValues(alpha: .25)),
                        ),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Icon(Icons.all_inclusive_rounded, color: AppColors.accent, size: 30),
                          const SizedBox(height: 12),
                          const Text('Your music. Your loop.',
                              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 5),
                          Text('${_songs.length} tracks · Repeats the full Pool automatically',
                              style: TextStyle(color: AppColors.muted, fontSize: 13)),
                          const SizedBox(height: 16),
                          SizedBox(width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: _songs.isEmpty || _playing ? null : _playPool,
                              icon: _playing
                                  ? const SizedBox(width: 16, height: 16,
                                      child: CircularProgressIndicator(strokeWidth: 2))
                                  : const Icon(Icons.play_arrow_rounded),
                              label: Text(_playing ? 'Starting Pool…' : 'Play Pool'),
                            ),
                          ),
                        ]),
                      ),
                      const SizedBox(height: 24),
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _searchController,
                        builder: (context, value, _) => TextField(
                          controller: _searchController,
                          focusNode: _searchFocus,
                          onChanged: _search,
                          textInputAction: TextInputAction.search,
                          decoration: InputDecoration(
                            hintText: 'Find songs to add to your Pool',
                            prefixIcon: const Icon(Icons.search_rounded),
                            suffixIcon: value.text.isEmpty
                                ? null
                                : IconButton(
                                    onPressed: () {
                                      _debounce?.cancel();
                                      _request++;
                                      _searchController.clear();
                                      setState(() {
                                        _searchResults = [];
                                        _searching = false;
                                        _searchError = null;
                                      });
                                    },
                                    icon: const Icon(Icons.close_rounded),
                                  ),
                            filled: true,
                            fillColor: AppColors.surface,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(16),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      if (_searching)
                        const Padding(
                          padding: EdgeInsets.all(18),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (_searchError != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: Text(
                            _searchError!,
                            style: TextStyle(color: AppColors.muted, fontSize: 12),
                          ),
                        )
                      else if (_searchController.text.trim().isNotEmpty &&
                          _searchResults.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: Text(
                            'No matching songs found.',
                            style: TextStyle(color: AppColors.muted, fontSize: 12),
                          ),
                        ),
                      if (_searchResults.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        const Text('SEARCH RESULTS', style: TextStyle(
                            fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.1)),
                        ..._searchResults.map((song) => _songTile(
                          song,
                          trailing: _addTrailingButton(
                            song,
                            addedTooltip: 'Already added',
                          ),
                        )),
                      ],
                      const SizedBox(height: 24),
                      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        const Text('YOUR POOL', style: TextStyle(
                            fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.1)),
                        Text('${_songs.length} tracks', style: TextStyle(color: AppColors.muted, fontSize: 12)),
                      ]),
                      const SizedBox(height: 8),
                      if (_songs.isEmpty)
                        Padding(padding: const EdgeInsets.symmetric(vertical: 28),
                          child: Column(children: [
                            Icon(Icons.queue_music_rounded, size: 38, color: AppColors.muted),
                            const SizedBox(height: 8),
                            Text('Your Pool is empty', style: TextStyle(color: AppColors.muted)),
                            const SizedBox(height: 4),
                            Text('Search above and add as many songs as you like.',
                                style: TextStyle(color: AppColors.muted, fontSize: 12)),
                          ]),
                        )
                      else
                        ..._songs.map((row) {
                          final song = _toSong(row);
                          final pending = _pendingSongIds.contains(song.id);
                          return _songTile(
                            song,
                            trailing: pending
                                ? _trailingSpinner()
                                : IconButton(
                                    tooltip: 'Remove from Pool',
                                    onPressed: () => _removeSong(row),
                                    icon: Icon(
                                      Icons.remove_circle_outline,
                                      color: AppColors.muted,
                                    ),
                                  ),
                          );
                        }),
                      const SizedBox(height: 26),
                      const Text('MOST REPLAYED', style: TextStyle(
                          fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.1)),
                      const SizedBox(height: 4),
                      Text('Based on your listening history', style: TextStyle(color: AppColors.muted, fontSize: 12)),
                      const SizedBox(height: 8),
                      if (_loadingMostReplayed && _mostReplayed.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Center(
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        )
                      else if (_mostReplayed.isEmpty)
                        Text('Your replay chart will appear as you listen.',
                            style: TextStyle(color: AppColors.muted, fontSize: 12))
                      else
                        ..._mostReplayed.map((song) => _songTile(
                          song,
                          trailing: _addTrailingButton(
                            song,
                            addedTooltip: 'Already in Pool',
                          ),
                        )),
                    ],
                  ),
                ),
    );
  }
}
