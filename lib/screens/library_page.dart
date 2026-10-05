import 'package:flutter/material.dart';

import '../models/song.dart';
import '../services/audio_service.dart';
import '../theme/app_theme.dart';
import 'music_player_page.dart';

class LibraryPage extends StatelessWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final audio = GlobalAudioService();

    return Scaffold(
      appBar: AppBar(title: const Text('Your library')),
      body: StreamBuilder<List<Song>>(
        stream: audio.queueStream,
        initialData: audio.queue,
        builder: (context, snapshot) {
          final songs = snapshot.data ?? const <Song>[];
          if (songs.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(40),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.library_music_outlined, size: 54, color: Colors.white24),
                    const SizedBox(height: 18),
                    const Text('Your library is waiting', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    const Text(
                      'Start playing music and your current queue will appear here.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.muted, height: 1.4),
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.explore_rounded),
                      label: const Text('Discover music'),
                    ),
                  ],
                ),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            itemCount: songs.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, index) {
              final song = songs[index];
              final active = index == audio.currentIndex;
              return Material(
                color: active ? AppColors.surfaceElevated : AppColors.surface,
                borderRadius: BorderRadius.circular(18),
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(
                      song.imageUrl,
                      width: 56,
                      height: 56,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => Container(
                        width: 56,
                        height: 56,
                        color: AppColors.surfaceElevated,
                        child: const Icon(Icons.music_note_rounded),
                      ),
                    ),
                  ),
                  title: Text(
                    song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      color: active ? AppColors.accent : Colors.white,
                    ),
                  ),
                  subtitle: Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: IconButton(
                    tooltip: 'Play',
                    icon: Icon(
                      active ? Icons.graphic_eq_rounded : Icons.play_arrow_rounded,
                      color: AppColors.accent,
                    ),
                    onPressed: () async {
                      final player = await audio.player;
                      await player.seek(Duration.zero, index: index);
                      await player.play();
                      if (!context.mounted) return;
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const MusicPlayerPage()),
                      );
                    },
                  ),
                  onTap: () async {
                    final player = await audio.player;
                    await player.seek(Duration.zero, index: index);
                    await player.play();
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}
