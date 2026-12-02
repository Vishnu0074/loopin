import 'dart:async';

import 'package:flutter/material.dart';

import '../models/song.dart';
import '../services/audio_service.dart';
import '../services/monochrome_api.dart';
import '../services/playlist_service.dart';
import '../theme/app_theme.dart';

class LoopinPoolPage extends StatefulWidget {
  const LoopinPoolPage({super.key});

  @override
  State<LoopinPoolPage> createState() => _LoopinPoolPageState();
}

class _LoopinPoolPageState extends State<LoopinPoolPage> {
  final _playlists = PlaylistService();
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  List<Map<String, dynamic>> _songs = [];
  List<Song> _searchResults = [];
  List<Song> _mostReplayed = [];
  int? _poolId;
  bool _loading = true;
  bool _searching = false;
  bool _adding = false;
  bool _playing = false;
  String? _error;
  Timer? _debounce;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _load();
    _loadMostReplayed();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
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
      });
    } catch (error) {
      if (!mounted) return;
      setState(() { _loading = false; _error = error.toString(); });
    }
  }

  Future<void> _loadMostReplayed() async {
    try {
      final songs = await _playlists.mostReplayed(limit: 8);
      if (mounted) setState(() => _mostReplayed = songs);
    } catch (_) {
      // Pool editing and playback remain available if history is unavailable.
    }
  }

  void _search(String query) {
    _debounce?.cancel();
    final request = ++_request;
    if (query.trim().isEmpty) {
      setState(() { _searchResults = []; _searching = false; });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      if (!mounted) return;
      setState(() => _searching = true);
      try {
        final results = await MonochromeApi().search(query, pages: 2, limit: 20);
        if (!mounted || request != _request) return;
        setState(() {
          _searchResults = results.where((song) => !Song.isBlockedAlbum(song.album)).toList();
          _searching = false;
        });
      } catch (_) {
        if (!mounted || request != _request) return;
        setState(() { _searchResults = []; _searching = false; });
      }
    });
  }

  Song _toSong(Map<String, dynamic> row) => Song(
    id: row['song_id']?.toString() ?? row['id']?.toString() ?? '',
    title: row['title']?.toString() ?? 'Unknown Title',
    artist: row['artist']?.toString() ?? 'Unknown Artist',
    album: row['album']?.toString(),
    imageUrl: row['image_url']?.toString() ?? '',
    mediaUrl: '',
  );

  bool _contains(String id) => _songs.any((row) =>
      (row['song_id'] ?? row['id'])?.toString() == id);

  Future<void> _addSong(Song song) async {
    final id = _poolId;
    if (id == null || _adding || _contains(song.id)) return;
    setState(() => _adding = true);
    try {
      await _playlists.addPoolSong(id, song);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${song.title} added to Loopin Pool')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _removeSong(Map<String, dynamic> row) async {
    final id = _poolId;
    final songId = (row['song_id'] ?? row['id'])?.toString() ?? '';
    if (id == null || songId.isEmpty) return;
    try {
      await _playlists.removePoolSong(id, songId);
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    }
  }

  Future<void> _playPool({Song? startSong}) async {
    if (_playing || (_songs.isEmpty && startSong == null)) return;
    setState(() => _playing = true);
    try {
      if (startSong != null && !_contains(startSong.id)) {
        await _addSong(startSong);
        await _load();
      }
      final songs = _songs.map(_toSong).toList();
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
            onPressed: () { _load(); _loadMostReplayed(); },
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
                      TextField(
                        controller: _searchController,
                        focusNode: _searchFocus,
                        onChanged: _search,
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          hintText: 'Find songs to add to your Pool',
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: _searchController.text.isEmpty ? null : IconButton(
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchResults = []);
                            },
                            icon: const Icon(Icons.close_rounded),
                          ),
                          filled: true,
                          fillColor: AppColors.surface,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16),
                              borderSide: BorderSide.none),
                        ),
                      ),
                      if (_searching)
                        const Padding(padding: EdgeInsets.all(18),
                            child: Center(child: CircularProgressIndicator())),
                      if (_searchResults.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        const Text('SEARCH RESULTS', style: TextStyle(
                            fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.1)),
                        ..._searchResults.map((song) => _songTile(
                          song,
                          trailing: IconButton(
                            tooltip: _contains(song.id) ? 'Already added' : 'Add to Pool',
                            onPressed: _adding || _contains(song.id) ? null : () => _addSong(song),
                            icon: Icon(_contains(song.id) ? Icons.check_circle : Icons.add_circle_outline,
                                color: AppColors.accent),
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
                          return _songTile(song, trailing: IconButton(
                            tooltip: 'Remove from Pool',
                            onPressed: () => _removeSong(row),
                            icon: Icon(Icons.remove_circle_outline, color: AppColors.muted),
                          ));
                        }),
                      const SizedBox(height: 26),
                      const Text('MOST REPLAYED', style: TextStyle(
                          fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.1)),
                      const SizedBox(height: 4),
                      Text('Based on your listening history', style: TextStyle(color: AppColors.muted, fontSize: 12)),
                      const SizedBox(height: 8),
                      if (_mostReplayed.isEmpty)
                        Text('Your replay chart will appear as you listen.',
                            style: TextStyle(color: AppColors.muted, fontSize: 12))
                      else
                        ..._mostReplayed.map((song) => _songTile(
                          song,
                          trailing: IconButton(
                            tooltip: _contains(song.id) ? 'Already in Pool' : 'Add to Pool',
                            onPressed: _contains(song.id) ? null : () => _addSong(song),
                            icon: Icon(_contains(song.id) ? Icons.check_circle : Icons.add_circle_outline,
                                color: AppColors.accent),
                          ),
                        )),
                    ],
                  ),
                ),
    );
  }
}
