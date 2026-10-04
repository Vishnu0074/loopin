import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:audio_service/audio_service.dart';
import '../services/audio_service.dart';

class MusicPlayerPage extends StatefulWidget {
  final String title;
  final String artist;
  final String imageUrl;
  final String mediaUrl;
  final List<String>? playlistUrls;
  final int? currentIndex;

  const MusicPlayerPage({
    super.key,
    required this.title,
    required this.artist,
    required this.imageUrl,
    required this.mediaUrl,
    this.playlistUrls,
    this.currentIndex,
  });

  @override
  State<MusicPlayerPage> createState() => _MusicPlayerPageState();
}

class _MusicPlayerPageState extends State<MusicPlayerPage> {
  final GlobalAudioService _audioService = GlobalAudioService();
  AudioPlayer? _player;

  Duration _duration = Duration.zero;
  Duration _position = Duration.zero;
  bool _isPlaying = false;
  bool _isShuffle = false;
  bool _isRepeat = false;

  @override
  void initState() {
    super.initState();
    _initializePlayer();
  }

  Future<void> _initializePlayer() async {
    try {
      final player = await _audioService.player;
      if (!mounted) return;

      _player = player;

      await player.setAudioSource(
        AudioSource.uri(
          Uri.parse(widget.mediaUrl),
          tag: MediaItem(
            id: widget.mediaUrl,
            album: 'Loopin',
            title: widget.title,
            artist: widget.artist,
            artUri: Uri.parse(widget.imageUrl),
          ),
        ),
      );

      if (!mounted) return;
      await player.play();

      player.durationStream.listen((d) {
        if (mounted && d != null) setState(() => _duration = d);
      });

      player.positionStream.listen((p) {
        if (mounted) setState(() => _position = p);
      });

      player.playerStateStream.listen((state) {
        if (mounted) setState(() => _isPlaying = state.playing);
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error loading song: $e')),
      );
    }
  }

  String formatDuration(Duration d) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final minutes = twoDigits(d.inMinutes.remainder(60));
    final seconds = twoDigits(d.inSeconds.remainder(60));
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final player = _player;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Stack(
            fit: StackFit.expand,
            children: [
              Image.network(widget.imageUrl, fit: BoxFit.cover),
              BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 2.0, sigmaY: 2.0),
                child: Container(color: Colors.black.withOpacity(0.1)),
              ),
            ],
          ),
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [Colors.black, Colors.transparent],
              ),
            ),
          ),
          Container(color: Colors.black.withOpacity(0.3)),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: EdgeInsets.only(
                top: MediaQuery.of(context).padding.top + 10,
                left: 10,
                right: 10,
                bottom: 10,
              ),
              decoration: BoxDecoration(
                color: const Color(0x66000000),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.2),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back, color: Colors.pinkAccent),
                    onPressed: () => Navigator.pop(context),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              MediaQuery.of(context).padding.top + 150,
              20,
              20,
            ),
            child: Column(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Image.network(
                    widget.imageUrl,
                    height: 250,
                    width: 250,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(height: 30),
                Text(
                  widget.title,
                  style: const TextStyle(color: Colors.white, fontSize: 24),
                  textAlign: TextAlign.center,
                ),
                Text(
                  widget.artist,
                  style: const TextStyle(
                    color: Colors.pinkAccent,
                    fontSize: 18,
                  ),
                ),
                const SizedBox(height: 20),
                const Spacer(),
                Slider(
                  min: 0,
                  max: _duration.inSeconds > 0
                      ? _duration.inSeconds.toDouble()
                      : 1,
                  value: _position.inSeconds
                      .clamp(0, _duration.inSeconds)
                      .toDouble(),
                  onChanged: player == null
                      ? null
                      : (value) {
                          player.seek(Duration(seconds: value.toInt()));
                        },
                  activeColor: Colors.pinkAccent,
                  inactiveColor: Colors.white24,
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      formatDuration(_position),
                      style: const TextStyle(color: Colors.white70),
                    ),
                    Text(
                      formatDuration(_duration),
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      icon: Icon(
                        Icons.shuffle_rounded,
                        color: _isShuffle ? Colors.pinkAccent : Colors.grey,
                      ),
                      onPressed: player == null
                          ? null
                          : () {
                              setState(() => _isShuffle = !_isShuffle);
                              player.setShuffleModeEnabled(_isShuffle);
                            },
                    ),
                    const SizedBox(width: 5),
                    IconButton(
                      iconSize: 40,
                      icon: const Icon(
                        Icons.skip_previous,
                        color: Colors.pinkAccent,
                      ),
                      onPressed: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Previous not available'),
                          ),
                        );
                      },
                    ),
                    IconButton(
                      iconSize: 60,
                      icon: Icon(
                        _isPlaying
                            ? Icons.pause_circle_filled
                            : Icons.play_circle_fill,
                        color: Colors.pinkAccent,
                      ),
                      onPressed: player == null
                          ? null
                          : () {
                              if (_isPlaying) {
                                player.pause();
                              } else {
                                player.play();
                              }
                            },
                    ),
                    IconButton(
                      iconSize: 40,
                      icon: const Icon(
                        Icons.skip_next,
                        color: Colors.pinkAccent,
                      ),
                      onPressed: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Next not available')),
                        );
                      },
                    ),
                    const SizedBox(width: 5),
                    IconButton(
                      icon: Icon(
                        Icons.repeat,
                        color: _isRepeat ? Colors.pinkAccent : Colors.grey,
                      ),
                      onPressed: player == null
                          ? null
                          : () {
                              setState(() => _isRepeat = !_isRepeat);
                              player.setLoopMode(
                                _isRepeat ? LoopMode.one : LoopMode.off,
                              );
                            },
                    ),
                  ],
                ),
                const Spacer(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
