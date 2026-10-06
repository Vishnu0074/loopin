import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/song.dart';
import '../services/audio_service.dart';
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
  final _audio = GlobalAudioService();
  final _scrollController = ScrollController();
  final List<GlobalKey> _lineKeys = [];

  LyricsData? _data;
  Object? _error;
  bool _loading = true;
  int? _activeLineIndex;
  bool _autoScroll = true;
  StreamSubscription<Duration>? _positionSub;

  @override
  void initState() {
    super.initState();
    _load();
    _subscribePosition();
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  void _subscribePosition() {
    _positionSub = _audio.positionStream.listen((position) {
      if (_data == null || !_data!.isSynced || !mounted) return;
      final newIndex = _calculateActiveLine(position);
      if (newIndex != _activeLineIndex) {
        setState(() {
          _activeLineIndex = newIndex;
        });
        if (_autoScroll && newIndex != null) {
          _scrollToActiveLine(newIndex);
        }
      }
    });
  }

  int? _calculateActiveLine(Duration pos) {
    if (_data == null || _data!.lines.isEmpty) return null;
    int? active;
    for (var i = 0; i < _data!.lines.length; i++) {
      final line = _data!.lines[i];
      if (line.time != null && line.time! <= pos) {
        active = i;
      } else if (line.time != null && line.time! > pos) {
        break;
      }
    }
    return active;
  }

  void _scrollToActiveLine(int index) {
    if (index < 0 || index >= _lineKeys.length) return;
    final key = _lineKeys[index];
    final currentContext = key.currentContext;
    if (currentContext != null) {
      Scrollable.ensureVisible(
        currentContext,
        alignment: 0.35,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _service.fetch(widget.song);
      if (!mounted) return;

      _lineKeys.clear();
      for (var i = 0; i < data.lines.length; i++) {
        _lineKeys.add(GlobalKey());
      }

      setState(() {
        _data = data;
        _loading = false;
        _activeLineIndex = _calculateActiveLine(_audio.currentPosition);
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
      const SnackBar(
        content: Text('Lyrics copied to clipboard'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _onLineTap(LyricLine line, int index) async {
    if (line.time != null) {
      HapticFeedback.selectionClick();
      await _audio.seek(line.time!);
      setState(() {
        _activeLineIndex = index;
        _autoScroll = true;
      });
      _scrollToActiveLine(index);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        title: const Text('Lyrics', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
        actions: [
          if (_data != null && _data!.isSynced)
            IconButton(
              icon: Icon(
                _autoScroll ? Icons.sync_rounded : Icons.sync_disabled_rounded,
                color: _autoScroll ? AppColors.accent : AppColors.muted,
                size: 22,
              ),
              tooltip: _autoScroll ? 'Auto-scroll on' : 'Auto-scroll paused',
              onPressed: () {
                setState(() => _autoScroll = !_autoScroll);
                if (_autoScroll && _activeLineIndex != null) {
                  _scrollToActiveLine(_activeLineIndex!);
                }
              },
            ),
          if (_data != null)
            IconButton(
              icon: const Icon(Icons.copy_rounded, size: 20),
              tooltip: 'Copy lyrics',
              onPressed: _copyLyrics,
            ),
          const SizedBox(width: 6),
        ],
      ),
      body: _loading
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: AppColors.accent),
                  SizedBox(height: 16),
                  Text('Fetching synchronized lyrics...', style: TextStyle(color: AppColors.muted, fontSize: 13)),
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
              : NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    if (notification is UserScrollNotification) {
                      // If user scrolls manually, pause auto-scroll temporarily until tapped
                    }
                    return false;
                  },
                  child: ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.fromLTRB(24, 12, 24, 90),
                    itemCount: _data!.lines.length + 2, // Header, Lines..., Footer
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return _buildHeader();
                      }
                      if (index == _data!.lines.length + 1) {
                        return _buildFooter();
                      }

                      final lineIndex = index - 1;
                      final line = _data!.lines[lineIndex];
                      final isActive = _data!.isSynced && lineIndex == _activeLineIndex;
                      final isPast = _data!.isSynced && _activeLineIndex != null && lineIndex < _activeLineIndex!;

                      return KeyedSubtree(
                        key: _lineKeys[lineIndex],
                        child: _buildLyricLine(line, lineIndex, isActive: isActive, isPast: isPast),
                      );
                    },
                  ),
                ),
      floatingActionButton: (_data != null && _data!.isSynced && !_autoScroll && _activeLineIndex != null)
          ? FloatingActionButton.extended(
              backgroundColor: AppColors.accent,
              foregroundColor: Colors.white,
              onPressed: () {
                setState(() => _autoScroll = true);
                if (_activeLineIndex != null) {
                  _scrollToActiveLine(_activeLineIndex!);
                }
              },
              icon: const Icon(Icons.navigation_rounded, size: 18),
              label: const Text('Sync with song', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
            )
          : null,
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.song.title,
            style: const TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              height: 1.2,
              letterSpacing: -0.3,
            ),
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
                    fontSize: 15,
                  ),
                ),
              ),
              if ((_data!.source ?? '').isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: _data!.isSynced ? AppColors.accent.withValues(alpha: 0.15) : AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: _data!.isSynced ? AppColors.accent.withValues(alpha: 0.4) : Colors.white12,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_data!.isSynced) ...[
                        const Icon(Icons.graphic_eq_rounded, size: 12, color: AppColors.accent),
                        const SizedBox(width: 4),
                      ],
                      Text(
                        _data!.source!,
                        style: TextStyle(
                          color: _data!.isSynced ? AppColors.accent : Colors.white60,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(color: Colors.white10),
        ],
      ),
    );
  }

  Widget _buildLyricLine(
    LyricLine line,
    int index, {
    required bool isActive,
    required bool isPast,
  }) {
    final hasTimestamp = line.time != null;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: InkWell(
        onTap: hasTimestamp ? () => _onLineTap(line, index) : null,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          padding: EdgeInsets.symmetric(
            horizontal: isActive ? 12 : 6,
            vertical: isActive ? 10 : 4,
          ),
          decoration: BoxDecoration(
            color: isActive ? AppColors.accent.withValues(alpha: 0.12) : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            border: isActive ? Border.all(color: AppColors.accent.withValues(alpha: 0.35)) : null,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (isActive)
                Container(
                  width: 4,
                  height: 24,
                  margin: const EdgeInsets.only(right: 12),
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(4),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.accent.withValues(alpha: 0.8),
                        blurRadius: 8,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: Text(
                  line.text,
                  style: TextStyle(
                    fontSize: isActive ? 22 : 17,
                    fontWeight: isActive ? FontWeight.w800 : FontWeight.w500,
                    height: 1.5,
                    letterSpacing: 0.2,
                    color: isActive
                        ? Colors.white
                        : isPast
                            ? Colors.white.withValues(alpha: 0.4)
                            : Colors.white.withValues(alpha: 0.65),
                    shadows: isActive
                        ? [
                            Shadow(
                              color: AppColors.accent.withValues(alpha: 0.6),
                              blurRadius: 12,
                            ),
                          ]
                        : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFooter() {
    if ((_data!.copyright ?? '').trim().isEmpty) {
      return const SizedBox(height: 40);
    }
    return Padding(
      padding: const EdgeInsets.only(top: 36, bottom: 20),
      child: Text(
        _data!.copyright!,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.35),
          fontSize: 11,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}
