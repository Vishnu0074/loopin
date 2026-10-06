import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _service.fetch(widget.song);
      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
      });
      final lines = data.text.split('\n').where((l) => l.trim().isNotEmpty).toList();
      final preview = lines.take(4).join('\n');
      await HomeWidgetService.updateLyrics(
        song: '${widget.song.title} · ${widget.song.artist}',
        text: preview.isNotEmpty ? preview : data.text,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  void _copyLyrics() {
    if (_data == null) return;
    Clipboard.setData(ClipboardData(text: '${widget.song.title} - ${widget.song.artist}\n\n${_data!.text}'));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Lyrics copied to clipboard')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Lyrics', style: TextStyle(fontWeight: FontWeight.w700)),
        actions: [
          if (_data != null)
            IconButton(
              icon: const Icon(Icons.copy_rounded, size: 20),
              tooltip: 'Copy lyrics',
              onPressed: _copyLyrics,
            ),
        ],
      ),
      body: _loading
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: AppColors.accent),
                  SizedBox(height: 16),
                  Text('Fetching lyrics...', style: TextStyle(color: AppColors.muted, fontSize: 13)),
                ],
              ),
            )
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.lyrics_outlined, size: 54, color: Colors.white24),
                        const SizedBox(height: 16),
                        Text(
                          _error.toString().replaceFirst('Bad state: ', '').replaceFirst('Exception: ', ''),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: AppColors.muted, fontSize: 14),
                        ),
                        const SizedBox(height: 20),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.surfaceElevated,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: _load,
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('Try again'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(24, 18, 24, 60),
                  children: [
                    Text(
                      widget.song.title,
                      style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, height: 1.2),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.song.artist,
                            style: const TextStyle(
                              color: AppColors.accent,
                              fontWeight: FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                        ),
                        if ((_data!.source ?? '').isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceElevated,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.white12),
                            ),
                            child: Text(
                              _data!.source!,
                              style: const TextStyle(color: Colors.white60, fontSize: 10, fontWeight: FontWeight.w600),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 28),
                    SelectableText(
                      _data!.text,
                      style: const TextStyle(fontSize: 18, height: 1.85, color: Colors.white, letterSpacing: 0.2),
                    ),
                    if ((_data!.copyright ?? '').trim().isNotEmpty) ...[
                      const SizedBox(height: 32),
                      Text(_data!.copyright!, style: const TextStyle(color: Colors.white38, fontSize: 11)),
                    ],
                  ],
                ),
    );
  }
}
