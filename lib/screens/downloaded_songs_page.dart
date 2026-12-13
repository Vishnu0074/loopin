import 'package:flutter/material.dart';

import '../models/song.dart';
import '../services/audio_service.dart';
import '../services/local_music_store.dart';
import '../theme/app_theme.dart';

class DownloadedSongsPage extends StatefulWidget {
  const DownloadedSongsPage({super.key});

  @override
  State<DownloadedSongsPage> createState() => _DownloadedSongsPageState();
}

class _DownloadedSongsPageState extends State<DownloadedSongsPage> {
  final _store = LocalMusicStore();
  List<Song> _songs = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final songs = await _store.downloadedSongs();
      if (mounted) setState(() => _songs = songs);
    } catch (_) {
      if (mounted) setState(() => _songs = const []);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _play(Song song) async {
    try {
      await GlobalAudioService().playSong(song, context: _songs);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not play downloaded audio: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Scaffold(
      appBar: AppBar(title: const Text('Downloads')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _songs.isEmpty
              ? Center(
                  child: Text(
                    'No downloaded audio yet',
                    style: TextStyle(color: palette.muted),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  itemCount: _songs.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 1, color: palette.divider, indent: 76),
                  itemBuilder: (context, index) {
                    final song = _songs[index];
                    return ListTile(
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: song.imageUrl.isEmpty
                            ? Container(
                                width: 48,
                                height: 48,
                                color: palette.surfaceElevated,
                                child: const Icon(Icons.music_note_rounded),
                              )
                            : Image.network(
                                song.imageUrl,
                                width: 48,
                                height: 48,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) => Container(
                                  width: 48,
                                  height: 48,
                                  color: palette.surfaceElevated,
                                  child: const Icon(Icons.music_note_rounded),
                                ),
                              ),
                      ),
                      title: Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: IconButton(
                        tooltip: 'Play offline',
                        onPressed: () => _play(song),
                        icon: const Icon(Icons.play_circle_outline_rounded),
                      ),
                      onTap: () => _play(song),
                    );
                  },
                ),
    );
  }
}
