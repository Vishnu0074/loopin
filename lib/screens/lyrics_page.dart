import 'package:flutter/material.dart';
import '../models/song.dart';
import '../services/home_widget_service.dart';
import '../services/lyrics_service.dart';
import '../theme/app_theme.dart';

class LyricsPage extends StatefulWidget {
  final Song song;
  const LyricsPage({super.key, required this.song});

  @override
  State<LyricsPage> createState() => _LyricsPageState();
}

class _LyricsPageState extends State<LyricsPage> {
  final _service = LyricsService();
  LyricsData? _data;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final data = await _service.fetch(widget.song);
      if (!mounted) return;
      setState(() { _data = data; _loading = false; });
      final lines = data.text.split('\n').where((l) => l.trim().isNotEmpty).toList();
      final preview = lines.take(4).join('\n');
      await HomeWidgetService.updateLyrics(
        song: '${widget.song.title} · ${widget.song.artist}',
        text: preview.isNotEmpty ? preview : data.text,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() { _error = error; _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Lyrics')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.lyrics_outlined, size: 48, color: Colors.white38),
                        const SizedBox(height: 14),
                        Text(
                          _error.toString().replaceFirst('Bad state: ', ''),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: AppColors.muted),
                        ),
                        const SizedBox(height: 18),
                        OutlinedButton.icon(
                          onPressed: _load,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Try again'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(24, 18, 24, 50),
                  children: [
                    Text(widget.song.title, style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 5),
                    Text(widget.song.artist, style: const TextStyle(color: AppColors.accent, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 28),
                    SelectableText(
                      _data!.text,
                      style: const TextStyle(fontSize: 17, height: 1.75, color: Colors.white),
                    ),
                    if ((_data!.copyright ?? '').trim().isNotEmpty) ...[
                      const SizedBox(height: 28),
                      Text(_data!.copyright!, style: const TextStyle(color: Colors.white38, fontSize: 11)),
                    ],
                  ],
                ),
    );
  }
}
