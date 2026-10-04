import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import '../services/audio_service.dart';
import '../theme/app_theme.dart';
import 'music_player_page.dart';

class Song {
  final String id;
  final String title;
  final String artist;
  final String imageUrl;
  final String mediaUrl;

  const Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.imageUrl,
    required this.mediaUrl,
  });
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _search = TextEditingController();
  final _player = GlobalAudioService().audioPlayer;
  final _api = _ITunesApi();
  final _categories = const ['Malayalam', 'Hindi', 'Tamil', 'English', 'Pop', 'Lofi', 'Trending'];
  List<Song> _songs = const [];
  String _selected = 'Malayalam';
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load(_selected);
  }

  Future<void> _load(String query) async {
    final clean = query.trim();
    if (clean.isEmpty) return;
    setState(() { _selected = clean; _loading = true; });
    try {
      final songs = await _api.search(clean);
      if (!mounted) return;
      setState(() => _songs = songs);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to load music right now.')),
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
              child: Row(
                children: [
                  Image.asset('assets/images/Lloopin.png', height: 34),
                  const Spacer(),
                  IconButton(onPressed: () {}, icon: const Icon(Icons.settings_outlined)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
              child: TextField(
                controller: _search,
                textInputAction: TextInputAction.search,
                onSubmitted: _load,
                decoration: InputDecoration(
                  hintText: 'Search songs, artists...',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.arrow_forward_rounded),
                    onPressed: () => _load(_search.text),
                  ),
                ),
              ),
            ),
            SizedBox(
              height: 44,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                scrollDirection: Axis.horizontal,
                itemCount: _categories.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final item = _categories[i];
                  final selected = item == _selected;
                  return ChoiceChip(
                    label: Text(item),
                    selected: selected,
                    onSelected: (_) => _load(item),
                    selectedColor: AppColors.accent,
                    backgroundColor: AppColors.surface,
                    labelStyle: TextStyle(color: selected ? Colors.white : Colors.white70),
                    side: BorderSide.none,
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _songs.isEmpty
                      ? const Center(child: Text('No songs found', style: TextStyle(color: Colors.white60)))
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
                          itemCount: _songs.length,
                          itemBuilder: (_, i) {
                            final song = _songs[i];
                            return Card(
                              color: AppColors.surface,
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                leading: ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: Image.network(
                                    song.imageUrl,
                                    width: 56,
                                    height: 56,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) => const Icon(Icons.music_note, size: 40),
                                  ),
                                ),
                                title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                                subtitle: Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                                trailing: IconButton(
                                  icon: const Icon(Icons.play_circle_fill, color: AppColors.accent, size: 34),
                                  onPressed: () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => MusicPlayerPage(
                                        title: song.title,
                                        artist: song.artist,
                                        imageUrl: song.imageUrl,
                                        mediaUrl: song.mediaUrl,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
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
          imageUrl: art.replaceFirst('100x100', '600x600'),
          mediaUrl: (item['previewUrl'] ?? '').toString(),
        );
      }).where((s) => s.mediaUrl.isNotEmpty).toList();
    } finally {
      client.close();
    }
  }
}
