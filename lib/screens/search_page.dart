import 'package:flutter/material.dart';

import '../models/song.dart';
import '../services/audio_service.dart';
import '../services/monochrome_api.dart';
import '../theme/app_theme.dart';
import '../services/service_config_service.dart';
import 'music_player_page.dart';
import '../widgets/loopin_snackbar.dart';

class SearchPage extends StatefulWidget {
  final String? initialQuery;

  const SearchPage({super.key, this.initialQuery});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _search = TextEditingController();
  final _api = MonochromeApi();
  final _audio = GlobalAudioService();
  final _services = ServiceConfigService();

  List<Song> _songs = const [];
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = true;
  int _nextPage = 3;
  String? _playingId;

  @override
  void initState() {
    super.initState();
    _search.text = widget.initialQuery ?? '';
    if (_search.text.isNotEmpty) _load(_search.text);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load(String query) async {
    if (!await _services.enabled('search')) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(await _services.message('search'))),
        );
      }
      return;
    }
    final clean = query.trim();
    if (clean.isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();

    setState(() => _loading = true);
    try {
      final songs = await _api.search(clean, pages: 2);
      if (mounted) setState(() { _songs = songs; _nextPage = 3; _hasMore = songs.isNotEmpty; });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to load music right now.')),
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore || _search.text.trim().isEmpty) return;
    setState(() => _loadingMore = true);
    try {
      final page = await _api.searchPage(_search.text.trim(), page: _nextPage, limit: 20);
      if (!mounted) return;
      final existing = _songs.map((song) => song.id).toSet();
      final fresh = page.where((song) => existing.add(song.id)).toList();
      setState(() {
        _songs = [..._songs, ...fresh];
        _nextPage++;
        _hasMore = page.length >= 20 && fresh.isNotEmpty;
        _loadingMore = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _play(Song song) async {
    if (_playingId != null) return;

    setState(() => _playingId = song.id);
    try {
      await _audio.playSong(song);
      if (!mounted) return;

      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const MusicPlayerPage()),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to play this song right now.')),
      );
    } finally {
      if (mounted) setState(() => _playingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Search')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
            child: TextField(
              controller: _search,
              autofocus: widget.initialQuery == null,
              textInputAction: TextInputAction.search,
              onSubmitted: _load,
              decoration: InputDecoration(
                hintText: 'Search songs, artists, albums...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.arrow_forward_rounded),
                  onPressed: () => _load(_search.text),
                ),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _songs.isEmpty
                    ? const Center(
                        child: Text(
                          'Search for a song, artist or album',
                          style: TextStyle(color: AppColors.muted),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                        itemCount: _songs.length + (_hasMore ? 1 : 0),
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, index) {
                          if (index == _songs.length) {
                            return Padding(
                              padding: const EdgeInsets.only(top: 8, bottom: 24),
                              child: OutlinedButton.icon(
                                onPressed: _loadingMore ? null : _loadMore,
                                icon: _loadingMore
                                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                                    : const Icon(Icons.expand_more_rounded),
                                label: Text(_loadingMore ? 'Loading more…' : 'Load more songs'),
                              ),
                            );
                          }
                          final song = _songs[index];
                          final isOpening = _playingId == song.id;
                          final isBusy = _playingId != null;

                          return Material(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(16),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: isBusy ? null : () => _play(song),
                              borderRadius: BorderRadius.circular(16),
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Row(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: Image.network(
                                        song.imageUrl,
                                        width: 58,
                                        height: 58,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) => Container(
                                          width: 58,
                                          height: 58,
                                          color: AppColors.surfaceElevated,
                                          child: const Icon(
                                            Icons.music_note_rounded,
                                            color: AppColors.muted,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            song.title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            song.artist,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: AppColors.muted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    SizedBox(
                                      width: 44,
                                      height: 44,
                                      child: Center(
                                        child: isOpening
                                            ? const SizedBox(
                                                width: 22,
                                                height: 22,
                                                child:
                                                    CircularProgressIndicator(
                                                  strokeWidth: 2,
                                                ),
                                              )
                                            : Icon(
                                                Icons.play_circle_fill,
                                                color: isBusy
                                                    ? Colors.white24
                                                    : AppColors.accent,
                                                size: 34,
                                              ),
                                      ),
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
