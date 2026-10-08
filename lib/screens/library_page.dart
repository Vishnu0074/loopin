import 'package:flutter/material.dart';
import '../models/song.dart';
import '../services/audio_service.dart';
import '../services/recommendation_service.dart';
import '../theme/app_theme.dart';
import 'music_player_page.dart';
import 'playlists_page.dart';
import '../widgets/loopin_snackbar.dart';

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});
  @override State<LibraryPage> createState() => _LibraryPageState();
}
class _LibraryPageState extends State<LibraryPage> {
  final _recommendations = RecommendationService();
  List<Song> _liked = const [];
  bool _loadingLikes = true;
  @override void initState() { super.initState(); _loadLikes(); }
  Future<void> _loadLikes() async {
    try {
      final liked = await _recommendations.loadLikedSongs();
      if (!mounted) return;
      setState(() { _liked = liked; _loadingLikes = false; });
    } catch (_) { if (mounted) setState(() => _loadingLikes = false); }
  }
  Future<void> _play(Song song) async {
    try {
      await GlobalAudioService().playSong(song);
      if (!mounted) return;
      Navigator.push(context, MaterialPageRoute(builder: (_) => const MusicPlayerPage()));
    } catch (error) {
      if (mounted) LoopinSnackBar.show(context, error.toString());
    }
  }
  @override Widget build(BuildContext context) {
    final audio = GlobalAudioService();
    return Scaffold(
      appBar: AppBar(title: const Text('Your library')),
      body: RefreshIndicator(
        onRefresh: _loadLikes,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            Row(children: [const Expanded(child: Text('Playlists', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800))), TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PlaylistsPage())), child: const Text('Open'))]),
            Card(child: ListTile(leading: const Icon(Icons.queue_music_rounded), title: const Text('Your playlists'), subtitle: const Text('Create, reorder and build playlists from search, likes and recent plays.'), trailing: const Icon(Icons.chevron_right_rounded), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PlaylistsPage())))),
            const SizedBox(height: 22),
            const Text('Liked songs', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            if (_loadingLikes)
              const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
            else if (_liked.isEmpty)
              const Card(child: ListTile(leading: Icon(Icons.favorite_border_rounded), title: Text('No liked songs yet'), subtitle: Text('Like a song and it will stay in your library.')))
            else
              ..._liked.map((song) => Card(child: ListTile(
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: Image.network(song.imageUrl, width: 52, height: 52, fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => const SizedBox(width: 52, height: 52, child: ColoredBox(color: AppColors.surfaceElevated, child: Icon(Icons.music_note_rounded))),
                )),
                title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: const Icon(Icons.favorite_rounded, color: AppColors.accent),
                onTap: () => _play(song),
              ))),
            const SizedBox(height: 28),
            const Text('Current queue', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            StreamBuilder<List<Song>>(
              stream: audio.queueStream, initialData: audio.queue,
              builder: (context, snapshot) {
                final songs = snapshot.data ?? const <Song>[];
                if (songs.isEmpty) return const Card(child: ListTile(leading: Icon(Icons.queue_music_rounded), title: Text('Your queue is empty')));
                return Column(children: songs.asMap().entries.map((entry) {
                  final index = entry.key; final song = entry.value; final active = index == audio.currentIndex;
                  return Card(
                    color: active ? AppColors.surfaceElevated : AppColors.surface,
                    child: ListTile(
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: Image.network(song.imageUrl, width: 52, height: 52, fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const SizedBox(width: 52, height: 52, child: ColoredBox(color: AppColors.surfaceElevated, child: Icon(Icons.music_note_rounded))),
                      )),
                      title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: Icon(active ? Icons.graphic_eq_rounded : Icons.play_arrow_rounded, color: AppColors.accent),
                      onTap: () async {
                        final player = await audio.player;
                        await player.seek(Duration.zero, index: index);
                        await player.play();
                      },
                    ),
                  );
                }).toList());
              },
            ),
          ],
        ),
      ),
    );
  }
}
