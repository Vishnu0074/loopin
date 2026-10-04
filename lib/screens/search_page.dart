import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../models/song.dart';
import '../services/audio_service.dart';
import '../theme/app_theme.dart';
import 'music_player_page.dart';

class SearchPage extends StatefulWidget {
  final String? initialQuery;

  const SearchPage({super.key, this.initialQuery});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _search = TextEditingController();
  final _api = _ITunesApi();
  final _audio = GlobalAudioService();

  List<Song> _songs = const [];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _search.text = widget.initialQuery ?? '';
    if (_search.text.isNotEmpty) _load(_search.text);
  }

  Future<void> _load(String query) async {
    final clean = query.trim();
    if (clean.isEmpty) return;
    setState(() => _loading = true);
    try {
      final songs = await _api.search(clean);
      if (mounted) setState(() => _songs = songs);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to load music right now.')),
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _play(Song song) async {
    await _audio.playSong(song, context: _songs);
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const MusicPlayerPage()),
    );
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
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                        itemCount: _songs.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, index) {
                          final song = _songs[index];
                          return Card(
                            color: AppColors.surface,
                            child: ListTile(
                              contentPadding: const EdgeInsets.all(8),
                              leading: ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.network(
                                  song.imageUrl,
                                  width: 58,
                                  height: 58,
                                  fit: BoxFit.cover,
                                ),
                              ),
                              title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                              trailing: IconButton(
                                icon: const Icon(Icons.play_circle_fill, color: AppColors.accent, size: 34),
                                onPressed: () => _play(song),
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

class _ITunesApi {
  Future<List<Song>> search(String term) async {
    final uri = Uri.https('itunes.apple.com', '/search', {
      'term': term,
      'media': 'music',
      'entity': 'song',
      'country': 'IN',
      'limit': '30',
    });
    final client = HttpClient();
    try {
      final request = await client.getUrl(uri);
      final reply = await request.close();
      if (reply.statusCode != 200) throw Exception('API error');
      final body = await reply.transform(const Utf8Decoder()).join();
      final data = jsonDecode(body) as Map<String, dynamic>;
      final items = data['results'];
      if (items is! List) return const [];
      return items.whereType<Map>().map((item) {
        final art = (item['artworkUrl100'] ?? '').toString();
        return Song(
          id: (item['trackId'] ?? '').toString(),
          title: (item['trackName'] ?? 'Unknown Title').toString(),
          artist: (item['artistName'] ?? 'Unknown Artist').toString(),
          album: (item['collectionName'] ?? 'Loopin').toString(),
          imageUrl: art.replaceFirst('100x100', '600x600'),
          mediaUrl: (item['previewUrl'] ?? '').toString(),
        );
      }).where((song) => song.mediaUrl.isNotEmpty).toList();
    } finally {
      client.close();
    }
  }
}
