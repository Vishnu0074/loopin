import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import '../models/song.dart';
import '../bloc/library_bloc.dart';
import '../services/audio_service.dart';
import '../services/lyrics_service.dart';
import '../services/recommendation_service.dart';
import '../services/recommendation_engine_service.dart';
import '../services/playlist_service.dart';
import '../widgets/animated_morphing_eq.dart';
import 'playlists_page.dart';
import '../theme/app_theme.dart';
import 'lyrics_page.dart';
import '../widgets/loopin_snackbar.dart';
import '../widgets/custom_bottom_sheet.dart';
import '../services/app_storage.dart';
import '../services/device_storage_service.dart';
import '../services/local_music_store.dart';

enum PlayerMode { classic, pulse, vinyl, echo, sleeve, cinematic }

class MusicPlayerPage extends StatefulWidget {
  static PlayerMode cachedMode = PlayerMode.cinematic;

  static Future<void> preloadMode() async {
    final savedMode = await AppStorage().read(key: 'music_player_mode');
    final matchingModes = PlayerMode.values
        .where((mode) => mode.name == savedMode)
        .toList();
    cachedMode = matchingModes.isNotEmpty
        ? matchingModes.first
        : PlayerMode.cinematic;
  }

  final Song? initialSong;
  const MusicPlayerPage({super.key, this.initialSong});
  @override
  State<MusicPlayerPage> createState() => _MusicPlayerPageState();
}

class _MusicPlayerPageState extends State<MusicPlayerPage>
    with TickerProviderStateMixin {
  final _audio = GlobalAudioService();
  final _recommendations = RecommendationService();
  final _storage = AppStorage();
  PlayerMode _mode = MusicPlayerPage.cachedMode;
  AudioPlayer? _player;
  StreamSubscription<int?>? _indexSub;
  StreamSubscription<List<Song>>? _queueSub;
  StreamSubscription<LibraryState>? _librarySub;
  Set<String> _likedIds = {};
  final Set<String> _pendingLikeIds = <String>{};
  Set<int> _currentSongPlaylistIds = <int>{};
  bool _v2EngineEnabled = false;
  bool _engineLoading = true;
  bool _engineUpdating = false;
  bool _engineHintVisible = false;
  bool _enginePromptDismissed = false;
  bool _enginePromptShowing = false;
  int _enginePromptCount = 0;
  Timer? _engineHintTimer;
  Timer? _engineHintHideTimer;
  bool _sleeveOptionsOpen = false;
  static const _audioOutputChannel = MethodChannel(
    'com.example.loopin/audio_output',
  );
  LyricsData? _inlineLyrics;
  String? _inlineLyricsSongId;
  double _playerDragDistance = 0;
  double _dragOffset = 0;
  int _swipeDirection = 1;
  late final AnimationController _waveController;
  late final AnimationController _shapeController;
  late final AnimationController _engineGlowController;
  late final Animation<double> _engineGlowPulse;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_librarySub != null) return;
    try {
      _librarySub = context.read<LibraryBloc>().stream.listen((state) {
        if (!mounted) return;
        final likedIds = state.likedSongs.map((song) => song.id).toSet();
        for (final pendingId in _pendingLikeIds) {
          if (_likedIds.contains(pendingId)) {
            likedIds.add(pendingId);
          } else {
            likedIds.remove(pendingId);
          }
        }
        if (_likedIds.length != likedIds.length ||
            !_likedIds.containsAll(likedIds)) {
          setState(() => _likedIds = likedIds);
        }
        unawaited(_refreshCurrentSongPlaylistState(_current));
      });
    } catch (_) {
      // Player can still operate with its local store if no library provider exists.
    }
  }

  @override
  void initState() {
    super.initState();
    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    );
    _shapeController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    );
    _engineGlowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3000),
    );
    _engineGlowPulse = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(
          begin: 0.0,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeOut)),
        weight: 9,
      ),
      TweenSequenceItem(
        tween: Tween(
          begin: 1.0,
          end: 0.0,
        ).chain(CurveTween(curve: Curves.easeIn)),
        weight: 13,
      ),
      TweenSequenceItem(tween: ConstantTween(0.0), weight: 8),
      TweenSequenceItem(
        tween: Tween(
          begin: 0.0,
          end: 0.5,
        ).chain(CurveTween(curve: Curves.easeOut)),
        weight: 8,
      ),
      TweenSequenceItem(
        tween: Tween(
          begin: 0.5,
          end: 0.0,
        ).chain(CurveTween(curve: Curves.easeIn)),
        weight: 14,
      ),
      TweenSequenceItem(tween: ConstantTween(0.0), weight: 48),
    ]).animate(_engineGlowController);
    _syncAnimations();
    _init();
  }

  void _syncAnimations() {
    if (_mode == PlayerMode.echo) {
      if (!_waveController.isAnimating) _waveController.repeat();
    } else {
      _waveController.stop();
    }
    if (_mode == PlayerMode.pulse || _mode == PlayerMode.echo) {
      if (!_shapeController.isAnimating) _shapeController.repeat();
    } else {
      _shapeController.stop();
    }
  }

  Future<void> _init() async {
    _player = _audio.currentPlayer;
    unawaited(_loadEnginePromptState());
    unawaited(_loadSystemVolume());
    _preloadLyrics();
    _indexSub = _audio.currentIndexStream.listen((_) async {
      if (!mounted) return;
      _preloadLyrics();
      if (mounted) setState(() {});
      final song = _current;
      if (song != null) {
        final ids = await _recommendations.loadLikedIds();
        if (mounted) setState(() => _likedIds = ids);
        unawaited(_refreshCurrentSongPlaylistState(song));
      }
    });
    _queueSub = _audio.queueStream.listen((_) {
      _preloadLyrics();
      if (mounted) setState(() {});
    });

    if (_player == null) {
      unawaited(
        _audio.player.then((player) {
          if (!mounted) return;
          setState(() => _player = player);
        }),
      );
    }

    unawaited(
      MusicPlayerPage.preloadMode().then((_) {
        if (!mounted || _mode == MusicPlayerPage.cachedMode) return;
        setState(() {
          _mode = MusicPlayerPage.cachedMode;
          _syncAnimations();
        });
      }),
    );

    unawaited(
      _recommendations.loadLikedIds().then((ids) {
        if (!mounted) return;
        setState(() => _likedIds = ids);
      }),
    );
    unawaited(_refreshCurrentSongPlaylistState(_current));
  }

  Future<void> _loadEnginePromptState() async {
    final engine = RecommendationEngineService();
    await engine.initialize();
    final values = await Future.wait([
      _storage.read(key: 'loopin_v2_prompt_dismissed'),
      _storage.read(key: 'loopin_v2_prompt_count'),
    ]);
    if (!mounted) return;
    final dismissed = values[0] == 'true';
    final count = int.tryParse(values[1] ?? '') ?? 0;
    setState(() {
      _v2EngineEnabled = engine.isV2Enabled;
      _engineLoading = false;
      _enginePromptDismissed = dismissed;
      _enginePromptCount = count.clamp(0, 2);
    });
    if (!dismissed && count < 2) {
      _engineHintTimer = Timer(const Duration(seconds: 2), _showEngineHint);
    }
  }

  Future<void> _setRecommendationEngine(bool useV2) async {
    if (_engineLoading || _engineUpdating || _v2EngineEnabled == useV2) return;
    setState(() => _engineUpdating = true);
    try {
      await RecommendationEngineService().select(
        useV2 ? RecommendationEngine.v2 : RecommendationEngine.loopin,
      );
      if (mounted) setState(() => _v2EngineEnabled = useV2);
      await _audio.clearUpcomingRecommendationQueue();
    } catch (error) {
      if (mounted) {
        LoopinSnackBar.show(
          context,
          'Could not change recommendation engine: $error',
          type: LoopinSnackBarType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _engineUpdating = false);
    }
  }

  void _showEngineHint() {
    if (!mounted || _enginePromptDismissed || _enginePromptCount >= 2) return;
    setState(() => _engineHintVisible = true);
    if (!_engineGlowController.isAnimating) {
      _engineGlowController.repeat(reverse: true);
    }
    _engineHintHideTimer?.cancel();
    _engineHintHideTimer = Timer(const Duration(seconds: 7), _hideEngineHint);
  }

  void _hideEngineHint() {
    _engineHintHideTimer?.cancel();
    _engineHintHideTimer = null;
    _engineGlowController.stop();
    if (mounted && _engineHintVisible) {
      setState(() => _engineHintVisible = false);
    }
  }

  Future<void> _onRecommendationEngineTap() async {
    if (_engineLoading || _engineUpdating || _enginePromptShowing) return;
    if (_enginePromptDismissed || _enginePromptCount >= 2) {
      await _setRecommendationEngine(!_v2EngineEnabled);
      return;
    }
    _engineHintTimer?.cancel();
    _hideEngineHint();
    _enginePromptShowing = true;
    _enginePromptCount++;
    await _storage.write(
      key: 'loopin_v2_prompt_count',
      value: _enginePromptCount.toString(),
    );
    if (!mounted) {
      _enginePromptShowing = false;
      return;
    }
    try {
      await showCustomBottomSheet<void>(
        context: context,
        barrierLabel: 'Dismiss V2 recommendations dialog',
        contentPadding: const EdgeInsets.fromLTRB(24, 30, 24, 22),
        builder: (dialogContext) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.auto_awesome_rounded, size: 52, color: AppColors.accent),
            const SizedBox(height: 16),
            const Text(
              'Try Loopin V2 recommendations',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: 21,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Not feeling the songs in your queue? V2 uses YouTube Music recommendations to find a fresher mix. Enable it to rebuild upcoming songs while keeping your current track playing.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.muted,
                fontSize: 13.5,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 22),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  unawaited(_setRecommendationEngine(true));
                },
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  'Enable',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            TextButton(
              onPressed: () {
                _enginePromptDismissed = true;
                _engineHintTimer?.cancel();
                _hideEngineHint();
                unawaited(
                  _storage.write(
                    key: 'loopin_v2_prompt_dismissed',
                    value: 'true',
                  ),
                );
                Navigator.of(dialogContext).pop();
              },
              style: TextButton.styleFrom(
                foregroundColor: AppColors.muted,
                minimumSize: const Size(0, 40),
              ),
              child: const Text('I understood'),
            ),
          ],
        ),
      );
    } finally {
      _enginePromptShowing = false;
    }
  }

  @override
  void dispose() {
    _engineHintTimer?.cancel();
    _engineHintHideTimer?.cancel();
    _waveController.dispose();
    _shapeController.dispose();
    _engineGlowController.dispose();
    _indexSub?.cancel();
    _queueSub?.cancel();
    _librarySub?.cancel();
    super.dispose();
  }

  Future<void> _loadSystemVolume() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final vol = await _audioOutputChannel.invokeMethod<double>(
        'getSystemVolume',
      );
      if (vol != null && mounted) {
      }
    } catch (_) {}
  }

  void _preloadLyrics() {
    final song = _current;
    if (song != null) {
      LyricsService.preload(song);
      if (_inlineLyricsSongId != song.id) {
        _inlineLyricsSongId = song.id;
        final cached = LyricsService.getCached(song);
        if (cached != null) {
          _inlineLyrics = cached;
        } else {
          _inlineLyrics = null;
          unawaited(
            LyricsService()
                .fetch(song)
                .then((data) {
                  if (mounted && _current?.id == song.id) {
                    setState(() => _inlineLyrics = data);
                  }
                })
                .catchError((_) {}),
          );
        }
      }
    }
    LyricsService.preloadQueue(_audio.queue, _audio.currentIndex ?? 0);
  }

  Song? get _current {
    final index = _audio.currentIndex;
    final queue = _audio.queue;
    if (index == null || index < 0 || index >= queue.length) {
      return widget.initialSong;
    }
    return queue[index];
  }

  String _duration(Duration value) =>
      '${value.inMinutes.toString().padLeft(2, '0')}:${value.inSeconds.remainder(60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final song = _current;
    final player = _player;
    if (song == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: Center(child: Text('Nothing is playing')),
      );
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragUpdate: (details) {
            setState(() {
              _playerDragDistance += details.delta.dx;
              _dragOffset = (_playerDragDistance * 0.38).clamp(-84.0, 84.0);
            });
          },
          onHorizontalDragCancel: () {
            if (_dragOffset != 0 || _playerDragDistance != 0) {
              setState(() {
                _playerDragDistance = 0;
                _dragOffset = 0;
              });
            }
          },
          onHorizontalDragEnd: _handlePlayerSwipe,
          child: StreamBuilder<SequenceState?>(
            stream: player?.sequenceStateStream,
            builder: (context, _) {
              final activeSong = _current ?? song;
              return Stack(
                fit: StackFit.expand,
                children: [
                  if (_mode == PlayerMode.cinematic)
                    _cinematicBackground(activeSong)
                  else
                    _background(activeSong),
                  SafeArea(
                    top:
                        _mode != PlayerMode.vinyl &&
                        _mode != PlayerMode.cinematic,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        if (_mode != PlayerMode.classic) {
                          return _alternateLayout(
                            activeSong,
                            player,
                            constraints,
                          );
                        }
                        final isDesktop = constraints.maxWidth >= 900;
                        if (isDesktop) {
                          return Column(
                            children: [
                              _header(),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    40,
                                    10,
                                    40,
                                    30,
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.center,
                                    children: [
                                      // Left: Player controls and Artwork
                                      Expanded(
                                        flex: 5,
                                        child: Center(
                                          child: ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              maxWidth: 440,
                                            ),
                                            child: SingleChildScrollView(
                                              physics:
                                                  const AlwaysScrollableScrollPhysics(
                                                    parent:
                                                        BouncingScrollPhysics(),
                                                  ),
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  _artwork(_current ?? song),
                                                  const SizedBox(height: 20),
                                                  _metadata(_current ?? song),
                                                  const SizedBox(height: 16),
                                                  _progress(player),
                                                  const SizedBox(height: 8),
                                                  _mainControls(player),
                                                  const SizedBox(height: 14),
                                                  _secondaryActions(),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 40),
                                      // Right: Queue & Lyrics side panel
                                      Expanded(
                                        flex: 5,
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: Colors.black.withValues(
                                              alpha: 0.35,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              24,
                                            ),
                                            border: Border.all(
                                              color: Colors.white10,
                                            ),
                                          ),
                                          padding: const EdgeInsets.all(20),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Icon(
                                                    Icons.queue_music_rounded,
                                                    color: AppColors.accent,
                                                    size: 20,
                                                  ),
                                                  const SizedBox(width: 8),
                                                  const Text(
                                                    'UPCOMING QUEUE',
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      letterSpacing: 1.5,
                                                    ),
                                                  ),
                                                  const Spacer(),
                                                  Text(
                                                    '${_audio.queue.length} songs',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      color: AppColors.muted,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 12),
                                              const Divider(
                                                height: 1,
                                                color: Colors.white10,
                                              ),
                                              const SizedBox(height: 12),
                                              Expanded(
                                                child: _desktopQueueList(),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          );
                        }

                        return Column(
                          children: [
                            _header(),
                            Expanded(
                              child: SingleChildScrollView(
                                physics: const AlwaysScrollableScrollPhysics(
                                  parent: BouncingScrollPhysics(),
                                ),
                                padding: const EdgeInsets.fromLTRB(
                                  22,
                                  12,
                                  22,
                                  30,
                                ),
                                child: Column(
                                  children: [
                                    _artwork(_current ?? song),
                                    const SizedBox(height: 24),
                                    _metadata(_current ?? song),
                                    const SizedBox(height: 20),
                                    _progress(player),
                                    const SizedBox(height: 8),
                                    _mainControls(player),
                                    const SizedBox(height: 18),
                                    _secondaryActions(),
                                    const SizedBox(height: 22),
                                    _upNext(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  void _handlePlayerSwipe(DragEndDetails details) {
    final distance = _playerDragDistance;
    _playerDragDistance = 0;
    final velocity = details.primaryVelocity ?? 0;
    final movedEnough = distance.abs() >= 64;
    final flickedEnough = velocity.abs() >= 350;
    if (!movedEnough && !flickedEnough) {
      if (_dragOffset != 0) setState(() => _dragOffset = 0);
      return;
    }
    final direction = movedEnough ? distance : velocity;
    setState(() {
      _dragOffset = 0;
      _swipeDirection = direction < 0 ? 1 : -1;
    });
    if (direction < 0) {
      unawaited(_skipNext());
    } else {
      _audio.previous();
      _preloadLyrics();
    }
  }

  Future<void> _selectMode(PlayerMode mode) async {
    MusicPlayerPage.cachedMode = mode;
    setState(() {
      _mode = mode;
      _syncAnimations();
    });
    await _storage.write(key: 'music_player_mode', value: mode.name);
    if (mounted) Navigator.pop(context);
  }

  void _showModePicker() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Player appearance',
                style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 5),
              Text(
                'Choose how your music player looks.',
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
              const SizedBox(height: 16),
              ...PlayerMode.values.map((mode) {
                final selected = _mode == mode;
                final details = switch (mode) {
                  PlayerMode.classic => (
                    'Classic',
                    'The original Loopin player',
                    Icons.album_rounded,
                  ),
                  PlayerMode.pulse => (
                    'Pulse',
                    'Immersive artwork and queue',
                    Icons.circle_outlined,
                  ),
                  PlayerMode.vinyl => (
                    'Vinyl',
                    'Album-led listening and track list',
                    Icons.album_outlined,
                  ),
                  PlayerMode.echo => (
                    'Echo',
                    'Artist-focused listening view',
                    Icons.graphic_eq_rounded,
                  ),
                  PlayerMode.sleeve => (
                    'Sleeve',
                    'Album sleeve with peeking disc and tracklist',
                    Icons.library_music_rounded,
                  ),
                  PlayerMode.cinematic => (
                    'Cinematic',
                    'Full-screen artwork, ambient backdrop and immersive controls',
                    Icons.fullscreen_rounded,
                  ),
                };
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: selected
                        ? AppColors.accent.withValues(alpha: .13)
                        : AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(16),
                    child: ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: selected ? AppColors.accent : Colors.white10,
                        ),
                      ),
                      leading: Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: Colors.black26,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: mode == PlayerMode.echo
                            ? AnimatedMorphingEq(
                                color: selected
                                    ? AppColors.accent
                                    : Colors.white70,
                              )
                            : Icon(
                                details.$3,
                                color: selected
                                    ? AppColors.accent
                                    : Colors.white70,
                              ),
                      ),
                      title: Text(
                        details.$1,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: selected ? AppColors.accent : Colors.white,
                        ),
                      ),
                      subtitle: Text(
                        details.$2,
                        style: TextStyle(fontSize: 11, color: AppColors.muted),
                      ),
                      trailing: selected
                          ? Icon(
                              Icons.check_circle_rounded,
                              color: AppColors.accent,
                            )
                          : const Icon(
                              Icons.chevron_right_rounded,
                              color: Colors.white38,
                            ),
                      onTap: () => _selectMode(mode),
                    ),
                  ),
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  Widget _alternateLayout(
    Song song,
    AudioPlayer? player,
    BoxConstraints constraints,
  ) {
    final wide = constraints.maxWidth >= 700;
    if (_mode == PlayerMode.vinyl) {
      return Stack(
        children: [
          SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            padding: EdgeInsets.fromLTRB(wide ? 36 : 22, 0, wide ? 36 : 22, 32),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: _vinylLayout(song, player, wide),
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(bottom: false, child: _header()),
          ),
        ],
      );
    }
    if (_mode == PlayerMode.cinematic) {
      return _cinematicLayout(song, player, constraints);
    }
    final content = switch (_mode) {
      PlayerMode.pulse => _pulseLayout(song, player, wide),
      PlayerMode.echo => _echoLayout(song, player, wide),
      PlayerMode.sleeve => _sleeveLayout(song, player, wide),
      PlayerMode.vinyl ||
      PlayerMode.classic ||
      PlayerMode.cinematic => const SizedBox.shrink(),
    };
    return Column(
      children: [
        _header(),
        Expanded(
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            padding: EdgeInsets.fromLTRB(
              wide ? 36 : 22,
              14,
              wide ? 36 : 22,
              32,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: content,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _cinematicBackground(Song song) => Stack(
    fit: StackFit.expand,
    children: [
      ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Image.network(
          song.imageUrl,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => const ColoredBox(color: Colors.black),
        ),
      ),
      ColoredBox(color: Colors.black.withValues(alpha: .48)),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x22000000), Color(0x44000000), Color(0xD9000000)],
            stops: [0, .48, 1],
          ),
        ),
      ),
    ],
  );

  Widget _cinematicLayout(
    Song song,
    AudioPlayer? player,
    BoxConstraints constraints,
  ) {
    final topInset = MediaQuery.paddingOf(context).top;
    final artHeight = (constraints.maxHeight * 0.46 + topInset).clamp(
      260.0,
      480.0,
    );
    final isLiked = _likedIds.contains(song.id);

    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              // Full-bleed top artwork dissolving into the blurred backdrop.
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: artHeight,
                child: ShaderMask(
                    shaderCallback: (bounds) => const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.black, Colors.black, Colors.transparent],
                      stops: [0.0, 0.65, 1.0],
                    ).createShader(bounds),
                    blendMode: BlendMode.dstIn,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 360),
                      switchInCurve: Curves.easeInOutCubic,
                      switchOutCurve: Curves.easeInOutCubic,
                      child: Image.network(
                        song.imageUrl,
                        key: ValueKey('cine-${song.id}'),
                        width: double.infinity,
                        height: artHeight,
                        fit: BoxFit.cover,
                        filterQuality: FilterQuality.high,
                        errorBuilder: (_, __, ___) => const ColoredBox(
                          color: Colors.black26,
                          child: Center(
                            child: Icon(Icons.music_note_rounded, size: 84),
                          ),
                        ),
                      ),
                    ),
                  ),
              ),
              // Word-by-word / two-word typographic lyrics on bottom-right of cover.
              Positioned(
                right: 18,
                left: 60,
                top: artHeight,
                height: 82,
                child: IgnorePointer(child: _cinematicCoverLyrics(song)),
              ),
              // Subtle top drag handle + back/mode controls.
              Positioned(
                top: topInset + 6,
                left: 12,
                right: 12,
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: Colors.white70,
                        size: 28,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Change player design',
                      onPressed: _showModePicker,
                      icon: const Icon(
                        Icons.dashboard_customize_rounded,
                        color: Colors.white70,
                        size: 21,
                      ),
                    ),
                  ],
                ),
              ),
              // Foreground controls anchored cleanly over the lower half.
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 0, 22, 16),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  song.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  song.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.72),
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: _toggleCurrentSongLike,
                            icon: Icon(
                              isLiked
                                  ? Icons.star_rounded
                                  : Icons.star_border_rounded,
                              color: isLiked ? Colors.white : Colors.white70,
                              size: 24,
                            ),
                          ),
                          IconButton(
                            tooltip: 'More song actions',
                            onPressed: _showSongActions,
                            icon: const Icon(
                              Icons.more_vert_rounded,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _cinematicProgress(player),
                      const SizedBox(height: 14),
                      StreamBuilder<PlayerState>(
                        stream: _audio.playerStateStream,
                        initialData: player?.playerState,
                        builder: (context, snapshot) {
                          final state = snapshot.data;
                          final playing = state?.playing == true;
                          return Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              IconButton(
                                iconSize: 40,
                                onPressed: player == null
                                    ? null
                                    : () {
                                        setState(() => _swipeDirection = -1);
                                        _audio.previous();
                                        _preloadLyrics();
                                      },
                                icon: const Icon(
                                  Icons.fast_rewind_rounded,
                                  color: Colors.white,
                                ),
                              ),
                              IconButton(
                                iconSize: 48,
                                onPressed: player == null
                                    ? null
                                    : _audio.togglePlayback,
                                icon: Icon(
                                  playing
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  color: Colors.white,
                                ),
                              ),
                              IconButton(
                                iconSize: 40,
                                onPressed: player == null ? null : _skipNext,
                                icon: const Icon(
                                  Icons.fast_forward_rounded,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          IconButton(
                            tooltip: 'Lyrics',
                            onPressed: _openCurrentLyrics,
                            icon: const Icon(
                              Icons.lyrics_outlined,
                              color: Colors.white70,
                              size: 21,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: '3D Spatial Audio & Reverb',
                                  onPressed: _show3dAudioSheet,
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(
                                    Icons.headphones_rounded,
                                    color: _audio.is3dAudioEnabled
                                        ? AppColors.accent
                                        : Colors.white,
                                    size: 20,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Recommendation Engine',
                                  onPressed: _onRecommendationEngineTap,
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(
                                    Icons.auto_awesome_rounded,
                                    color: _v2EngineEnabled
                                        ? AppColors.accent
                                        : Colors.white70,
                                    size: 20,
                                  ),
                                ),
                                IconButton(
                                  tooltip: _currentSongPlaylistIds.isEmpty
                                      ? 'Add to playlist'
                                      : 'Already in ${_currentSongPlaylistIds.length} playlist(s)',
                                  onPressed: _showPlaylistPicker,
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(
                                    _currentSongPlaylistIds.isEmpty
                                        ? Icons.playlist_add_rounded
                                        : Icons.playlist_add_check_rounded,
                                    color: _currentSongPlaylistIds.isEmpty
                                        ? Colors.white70
                                        : AppColors.accent,
                                    size: 21,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Queue',
                            onPressed: _showQueue,
                            icon: const Icon(
                              Icons.queue_music_rounded,
                              color: Colors.white70,
                              size: 22,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Loopin Audio',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.45),
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _cinematicProgress(AudioPlayer? player) => StreamBuilder<Duration>(
    stream: _audio.positionStream,
    initialData: player?.position ?? Duration.zero,
    builder: (context, snapshot) {
      final total =
          _audio.currentDuration ??
          Duration(seconds: _current?.durationSeconds ?? 0);
      final position = snapshot.data ?? Duration.zero;
      final maxMs = math.max(total.inMilliseconds, 1);
      final value = position.inMilliseconds.clamp(0, maxMs).toDouble();
      final remaining = total - position;
      return Column(
        children: [
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 4,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 4),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
            ),
            child: Slider(
              value: value,
              min: 0,
              max: maxMs.toDouble(),
              activeColor: Colors.white,
              inactiveColor: Colors.white24,
              onChanged: player == null
                  ? null
                  : (v) => _audio.seek(Duration(milliseconds: v.round())),
            ),
          ),
          Row(
            children: [
              Text(
                _duration(position),
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.65),
                  fontSize: 11,
                ),
              ),
              const Spacer(),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.headphones_rounded,
                    size: 12,
                    color: Colors.white.withValues(alpha: 0.55),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Hi-Fi • 48 kHz',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.55),
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Text(
                '-${_duration(remaining.isNegative ? Duration.zero : remaining)}',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.65),
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ],
      );
    },
  );

  Widget _cinematicCoverLyrics(Song song) {
    final lyrics = _inlineLyricsSongId == song.id ? _inlineLyrics : null;
    if (lyrics == null || lyrics.lines.isEmpty) {
      return const SizedBox.shrink();
    }

    return StreamBuilder<Duration>(
      stream: _audio.positionStream,
      initialData: _audio.currentPosition,
      builder: (context, snapshot) {
        final pos = snapshot.data ?? Duration.zero;
        final lines = lyrics.lines;
        var activeIdx = 0;
        if (lyrics.isSynced) {
          for (var i = lines.length - 1; i >= 0; i--) {
            final t = lines[i].time;
            if (t != null && pos >= t) {
              activeIdx = i;
              break;
            }
          }
        } else {
          activeIdx = (pos.inMilliseconds ~/ 3200) % lines.length;
        }

        return ShaderMask(
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.transparent,
              Colors.black,
              Colors.black,
              Colors.transparent,
            ],
            stops: [0.0, 0.2, 0.8, 1.0],
          ).createShader(bounds),
          blendMode: BlendMode.dstIn,
          child: TweenAnimationBuilder<double>(
            key: ValueKey('cine-lyrics-${song.id}'),
            tween: Tween<double>(end: activeIdx.toDouble()),
            duration: const Duration(milliseconds: 340),
            curve: Curves.easeOutCubic,
            builder: (context, animatedIndex, _) {
              const containerHeight = 82.0;
              const lineHeight = 26.0;
              const centerY = containerHeight / 2;
              final minIdx = (animatedIndex.floor() - 2).clamp(
                0,
                lines.length - 1,
              );
              final maxIdx = (animatedIndex.ceil() + 2).clamp(
                0,
                lines.length - 1,
              );

              return ClipRect(
                child: Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    for (var i = minIdx; i <= maxIdx; i++)
                      _buildCoverLyricLine(
                        text: lines[i].text.trim(),
                        delta: i - animatedIndex,
                        centerY: centerY,
                        lineHeight: lineHeight,
                      ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildCoverLyricLine({
    required String text,
    required double delta,
    required double centerY,
    required double lineHeight,
  }) {
    final distance = delta.abs();
    final opacity = (1.0 - (distance / 1.45)).clamp(0.0, 1.0);
    if (opacity <= 0.01 || text.isEmpty) {
      return const SizedBox.shrink();
    }
    final focus = (1.0 - distance).clamp(0.0, 1.0);
    final scale = 0.88 + (0.12 * focus);
    final top = centerY + (delta * lineHeight) - (lineHeight / 2);

    return Positioned(
      left: 0,
      right: 0,
      top: top,
      height: lineHeight,
      child: Align(
        alignment: Alignment.centerRight,
        child: Transform.scale(
          scale: scale,
          alignment: Alignment.centerRight,
          child: Opacity(
            opacity: 0.32 + (0.68 * focus),
            child: Text(
              text,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: focus > 0.5 ? FontWeight.w700 : FontWeight.w500,
                height: 1.2,
                letterSpacing: -0.2,
                shadows: [
                  Shadow(
                    color: Colors.black.withValues(alpha: 0.55),
                    blurRadius: 10,
                    offset: const Offset(0, 1.5),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }


  Widget _pulseLayout(Song song, AudioPlayer? player, bool wide) {
    final accent = Theme.of(context).colorScheme.primary;
    final artSize = wide ? 260.0 : 226.0;
    final discSize = artSize * 0.86;
    final subtitle = (song.album ?? '').isNotEmpty
        ? '${song.artist} - ${song.album}'
        : song.artist;

    return Column(
      children: [
        const SizedBox(height: 10),
        Center(
          child: SizedBox(
            width: artSize + discSize * 0.36,
            height: artSize,
            child: Stack(
              alignment: Alignment.centerLeft,
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: artSize * 0.44,
                  child: Container(
                    width: discSize,
                    height: discSize,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const RadialGradient(
                        colors: [
                          Color(0xFF282830),
                          Color(0xFF0A0A0E),
                          Color(0xFF1F1F26),
                          Color(0xFF09090C),
                        ],
                        stops: [0.35, 0.62, 0.82, 1.0],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.55),
                          blurRadius: 24,
                          offset: const Offset(4, 10),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Container(
                        width: discSize * 0.34,
                        height: discSize * 0.34,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: accent.withValues(alpha: 0.82),
                        ),
                      ),
                    ),
                  ),
                ),
                Container(
                  width: artSize,
                  height: artSize,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.55),
                        blurRadius: 30,
                        offset: const Offset(0, 14),
                      ),
                      BoxShadow(
                        color: accent.withValues(alpha: 0.12),
                        blurRadius: 34,
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: Image.network(
                      song.imageUrl,
                      fit: BoxFit.cover,
                      filterQuality: FilterQuality.high,
                      errorBuilder: (_, __, ___) => ColoredBox(
                        color: AppColors.surfaceElevated,
                        child: Icon(Icons.music_note_rounded, size: 80),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 30),
        Text(
          song.title.toUpperCase(),
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w600,
            letterSpacing: 2.8,
            height: 1.25,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: AppColors.muted, fontSize: 13),
        ),
        const SizedBox(height: 22),
        _pulseWaveSeeker(player, accent),
        const SizedBox(height: 16),
        _pulseControls(player, accent),
        const SizedBox(height: 22),
        _secondaryActions(),
        const SizedBox(height: 24),
        _upNext(),
      ],
    );
  }

  Widget _pulseWaveSeeker(
    AudioPlayer? player,
    Color accent,
  ) => StreamBuilder<Duration>(
    stream: _audio.positionStream,
    initialData: player?.position ?? Duration.zero,
    builder: (context, positionSnapshot) => StreamBuilder<Duration?>(
      stream: player?.durationStream,
      initialData: player?.duration,
      builder: (context, durationSnapshot) {
        final position = positionSnapshot.data ?? Duration.zero;
        final duration = durationSnapshot.data ?? Duration.zero;
        final maxMs = duration.inMilliseconds > 0 ? duration.inMilliseconds : 1;
        final progress = (position.inMilliseconds / maxMs).clamp(0.0, 1.0);

        void seekTo(double dx, double width) {
          if (player == null || width <= 0 || duration.inMilliseconds <= 0) {
            return;
          }
          final fraction = (dx / width).clamp(0.0, 1.0);
          _audio.seek(
            Duration(
              milliseconds: (fraction * duration.inMilliseconds).round(),
            ),
          );
        }

        return Column(
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => seekTo(d.localPosition.dx, width),
                  onHorizontalDragUpdate: (d) =>
                      seekTo(d.localPosition.dx, width),
                  child: SizedBox(
                    height: 44,
                    width: width,
                    child: CustomPaint(
                      painter: _PulseCurveSeekerPainter(
                        progress: progress,
                        activeColor: accent,
                        inactiveColor: Colors.white.withValues(alpha: 0.22),
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _duration(position),
                  style: TextStyle(color: AppColors.muted, fontSize: 12),
                ),
                Text(
                  _duration(duration),
                  style: TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );

  Widget _pulseControls(AudioPlayer? player, Color accent) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      _modeButton(
        Icons.repeat_rounded,
        player?.loopMode == LoopMode.one,
        player == null ? null : _audio.toggleRepeat,
      ),
      IconButton(
        iconSize: 32,
        onPressed: player == null
            ? null
            : () {
                _audio.previous();
                _preloadLyrics();
              },
        icon: const Icon(Icons.skip_previous_rounded),
      ),
      GestureDetector(
        onTap: player == null ? null : () async => _audio.togglePlayback(),
        child: Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            color: accent,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: 0.36),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: StreamBuilder<PlayerState>(
            stream: _audio.playerStateStream,
            initialData: player?.playerState,
            builder: (context, snapshot) {
              final state = snapshot.data;
              final loading =
                  state?.processingState == ProcessingState.loading ||
                  state?.processingState == ProcessingState.buffering;
              return Center(
                child: loading
                    ? const SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        state?.playing == true
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 38,
                      ),
              );
            },
          ),
        ),
      ),
      IconButton(
        iconSize: 32,
        onPressed: player == null ? null : _skipNext,
        icon: const Icon(Icons.skip_next_rounded),
      ),
      _modeButton(
        Icons.shuffle_rounded,
        player?.shuffleModeEnabled == true,
        player == null ? null : _audio.toggleShuffle,
      ),
    ],
  );

  Widget _vinylLayout(Song song, AudioPlayer? player, bool wide) {
    final queue = _audio.queue;
    final accent = Theme.of(context).colorScheme.primary;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final discSize = wide ? 460.0 : (screenWidth * 1.12).clamp(380.0, 460.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Center(child: _vinylDisc(song, discSize, accent)),
        const SizedBox(height: 24),
        Center(
          child: Text(
            song.title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              height: 1.15,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Center(
          child: RichText(
            textAlign: TextAlign.center,
            text: TextSpan(
              style: const TextStyle(fontSize: 13),
              children: [
                TextSpan(
                  text: song.artist,
                  style: TextStyle(color: accent, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),

        const SizedBox(height: 24),
        _vinylWaveformScrubber(song, player, accent),
        const SizedBox(height: 22),
        _vinylControls(player, accent),
        const SizedBox(height: 20),
        _secondaryActions(),
        const SizedBox(height: 26),
        Row(
          children: [
            const Expanded(
              child: Text(
                'TRACKLIST',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.8,
                ),
              ),
            ),
            Text(
              '${queue.length} tracks',
              style: TextStyle(color: AppColors.muted, fontSize: 11),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _reorderableTracklist(accent: accent),
      ],
    );
  }

  Widget _vinylDisc(Song song, double discSize, Color accent) {
    final ringSize = discSize * 0.42;
    final holeSize = discSize * 0.20;
    return SizedBox(
      width: double.infinity,
      height: discSize * 0.78,
      child: OverflowBox(
        maxWidth: discSize,
        minWidth: discSize,
        maxHeight: discSize,
        minHeight: discSize,
        alignment: Alignment.bottomCenter,
        child: Container(
          width: discSize,
          height: discSize,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.55),
                blurRadius: 30,
                offset: const Offset(0, 12),
              ),
              BoxShadow(color: accent.withValues(alpha: 0.14), blurRadius: 36),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              ClipOval(
                child: Image.network(
                  song.imageUrl,
                  width: discSize,
                  height: discSize,
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.high,
                  errorBuilder: (_, __, ___) => Container(
                    width: discSize,
                    height: discSize,
                    color: AppColors.surfaceElevated,
                    child: const Icon(
                      Icons.album_rounded,
                      size: 96,
                      color: Colors.white38,
                    ),
                  ),
                ),
              ),
              // Subtle vinyl translucent inner ring
              Container(
                width: ringSize,
                height: ringSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.black.withValues(alpha: 0.28),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.16),
                    width: 1.2,
                  ),
                ),
              ),
              // Center spindle hole matching Loopin dark background
              Container(
                width: holeSize,
                height: holeSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.background,
                  border: Border.all(
                    color: accent.withValues(alpha: 0.35),
                    width: 1.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _vinylWaveformScrubber(Song song, AudioPlayer? player, Color accent) {
    return StreamBuilder<Duration>(
      stream: _audio.positionStream,
      initialData: Duration.zero,
      builder: (context, positionSnapshot) => StreamBuilder<Duration?>(
        stream: player?.durationStream,
        builder: (context, durationSnapshot) {
          final position = positionSnapshot.data ?? Duration.zero;
          final duration = durationSnapshot.data ?? Duration.zero;
          final maxMs = duration.inMilliseconds > 0
              ? duration.inMilliseconds
              : 1;
          final progress = (position.inMilliseconds / maxMs).clamp(0.0, 1.0);

          void seekToLocalX(double dx, double width) {
            if (player == null || width <= 0 || duration.inMilliseconds <= 0) {
              return;
            }
            final fraction = (dx / width).clamp(0.0, 1.0);
            _audio.seek(
              Duration(
                milliseconds: (fraction * duration.inMilliseconds).round(),
              ),
            );
          }

          return Column(
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (details) =>
                        seekToLocalX(details.localPosition.dx, width),
                    onHorizontalDragUpdate: (details) =>
                        seekToLocalX(details.localPosition.dx, width),
                    child: SizedBox(
                      height: 68,
                      width: width,
                      child: CustomPaint(
                        painter: _VinylWaveformPainter(
                          progress: progress,
                          seed: song.id.hashCode,
                          activeColor: accent,
                          inactiveColor: Colors.white.withValues(alpha: 0.22),
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _duration(position),
                    style: TextStyle(color: AppColors.muted, fontSize: 11),
                  ),
                  Text(
                    _duration(duration),
                    style: TextStyle(color: AppColors.muted, fontSize: 11),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _vinylControls(AudioPlayer? player, Color accent) {
    Widget navButton(IconData icon, VoidCallback? onTap) => Material(
      color: AppColors.surfaceElevated,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white10),
          ),
          child: Icon(icon, color: Colors.white, size: 24),
        ),
      ),
    );

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        _modeButton(
          Icons.shuffle_rounded,
          player?.shuffleModeEnabled == true,
          player == null ? null : _audio.toggleShuffle,
        ),
        navButton(
          Icons.skip_previous_rounded,
          player == null
              ? null
              : () {
                  _audio.previous();
                  _preloadLyrics();
                },
        ),
        GestureDetector(
          onTap: player == null ? null : () async => _audio.togglePlayback(),
          child: Container(
            width: 74,
            height: 74,
            decoration: BoxDecoration(
              color: accent,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.32),
                  blurRadius: 24,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: StreamBuilder<PlayerState>(
              stream: _audio.playerStateStream,
              initialData: player?.playerState,
              builder: (context, snapshot) {
                final state = snapshot.data;
                final loading =
                    state?.processingState == ProcessingState.loading ||
                    state?.processingState == ProcessingState.buffering;
                return Center(
                  child: loading
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Colors.white,
                          ),
                        )
                      : Icon(
                          state?.playing == true
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 38,
                        ),
                );
              },
            ),
          ),
        ),
        navButton(Icons.skip_next_rounded, player == null ? null : _skipNext),
        _modeButton(
          Icons.repeat_rounded,
          player?.loopMode == LoopMode.one,
          player == null ? null : _audio.toggleRepeat,
        ),
      ],
    );
  }

  Widget _echoLayout(Song song, AudioPlayer? player, bool wide) {
    final accent = Theme.of(context).colorScheme.primary;
    final discSize = wide ? 320.0 : 276.0;
    final artistTracks = _audio.queue
        .where(
          (track) =>
              track.artist.trim().toLowerCase() ==
              song.artist.trim().toLowerCase(),
        )
        .take(8)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 18),
        _echoDiscWithWave(song, discSize, accent),
        const SizedBox(height: 28),
        Center(
          child: Text(
            song.title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 25,
              fontWeight: FontWeight.w800,
              height: 1.15,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Center(
          child: Text(
            song.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: accent,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: 26),
        _echoTimelineSeeker(player, accent),
        const SizedBox(height: 14),
        _echoControls(player, accent),
        const SizedBox(height: 20),
        _secondaryActions(),
        const SizedBox(height: 22),
        _upNext(),
        const SizedBox(height: 24),
        const Text(
          'MORE FROM THIS ARTIST',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.5,
          ),
        ),
        const SizedBox(height: 8),
        if (artistTracks.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 18),
            child: Text(
              'More tracks from this artist will appear here when available in your queue.',
              style: TextStyle(color: AppColors.muted, fontSize: 12),
            ),
          )
        else
          ...artistTracks.map((track) {
            final index = _audio.queue.indexOf(track);
            return _nextTile(index + 1, track);
          }),
      ],
    );
  }

  Widget _sleeveLayout(Song song, AudioPlayer? player, bool wide) {
    final accent = Theme.of(context).colorScheme.primary;
    final sleeveSize = wide ? 196.0 : 168.0;
    final discSize = sleeveSize * 0.86;
    final subtitleLabel = song.album?.isNotEmpty == true
        ? song.album!
        : song.artist;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            Container(
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(20, 14, 20, sleeveSize * 0.56),
              margin: EdgeInsets.only(bottom: sleeveSize * 0.48),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    accent.withValues(alpha: 0.16),
                    AppColors.surfaceElevated,
                    AppColors.surface,
                  ],
                ),
                border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
              ),
              child: Text(
                song.artist,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppFonts.display(
                  fontSize: 38,
                  fontWeight: FontWeight.w700,
                  color: Colors.white.withValues(alpha: 0.9),
                ),
              ),
            ),
            Positioned(
              bottom: 0,
              child: SizedBox(
                width: sleeveSize + discSize * 0.52,
                height: sleeveSize,
                child: Stack(
                  alignment: Alignment.centerLeft,
                  clipBehavior: Clip.none,
                  children: [
                    // Peeking vinyl disc on the right
                    Positioned(
                      left: sleeveSize * 0.50,
                      child: Container(
                        width: discSize,
                        height: discSize,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const RadialGradient(
                            colors: [
                              Color(0xFF282830),
                              Color(0xFF0A0A0E),
                              Color(0xFF1F1F26),
                              Color(0xFF09090C),
                            ],
                            stops: [0.35, 0.62, 0.82, 1.0],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.55),
                              blurRadius: 20,
                              offset: const Offset(4, 8),
                            ),
                          ],
                        ),
                        child: Center(
                          child: ClipOval(
                            child: Image.network(
                              song.imageUrl,
                              width: discSize * 0.42,
                              height: discSize * 0.42,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) =>
                                  const SizedBox.shrink(),
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Vertical tag on the left edge of the sleeve
                    Positioned(
                      left: -20,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.white10),
                        ),
                        child: RotatedBox(
                          quarterTurns: 3,
                          child: Text(
                            'LOOPIN',
                            style: TextStyle(
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.4,
                              color: accent,
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Main rounded square album sleeve
                    Container(
                      width: sleeveSize,
                      height: sleeveSize,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.55),
                            blurRadius: 24,
                            offset: const Offset(0, 12),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Image.network(
                          song.imageUrl,
                          fit: BoxFit.cover,
                          filterQuality: FilterQuality.high,
                          errorBuilder: (_, __, ___) => ColoredBox(
                            color: AppColors.surfaceElevated,
                            child: Icon(Icons.music_note_rounded, size: 56),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Center(
          child: Text(
            song.title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              height: 1.15,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Center(
          child: RichText(
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            text: TextSpan(
              style: const TextStyle(fontSize: 13),
              children: [
                TextSpan(
                  text: 'Album, ',
                  style: TextStyle(color: AppColors.muted),
                ),
                TextSpan(
                  text: subtitleLabel,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        _sleeveTimelineSeeker(player, accent),
        const SizedBox(height: 10),
        _sleeveControls(player, accent),
        _sleeveGlassOptions(accent),
        const SizedBox(height: 16),
        _reorderableTracklist(accent: accent, sleeve: true),
      ],
    );
  }

  Widget _sleeveTimelineSeeker(
    AudioPlayer? player,
    Color accent,
  ) => StreamBuilder<Duration>(
    stream: _audio.positionStream,
    initialData: player?.position ?? Duration.zero,
    builder: (context, positionSnapshot) => StreamBuilder<Duration?>(
      stream: player?.durationStream,
      initialData: player?.duration,
      builder: (context, durationSnapshot) {
        final position = positionSnapshot.data ?? Duration.zero;
        final duration = durationSnapshot.data ?? Duration.zero;
        final maxMs = duration.inMilliseconds > 0 ? duration.inMilliseconds : 1;
        final progress = (position.inMilliseconds / maxMs).clamp(0.0, 1.0);

        void seekTo(double dx, double width) {
          if (player == null || width <= 0 || duration.inMilliseconds <= 0) {
            return;
          }
          final fraction = (dx / width).clamp(0.0, 1.0);
          _audio.seek(
            Duration(
              milliseconds: (fraction * duration.inMilliseconds).round(),
            ),
          );
        }

        return Column(
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => seekTo(d.localPosition.dx, width),
                  onHorizontalDragUpdate: (d) =>
                      seekTo(d.localPosition.dx, width),
                  child: SizedBox(
                    height: 30,
                    width: width,
                    child: CustomPaint(
                      painter: _SleeveSeekerPainter(
                        progress: progress,
                        activeColor: accent,
                        trackColor: AppColors.surfaceElevated,
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _duration(position),
                  style: TextStyle(
                    color: accent,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  _duration(duration),
                  style: TextStyle(
                    color: AppColors.muted,
                    fontSize: 11,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );

  Widget _sleeveControls(AudioPlayer? player, Color accent) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      _modeButton(
        Icons.repeat_rounded,
        player?.loopMode == LoopMode.one,
        player == null ? null : _audio.toggleRepeat,
      ),
      IconButton(
        iconSize: 30,
        onPressed: player == null
            ? null
            : () {
                _audio.previous();
                _preloadLyrics();
              },
        icon: const Icon(Icons.skip_previous_rounded),
      ),
      GestureDetector(
        onTap: player == null ? null : () async => _audio.togglePlayback(),
        child: Container(
          width: 58,
          height: 58,
          decoration: BoxDecoration(
            color: accent,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: accent.withValues(alpha: 0.35),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: StreamBuilder<PlayerState>(
            stream: _audio.playerStateStream,
            initialData: player?.playerState,
            builder: (context, snapshot) {
              final state = snapshot.data;
              final loading =
                  state?.processingState == ProcessingState.loading ||
                  state?.processingState == ProcessingState.buffering;
              return Center(
                child: loading
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.3,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        state?.playing == true
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 32,
                      ),
              );
            },
          ),
        ),
      ),
      IconButton(
        iconSize: 30,
        onPressed: player == null ? null : _skipNext,
        icon: const Icon(Icons.skip_next_rounded),
      ),
      AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: _sleeveOptionsOpen
              ? accent.withValues(alpha: 0.22)
              : AppColors.surfaceElevated,
          border: Border.all(
            color: _sleeveOptionsOpen
                ? accent.withValues(alpha: 0.55)
                : Colors.white12,
          ),
        ),
        child: IconButton(
          tooltip: 'More options',
          icon: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            transitionBuilder: (child, anim) => RotationTransition(
              turns: anim,
              child: FadeTransition(opacity: anim, child: child),
            ),
            child: Icon(
              _sleeveOptionsOpen ? Icons.close_rounded : Icons.tune_rounded,
              key: ValueKey(_sleeveOptionsOpen),
              color: _sleeveOptionsOpen ? accent : Colors.white70,
              size: 20,
            ),
          ),
          onPressed: () =>
              setState(() => _sleeveOptionsOpen = !_sleeveOptionsOpen),
        ),
      ),
    ],
  );

  Widget _sleeveGlassOptions(Color accent) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 260),
    switchInCurve: Curves.easeOutBack,
    switchOutCurve: Curves.easeInCubic,
    transitionBuilder: (child, animation) => SizeTransition(
      sizeFactor: animation,
      child: FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(animation),
          child: child,
        ),
      ),
    ),
    child: !_sleeveOptionsOpen
        ? const SizedBox.shrink()
        : Padding(
            key: const ValueKey('sleeve-glass-options'),
            padding: const EdgeInsets.only(top: 14),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: kIsWeb
                  ? Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Colors.white.withValues(alpha: 0.14),
                            accent.withValues(alpha: 0.10),
                            AppColors.surfaceElevated.withValues(alpha: 0.85),
                          ],
                        ),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.16),
                        ),
                      ),
                      child: _secondaryActions(),
                    )
                  : BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(22),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Colors.white.withValues(alpha: 0.12),
                              accent.withValues(alpha: 0.08),
                              AppColors.surfaceElevated.withValues(alpha: 0.58),
                            ],
                          ),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.16),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.35),
                              blurRadius: 24,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: _secondaryActions(),
                      ),
                    ),
            ),
          ),
  );

  Widget _echoDiscWithWave(Song song, double discSize, Color accent) {
    final labelSize = discSize * 0.62;
    return SizedBox(
      width: double.infinity,
      height: discSize + 16,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final waveWidth = constraints.maxWidth;
          return Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.hardEdge,
            children: [
              RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _waveController,
                  builder: (context, _) => CustomPaint(
                    size: Size(waveWidth, 80),
                    painter: _EchoWavePainter(
                      color: accent,
                      phase: _waveController.value * 2 * math.pi,
                    ),
                  ),
                ),
              ),
              Container(
                width: discSize,
                height: discSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const RadialGradient(
                    colors: [
                      Color(0xFF282830),
                      Color(0xFF0A0A0E),
                      Color(0xFF1F1F26),
                      Color(0xFF09090C),
                    ],
                    stops: [0.35, 0.62, 0.82, 1.0],
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.08),
                    width: 1.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.65),
                      blurRadius: 32,
                      offset: const Offset(0, 14),
                    ),
                    BoxShadow(
                      color: accent.withValues(alpha: 0.16),
                      blurRadius: 38,
                    ),
                  ],
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: discSize * 0.80,
                      height: discSize * 0.80,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.05),
                          width: 1,
                        ),
                      ),
                    ),
                    ClipOval(
                      child: Image.network(
                        song.imageUrl,
                        width: labelSize,
                        height: labelSize,
                        fit: BoxFit.cover,
                        filterQuality: kIsWeb
                            ? FilterQuality.low
                            : FilterQuality.medium,
                        errorBuilder: (_, __, ___) => Container(
                          width: labelSize,
                          height: labelSize,
                          color: AppColors.surfaceElevated,
                          child: const Icon(Icons.music_note_rounded, size: 36),
                        ),
                      ),
                    ),
                    Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.background,
                        border: Border.all(color: Colors.white24, width: 1),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _echoControls(AudioPlayer? player, Color accent) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      _modeButton(
        Icons.shuffle_rounded,
        player?.shuffleModeEnabled == true,
        player == null ? null : _audio.toggleShuffle,
      ),
      IconButton(
        iconSize: 34,
        onPressed: player == null
            ? null
            : () {
                _audio.previous();
                _preloadLyrics();
              },
        icon: const Icon(Icons.skip_previous_rounded),
      ),
      GestureDetector(
        onTap: player == null ? null : () async => _audio.togglePlayback(),
        child: SizedBox(
          width: 76,
          height: 76,
          child: AnimatedBuilder(
            animation: _shapeController,
            builder: (context, child) => CustomPaint(
              painter: _ScallopedCirclePainter(
                color: accent,
                progress: _shapeController.value,
              ),
              child: child,
            ),
            child: StreamBuilder<PlayerState>(
              stream: _audio.playerStateStream,
              initialData: player?.playerState,
              builder: (context, snapshot) {
                final state = snapshot.data;
                final loading =
                    state?.processingState == ProcessingState.loading ||
                    state?.processingState == ProcessingState.buffering;
                return Center(
                  child: loading
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Colors.white,
                          ),
                        )
                      : Icon(
                          state?.playing == true
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 36,
                        ),
                );
              },
            ),
          ),
        ),
      ),
      IconButton(
        iconSize: 34,
        onPressed: player == null ? null : _skipNext,
        icon: const Icon(Icons.skip_next_rounded),
      ),
      _modeButton(
        Icons.repeat_rounded,
        player?.loopMode == LoopMode.one,
        player == null ? null : _audio.toggleRepeat,
      ),
    ],
  );

  Widget _echoTimelineSeeker(
    AudioPlayer? player,
    Color accent,
  ) => StreamBuilder<Duration>(
    stream: _audio.positionStream,
    initialData: player?.position ?? Duration.zero,
    builder: (context, positionSnapshot) => StreamBuilder<Duration?>(
      stream: player?.durationStream,
      initialData: player?.duration,
      builder: (context, durationSnapshot) {
        final position = positionSnapshot.data ?? Duration.zero;
        final duration = durationSnapshot.data ?? Duration.zero;
        final maxMs = duration.inMilliseconds > 0 ? duration.inMilliseconds : 1;
        final progress = (position.inMilliseconds / maxMs).clamp(0.0, 1.0);

        void seekTo(double dx, double width) {
          if (player == null || width <= 0 || duration.inMilliseconds <= 0) {
            return;
          }
          final fraction = (dx / width).clamp(0.0, 1.0);
          _audio.seek(
            Duration(
              milliseconds: (fraction * duration.inMilliseconds).round(),
            ),
          );
        }

        return Column(
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => seekTo(d.localPosition.dx, width),
                  onHorizontalDragUpdate: (d) =>
                      seekTo(d.localPosition.dx, width),
                  child: SizedBox(
                    height: 32,
                    width: width,
                    child: AnimatedBuilder(
                      animation: _waveController,
                      builder: (context, _) => CustomPaint(
                        painter: _EchoSeekerPainter(
                          progress: progress,
                          phase: _waveController.value * 2 * math.pi,
                          activeColor: accent,
                          inactiveColor: Colors.white.withValues(alpha: 0.22),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _duration(position),
                  style: TextStyle(color: AppColors.muted, fontSize: 11),
                ),
                Text(
                  _duration(duration),
                  style: TextStyle(color: AppColors.muted, fontSize: 11),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );

  Widget _reorderableTracklist({required Color accent, bool sleeve = false}) {
    final startIndex = _audio.currentIndex ?? 0;
    final songs = _audio.queue.skip(startIndex).take(kIsWeb ? 12 : 30).toList();
    final currentIndex = _audio.currentIndex ?? -1;
    return ReorderableListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      itemCount: songs.length,
      onReorderItem: (oldIndex, newIndex) => unawaited(
        _audio.reorderQueue(startIndex + oldIndex, startIndex + newIndex),
      ),
      itemBuilder: (context, index) {
        final track = songs[index];
        final actualIndex = startIndex + index;
        final active = actualIndex == currentIndex;
        final liked = _likedIds.contains(track.id);
        final handle = active
            ? AnimatedMorphingEq(color: accent)
            : ReorderableDelayedDragStartListener(
                index: index,
                child: const Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(Icons.drag_handle_rounded, color: Colors.white54),
                ),
              );
        if (sleeve) {
          return Material(
            key: ObjectKey(track),
            color: Colors.transparent,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 40,
                    height: 40,
                    child: active
                        ? CustomPaint(
                            painter: _ScallopedCirclePainter(
                              color: accent,
                              progress: 0.5,
                            ),
                            child: const Center(
                              child: AnimatedMorphingEq(
                                color: Colors.white,
                                size: 18,
                              ),
                            ),
                          )
                        : Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: AppColors.surfaceElevated,
                              border: Border.all(color: Colors.white12),
                            ),
                            child: const Icon(
                              Icons.play_arrow_rounded,
                              color: Colors.white70,
                              size: 20,
                            ),
                          ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: InkWell(
                      onTap: () => active
                          ? _audio.togglePlayback()
                          : _audio.playAtIndex(actualIndex),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: active
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: active ? accent : Colors.white,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      liked
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      color: liked ? accent : Colors.white38,
                      size: 20,
                    ),
                    onPressed: _pendingLikeIds.contains(track.id)
                        ? null
                        : () => _toggleSongLike(track),
                  ),
                  handle,
                ],
              ),
            ),
          );
        }
        return _SwipeToDeleteTile(
          key: ObjectKey(track),
          canDismiss: !active && _audio.queue.length > 1,
          borderRadius: 10,
          onDismissed: () => unawaited(
            _audio.removeFromQueue(actualIndex, expectedSongId: track.id),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(
                  track.imageUrl,
                  width: 44,
                  height: 44,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox(
                    width: 44,
                    height: 44,
                    child: Icon(Icons.music_note_rounded),
                  ),
                ),
              ),
              title: Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? accent : Colors.white,
                ),
              ),
              subtitle: Text(
                track.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppColors.muted, fontSize: 11),
              ),
              trailing: handle,
              onTap: () => _audio.playAtIndex(actualIndex),
            ),
          ),
        );
      },
    );
  }

  Widget _desktopQueueList() {
    final queue = _audio.queue;
    final currentIdx = _audio.currentIndex ?? 0;
    if (queue.isEmpty) {
      return Center(
        child: Text('Queue is empty', style: TextStyle(color: AppColors.muted)),
      );
    }
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      itemCount: queue.length,
      onReorderItem: (oldIndex, newIndex) =>
          unawaited(_audio.reorderQueue(oldIndex, newIndex)),
      itemBuilder: (context, index) {
        final song = queue[index];
        final isCurrent = index == currentIdx;
        return _SwipeToDeleteTile(
          key: ValueKey('desktop-queue-${song.id}'),
          canDismiss: !isCurrent && queue.length > 1,
          borderRadius: 10,
          onDismissed: () =>
              unawaited(_audio.removeFromQueue(index, expectedSongId: song.id)),
          child: Material(
            key: ValueKey(song.id),
            type: MaterialType.transparency,
            child: ListTile(
              dense: true,
              selected: isCurrent,
              selectedTileColor: AppColors.accent.withValues(alpha: 0.15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(
                  song.imageUrl,
                  width: 40,
                  height: 40,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => SizedBox(
                    width: 40,
                    height: 40,
                    child: ColoredBox(
                      color: AppColors.surfaceElevated,
                      child: Icon(Icons.music_note_rounded, size: 20),
                    ),
                  ),
                ),
              ),
              title: Text(
                song.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
                  color: isCurrent ? AppColors.accent : Colors.white,
                ),
              ),
              subtitle: Text(
                song.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: AppColors.muted),
              ),
              trailing: isCurrent
                  ? AnimatedMorphingEq(color: AppColors.accent, size: 18)
                  : ReorderableDragStartListener(
                      index: index,
                      child: const Icon(
                        Icons.drag_handle_rounded,
                        color: Colors.white38,
                      ),
                    ),
              onTap: () async {
                await _audio.playAtIndex(index);
              },
            ),
          ),
        );
      },
    );
  }

  Widget _background(Song song) => RepaintBoundary(
    child: Stack(
      fit: StackFit.expand,
      children: [
        if (kIsWeb)
          Image.network(
            song.imageUrl,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.low,
            errorBuilder: (_, __, ___) => const ColoredBox(color: Colors.black),
          )
        else
          ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Image.network(
              song.imageUrl,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, __, ___) =>
                  const ColoredBox(color: Colors.black),
            ),
          ),
        ColoredBox(color: Colors.black.withValues(alpha: kIsWeb ? .82 : .76)),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withValues(alpha: .15),
                Colors.black.withValues(alpha: .48),
                Colors.black.withValues(alpha: .97),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(10, 4, 10, 0),
    child: Row(
      children: [
        IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 31),
        ),
        const Expanded(
          child: Column(
            children: [
              Text(
                'LOOPIN',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 3,
                ),
              ),
              SizedBox(height: 3),
              Text(
                'NOW PLAYING',
                style: TextStyle(
                  fontSize: 9,
                  color: Colors.white54,
                  letterSpacing: 1.8,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Change player design',
          onPressed: _showModePicker,
          icon: const Icon(Icons.dashboard_customize_rounded),
        ),
      ],
    ),
  );

  Widget _coverCard(Song song, {bool withHero = true}) {
    final card = Container(
      constraints: const BoxConstraints(maxWidth: 390),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .5),
            blurRadius: 42,
            offset: const Offset(0, 18),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: AspectRatio(
          aspectRatio: 1,
          child: Image.network(
            song.imageUrl,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.high,
            errorBuilder: (_, __, ___) => ColoredBox(
              color: AppColors.surfaceElevated,
              child: const Icon(Icons.music_note_rounded, size: 80),
            ),
          ),
        ),
      ),
    );
    return withHero ? Hero(tag: 'player-art-${song.id}', child: card) : card;
  }

  Widget _artworkSlideTransition(Song song, Widget child) {
    return LayoutBuilder(
        builder: (context, constraints) {
          final cardWidth = constraints.maxWidth.clamp(120.0, 390.0);
          final queue = _audio.queue;
          final currentIdx = _audio.currentIndex ?? -1;
          final isNext = _dragOffset < 0;
          final peekIdx = isNext ? currentIdx + 1 : currentIdx - 1;
          final Song? peekSong =
              (_dragOffset != 0 &&
                  currentIdx >= 0 &&
                  peekIdx >= 0 &&
                  peekIdx < queue.length)
              ? queue[peekIdx]
              : null;
          final dragProgress = (_dragOffset.abs() / 84.0).clamp(0.0, 1.0);
          final gap = 18.0;
          final currentSlideX = _dragOffset * 1.9;
          final peekOffsetX = isNext
              ? cardWidth + gap + currentSlideX
              : -cardWidth - gap + currentSlideX;

          return ClipRect(
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (peekSong != null)
                  Transform.translate(
                    offset: Offset(peekOffsetX, 0),
                    child: Transform.scale(
                      scale: 0.90 + 0.10 * dragProgress,
                      child: Opacity(
                        opacity: (0.35 + 0.65 * dragProgress).clamp(0.0, 1.0),
                        child: _coverCard(peekSong, withHero: false),
                      ),
                    ),
                  ),
                Transform.translate(
                  offset: Offset(currentSlideX, 0),
                  child: Opacity(
                    opacity: (1.0 - (_dragOffset.abs() / 220)).clamp(0.65, 1.0),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 360),
                      switchInCurve: Curves.easeInOutCubic,
                      switchOutCurve: Curves.easeInOutCubic,
                      transitionBuilder: (child, animation) {
                        final isIncoming =
                            child.key == ValueKey('art-${song.id}');
                        final offsetTween = isIncoming
                            ? Tween<Offset>(
                                begin: Offset(0.24 * _swipeDirection, 0),
                                end: Offset.zero,
                              )
                            : Tween<Offset>(
                                begin: Offset(-0.24 * _swipeDirection, 0),
                                end: Offset.zero,
                              );
                        return SlideTransition(
                          position: animation.drive(offsetTween),
                          child: FadeTransition(
                            opacity: animation,
                            child: child,
                          ),
                        );
                      },
                      child: KeyedSubtree(
                        key: ValueKey('art-${song.id}'),
                        child: child,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
  }

  Widget _artwork(Song song) => _artworkSlideTransition(song, _coverCard(song));

  Widget _metadata(Song song) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              song.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 25,
                height: 1.12,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              song.artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.accent,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            if ((song.album ?? '').isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                song.album!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
      IconButton(
        onPressed: _showSongActions,
        icon: const Icon(Icons.more_horiz_rounded),
      ),
    ],
  );

  Widget _progress(AudioPlayer? player) => StreamBuilder<Duration>(
    stream: _audio.positionStream,
    initialData: player?.position ?? Duration.zero,
    builder: (context, positionSnapshot) => StreamBuilder<Duration?>(
      stream: player?.durationStream,
      initialData: player?.duration,
      builder: (context, durationSnapshot) {
        final position = positionSnapshot.data ?? Duration.zero;
        final duration = durationSnapshot.data ?? Duration.zero;
        final max = duration.inMilliseconds > 0
            ? duration.inMilliseconds.toDouble()
            : 1.0;
        final value = position.inMilliseconds.clamp(0, max.toInt()).toDouble();
        return Column(
          children: [
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
              ),
              child: Slider(
                min: 0,
                max: max,
                value: value,
                activeColor: AppColors.accent,
                inactiveColor: Colors.white24,
                onChanged: player == null
                    ? null
                    : (v) => _audio.seek(Duration(milliseconds: v.toInt())),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _duration(position),
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
                Text(
                  _duration(duration),
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );

  Widget _mainControls(AudioPlayer? player) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      _modeButton(
        Icons.shuffle_rounded,
        player?.shuffleModeEnabled == true,
        player == null ? null : _audio.toggleShuffle,
      ),
      IconButton(
        iconSize: 38,
        onPressed: player == null
            ? null
            : () {
                _audio.previous();
                _preloadLyrics();
              },
        icon: const Icon(Icons.skip_previous_rounded),
      ),
      GestureDetector(
        onTap: player == null
            ? null
            : () async {
                await _audio.togglePlayback();
              },
        child: Container(
          width: 74,
          height: 74,
          decoration: BoxDecoration(
            color: AppColors.accent,
            shape: BoxShape.circle,
          ),
          child: StreamBuilder<PlayerState>(
            stream: _audio.playerStateStream,
            initialData: player?.playerState,
            builder: (context, snapshot) {
              final state = snapshot.data;
              final loading =
                  state?.processingState == ProcessingState.loading ||
                  state?.processingState == ProcessingState.buffering;
              return Center(
                child: loading
                    ? const SizedBox(
                        width: 25,
                        height: 25,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        state?.playing == true
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 40,
                      ),
              );
            },
          ),
        ),
      ),
      IconButton(
        iconSize: 38,
        onPressed: player == null ? null : _skipNext,
        icon: const Icon(Icons.skip_next_rounded),
      ),
      _modeButton(
        Icons.repeat_rounded,
        player?.loopMode == LoopMode.one,
        player == null ? null : _audio.toggleRepeat,
      ),
    ],
  );

  Future<void> _skipNext() async {
    final previousIndex = _audio.currentIndex;
    await _audio.next();
    if (!mounted) return;
    _preloadLyrics();
    if (_audio.currentIndex != previousIndex) _showEngineHint();
  }

  Widget _modeButton(IconData icon, bool active, VoidCallback? onTap) =>
      IconButton(
        onPressed: onTap,
        icon: Icon(icon, color: active ? AppColors.accent : Colors.white70),
      );

  Future<void> _refreshCurrentSongPlaylistState(Song? song) async {
    if (song == null) {
      if (mounted) setState(() => _currentSongPlaylistIds = <int>{});
      return;
    }
    try {
      final ids = await PlaylistService().playlistIdsContainingSong(song.id);
      if (!mounted || _current?.id != song.id) return;
      setState(() => _currentSongPlaylistIds = ids);
    } catch (_) {
      // Keep the last known state if local storage is temporarily unavailable.
    }
  }

  Future<void> _toggleSongLike(Song song) async {
    if (!_pendingLikeIds.add(song.id)) return;
    final liked = !_likedIds.contains(song.id);

    _recommendations.setLikeLocally(song.id, liked);
    if (mounted) {
      setState(() {
        if (liked) {
          _likedIds.add(song.id);
        } else {
          _likedIds.remove(song.id);
        }
      });
    }

    try {
      await _recommendations.syncLike(song, liked);
      if (!mounted) return;
      try {
        context.read<LibraryBloc>().add(const LibraryRefreshed());
      } catch (_) {}
    } catch (error) {
      _recommendations.setLikeLocally(song.id, !liked);
      if (mounted) {
        setState(() {
          if (liked) {
            _likedIds.remove(song.id);
          } else {
            _likedIds.add(song.id);
          }
        });
        LoopinSnackBar.show(
          context,
          'Could not update your local library: $error',
          type: LoopinSnackBarType.error,
        );
      }
    } finally {
      _pendingLikeIds.remove(song.id);
    }
  }

  Future<void> _toggleCurrentSongLike() async {
    final song = _current;
    if (song == null) return;
    await _toggleSongLike(song);
  }

  void _openCurrentLyrics() {
    final song = _current;
    if (song == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => LyricsPage(song: song)),
    );
  }

  Widget _secondaryActions() => Row(
    children: [
      _actionTile(
        _likedIds.contains(_current?.id)
            ? Icons.favorite_rounded
            : Icons.favorite_border_rounded,
        _likedIds.contains(_current?.id) ? 'Liked' : 'Like',
        _toggleCurrentSongLike,
      ),
      const SizedBox(width: 10),
      _recommendationEngineTile(),
      const SizedBox(width: 10),
      _actionTile(
        _currentSongPlaylistIds.isEmpty
            ? Icons.playlist_add_rounded
            : Icons.playlist_add_check_rounded,
        _currentSongPlaylistIds.isEmpty ? 'Playlist' : 'In playlist',
        _showPlaylistPicker,
      ),
      const SizedBox(width: 10),
      Expanded(
        child: ValueListenableBuilder<bool>(
          valueListenable: _audio.spatial3dNotifier,
          builder: (context, enabled, _) => _actionTileContent(
            Icons.surround_sound_rounded,
            enabled ? 'Effects' : 'Effects',
            onTap: _show3dAudioSheet,
            active: enabled,
          ),
        ),
      ),
      const SizedBox(width: 10),
      _actionTile(Icons.lyrics_outlined, 'Lyrics', _openCurrentLyrics),
    ],
  );

  Widget _build3dEffectSlider({
    required String title,
    required ValueNotifier<double> notifier,
    required double min,
    required double max,
    required int divisions,
    required String Function(double) valueLabel,
    required ValueChanged<double> onChanged,
    required String minLabel,
    required String maxLabel,
  }) {
    return ValueListenableBuilder<double>(
      valueListenable: notifier,
      builder: (context, value, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                valueLabel(value),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: AppColors.accent,
                ),
              ),
            ],
          ),
          Slider(
            value: value.clamp(min, max).toDouble(),
            min: min,
            max: max,
            divisions: divisions,
            activeColor: AppColors.accent,
            onChanged: onChanged,
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                minLabel,
                style: TextStyle(color: AppColors.muted, fontSize: 11),
              ),
              Text(
                maxLabel,
                style: TextStyle(color: AppColors.muted, fontSize: 11),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _show3dAudioSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
            child: ValueListenableBuilder<bool>(
              valueListenable: _audio.spatial3dNotifier,
              builder: (context, enabled, _) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Icon(
                        Icons.surround_sound_rounded,
                        color: AppColors.accent,
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Effects',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Switch.adaptive(
                        value: enabled,
                        activeThumbColor: AppColors.accent,
                        onChanged: (value) => _audio.set3dAudioEnabled(value),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Shape the sound in real time with spatial movement and lightweight audio effects.',
                    style: TextStyle(color: AppColors.muted, fontSize: 12),
                  ),
                  if (enabled) ...[
                    const SizedBox(height: 18),
                    _build3dEffectSlider(
                      title: 'Sweep speed',
                      notifier: _audio.spatial3dSpeedNotifier,
                      min: 0.4,
                      max: 2.5,
                      divisions: 21,
                      valueLabel: (v) => '${v.toStringAsFixed(1)}x',
                      onChanged: _audio.set3dAudioSpeed,
                      minLabel: 'Slow',
                      maxLabel: 'Fast',
                    ),
                    const SizedBox(height: 12),
                    _build3dEffectSlider(
                      title: 'Stereo offset',
                      notifier: _audio.spatial3dOffsetNotifier,
                      min: 0,
                      max: 1,
                      divisions: 20,
                      valueLabel: (v) => '${(v * 100).round()}%',
                      onChanged: _audio.set3dAudioOffset,
                      minLabel: 'Subtle',
                      maxLabel: 'Wide',
                    ),
                    const SizedBox(height: 12),
                    _build3dEffectSlider(
                      title: 'Playback speed',
                      notifier: _audio.spatial3dPlaybackSpeedNotifier,
                      min: 0.75,
                      max: 1.25,
                      divisions: 20,
                      valueLabel: (v) => '${v.toStringAsFixed(2)}x',
                      onChanged: _audio.set3dPlaybackSpeed,
                      minLabel: 'Slower',
                      maxLabel: 'Faster',
                    ),
                    const SizedBox(height: 12),
                    _build3dEffectSlider(
                      title: 'EQ warmth',
                      notifier: _audio.spatial3dEqIntensityNotifier,
                      min: 0,
                      max: 1,
                      divisions: 20,
                      valueLabel: (v) =>
                          v < 0.01 ? 'Off' : '${(v * 100).round()}%',
                      onChanged: _audio.set3dEqIntensity,
                      minLabel: 'Neutral',
                      maxLabel: 'Warm',
                    ),
                    const SizedBox(height: 12),
                    _build3dEffectSlider(
                      title: 'Reverb',
                      notifier: _audio.spatial3dReverbNotifier,
                      min: 0,
                      max: 1,
                      divisions: 20,
                      valueLabel: (v) =>
                          v < 0.01 ? 'Off' : '${(v * 100).round()}%',
                      onChanged: _audio.set3dReverb,
                      minLabel: 'Dry',
                      maxLabel: 'Deep',
                    ),
                    const SizedBox(height: 12),
                    _build3dEffectSlider(
                      title: 'Ambience',
                      notifier: _audio.spatial3dAmbienceNotifier,
                      min: 0,
                      max: 1,
                      divisions: 20,
                      valueLabel: (v) =>
                          v < 0.01 ? 'Off' : '${(v * 100).round()}%',
                      onChanged: _audio.set3dAmbience,
                      minLabel: 'Close',
                      maxLabel: 'Spacious',
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'EQ, reverb and ambience use Android audio-session effects. Playback speed works across supported players.',
                      style: TextStyle(color: AppColors.muted, fontSize: 11),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _actionTile(IconData icon, String label, [VoidCallback? onTap]) =>
      Expanded(child: _actionTileContent(icon, label, onTap: onTap));

  Widget _recommendationEngineTile() => Expanded(
    child: AnimatedBuilder(
      animation: _engineGlowController,
      builder: (context, _) {
        final glow = _engineHintVisible ? _engineGlowPulse.value : 0.0;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: glow <= 0
                ? const []
                : [
                    BoxShadow(
                      color: AppColors.accent.withValues(alpha: 0.2 * glow),
                      blurRadius: 3 + 7 * glow,
                      spreadRadius: 0.2 + 0.8 * glow,
                    ),
                  ],
          ),
          child: _actionTileContent(
            _v2EngineEnabled
                ? Icons.auto_awesome_rounded
                : Icons.auto_awesome_rounded,
            _v2EngineEnabled ? 'V2' : 'V2',
            onTap: _onRecommendationEngineTap,
            active: _v2EngineEnabled,
          ),
        );
      },
    ),
  );

  Widget _actionTileContent(
    IconData icon,
    String label, {
    VoidCallback? onTap,
    bool active = false,
  }) => TweenAnimationBuilder<double>(
    tween: Tween<double>(begin: 0, end: active ? 1 : 0),
    duration: const Duration(milliseconds: 700),
    curve: Curves.easeInOut,
    builder: (context, progress, _) {
      final backgroundColor = Color.lerp(
        Colors.white.withValues(alpha: .08),
        AppColors.accent.withValues(alpha: .2),
        progress,
      )!;
      final foregroundColor = Color.lerp(
        Colors.white70,
        AppColors.accent,
        progress,
      )!;
      final labelColor = Color.lerp(
        Colors.white60,
        AppColors.accent,
        progress,
      )!;
      return Material(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap:
              onTap ??
              () => LoopinSnackBar.show(
                context,
                '$label is coming next in Loopin.',
              ),
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 11),
            child: Column(
              children: [
                Icon(icon, size: 19, color: foregroundColor),
                const SizedBox(height: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 10,
                    color: labelColor,
                    fontWeight: active ? FontWeight.w700 : FontWeight.normal,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _upNext() {
    final index = _audio.currentIndex ?? -1;
    final queue = _audio.queue;
    final next = index >= 0 && index + 1 < queue.length
        ? queue.skip(index + 1).take(3).toList()
        : <Song>[];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 15, 10, 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: .3),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: .08)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'UP NEXT',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.8,
                  ),
                ),
              ),
              TextButton(onPressed: _showQueue, child: const Text('See all')),
            ],
          ),
          if (next.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(0, 8, 0, 14),
              child: Row(
                children: [
                  Icon(
                    Icons.auto_awesome_rounded,
                    size: 18,
                    color: Colors.white54,
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Building your next songs…',
                      style: TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                  ),
                ],
              ),
            )
          else
            ...next.asMap().entries.map(
              (entry) => _nextTile(entry.key + 1, entry.value),
            ),
        ],
      ),
    );
  }

  Widget _nextTile(int number, Song song) => Material(
    type: MaterialType.transparency,
    child: ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: Image.network(
          song.imageUrl,
          width: 42,
          height: 42,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, __, ___) => SizedBox(
            width: 42,
            height: 42,
            child: ColoredBox(
              color: AppColors.surfaceElevated,
              child: Icon(Icons.music_note_rounded),
            ),
          ),
        ),
      ),
      title: Text(
        song.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
      ),
      subtitle: Text(
        song.artist,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: Colors.white54, fontSize: 11),
      ),
      trailing: Text(
        number.toString().padLeft(2, '0'),
        style: const TextStyle(color: Colors.white24, fontSize: 11),
      ),
      onTap: () async {
        final index = _audio.queue.indexOf(song);
        if (index < 0) return;
        await _audio.playAtIndex(index);
      },
    ),
  );

  void _showQueue() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      isScrollControlled: true,
      builder: (_) => const _QueueSheet(),
    );
  }

  Future<void> _showPlaylistPicker() async {
    final song = _current;
    if (song == null) return;
    final api = PlaylistService();
    final libraryBloc = context.read<LibraryBloc>();
    try {
      final playlists = await api.list();
      final containingIds = await api.playlistIdsContainingSong(song.id);
      if (!mounted) return;
      if (_current?.id == song.id) {
        setState(() => _currentSongPlaylistIds = containingIds);
      }
      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: AppColors.surface,
        builder: (sheetContext) => SafeArea(
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Padding(
                  padding: EdgeInsets.all(18),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Add to playlist',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                if (playlists.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(18),
                    child: Text('No playlists yet. Create one from Library.'),
                  ),
                ...playlists.map(
                  (playlist) => ListTile(
                    leading: const Icon(Icons.queue_music_rounded),
                    title: Text(playlist.name),
                    subtitle: Text('${playlist.songCount} songs'),
                    trailing: containingIds.contains(playlist.id)
                        ? Icon(
                            Icons.check_circle_rounded,
                            color: AppColors.accent,
                          )
                        : playlist.canEdit
                            ? const Icon(Icons.add_rounded)
                            : const Icon(Icons.lock_outline_rounded),
                    onTap: containingIds.contains(playlist.id) ||
                            !playlist.canEdit
                        ? null
                        : () async {
                            try {
                              final added = await api.addSongIfAbsent(
                                playlist.id,
                                song,
                              );
                              if (sheetContext.mounted) {
                                Navigator.pop(sheetContext);
                              }
                              if (mounted) {
                                if (added) {
                                  setState(() {
                                    _currentSongPlaylistIds = {
                                      ..._currentSongPlaylistIds,
                                      playlist.id,
                                    };
                                  });
                                  try {
                                    libraryBloc.add(const LibraryRefreshed());
                                  } catch (_) {}
                                }
                                LoopinSnackBar.show(
                                  context,
                                  added
                                      ? 'Added to ${playlist.name}'
                                      : 'Already in ${playlist.name}',
                                );
                              }
                            } catch (error) {
                              if (mounted) {
                                LoopinSnackBar.show(context, error.toString());
                              }
                            }
                          },
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.add_rounded),
                  title: const Text('Create new playlist'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const PlaylistsPage()),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) LoopinSnackBar.show(context, e.toString());
    }
  }

  Future<void> _downloadCurrentSong() async {
    final index = _audio.currentIndex;
    final queue = _audio.queue;
    if (index == null || index < 0 || index >= queue.length) {
      LoopinSnackBar.show(context, 'No track is currently selected.');
      return;
    }
    final song = queue[index];
    final alreadyDownloaded = await LocalMusicStore().hasDownloadedSong(song.id);
    if (!mounted) return;
    if (alreadyDownloaded) {
      LoopinSnackBar.show(context, 'This track is already in Downloads.');
      return;
    }
    if (song.id.startsWith('ytm:')) {
      LoopinSnackBar.show(
        context,
        'YouTube tracks cannot be downloaded by Loopin. Use an audio file you own or are licensed to save.',
      );
      return;
    }
    final source = song.mediaUrl.trim();
    if (source.isEmpty || source.startsWith('file:')) {
      LoopinSnackBar.show(
        context,
        source.startsWith('file:')
            ? 'This track is already stored on your device.'
            : 'This track has no direct downloadable audio file.',
      );
      return;
    }
    final uri = Uri.tryParse(source);
    if (uri == null || uri.scheme != 'https') {
      LoopinSnackBar.show(context, 'Only direct HTTPS audio files can be saved.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Download audio file?'),
        content: Text(
          'Save "${song.title}" to the shared Music/Loopin folder? Confirm that you own this audio or have permission to download and keep a local copy.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('I have permission'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final localUri = await DeviceStorageService().downloadAuthorizedAudio(
        url: source,
        fileName: '${song.title} - ${song.artist}.mp3',
      );
      if (localUri == null || localUri.isEmpty) {
        throw StateError('The downloaded file location was not returned.');
      }
      await LocalMusicStore().saveDownloadedSong(song, localUri);
      if (mounted) {
        LoopinSnackBar.show(
          context,
          'Saved to Music/Loopin. The file remains after uninstall.',
        );
      }
    } catch (error) {
      if (mounted) {
        LoopinSnackBar.show(context, 'Download failed: $error');
      }
    }
  }

  void _showSongActions() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      builder: (sheetContext) => SafeArea(
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.download_for_offline_outlined),
                title: const Text('Download'),
                subtitle: const Text('Save an audio file you are allowed to keep'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  unawaited(_downloadCurrentSong());
                },
              ),
              ListTile(
                leading: const Icon(Icons.queue_music_rounded),
                title: const Text('Open queue'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _showQueue();
                },
              ),
              ListTile(
                leading: const Icon(Icons.share_outlined),
                title: const Text('Share'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  LoopinSnackBar.show(
                    context,
                    'Sharing is coming next in Loopin.',
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QueueSheet extends StatelessWidget {
  const _QueueSheet();

  @override
  Widget build(BuildContext context) {
    final audio = GlobalAudioService();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * .72,
        child: Column(
          children: [
            const SizedBox(height: 12),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Up next',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    '${(audio.queue.isNotEmpty ? audio.queue.length - 1 : 0)} tracks',
                    style: TextStyle(color: AppColors.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            Expanded(
              child: StatefulBuilder(
                builder: (context, setSheetState) => StreamBuilder<List<Song>>(
                  stream: audio.queueStream,
                  initialData: audio.queue,
                  builder: (context, snapshot) {
                    final songs = audio.queue.isNotEmpty
                        ? audio.queue
                        : (snapshot.data ?? const <Song>[]);
                    if (songs.isEmpty) {
                      return Center(
                        child: Text(
                          'Your queue is empty',
                          style: TextStyle(color: AppColors.muted),
                        ),
                      );
                    }
                    final currentIndex = audio.currentIndex ?? 0;
                    return ReorderableListView.builder(
                      buildDefaultDragHandles: false,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      itemCount: songs.length,
                      onReorderItem: (oldIndex, newIndex) {
                        unawaited(audio.reorderQueue(oldIndex, newIndex));
                        setSheetState(() {});
                      },
                      itemBuilder: (context, index) {
                        final song = songs[index];
                        final active = index == currentIndex;
                        return _SwipeToDeleteTile(
                          key: ValueKey('queue-sheet-${song.id}'),
                          canDismiss: !active && songs.length > 1,
                          borderRadius: 14,
                          backgroundMargin: const EdgeInsets.symmetric(
                            vertical: 3,
                          ),
                          onDismissed: () => unawaited(
                            audio.removeFromQueue(
                              index,
                              expectedSongId: song.id,
                            ),
                          ),
                          child: Material(
                            type: MaterialType.transparency,
                            child: ListTile(
                              selected: active,
                              selectedTileColor: AppColors.surfaceElevated,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                              leading: ClipRRect(
                                borderRadius: BorderRadius.circular(9),
                                child: Image.network(
                                  song.imageUrl,
                                  width: 50,
                                  height: 50,
                                  fit: BoxFit.cover,
                                  filterQuality: FilterQuality.high,
                                  errorBuilder: (_, __, ___) => SizedBox(
                                    width: 50,
                                    height: 50,
                                    child: ColoredBox(
                                      color: AppColors.surfaceElevated,
                                      child: Icon(Icons.music_note_rounded),
                                    ),
                                  ),
                                ),
                              ),
                              title: Text(
                                song.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: active
                                      ? AppColors.accent
                                      : Colors.white,
                                  fontWeight: active
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                              subtitle: Text(
                                active
                                    ? 'Playing now • ${song.artist}'
                                    : song.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: active
                                  ? AnimatedMorphingEq(color: AppColors.accent)
                                  : ReorderableDelayedDragStartListener(
                                      index: index,
                                      child: const Padding(
                                        padding: EdgeInsets.all(8),
                                        child: Icon(
                                          Icons.drag_handle_rounded,
                                          color: Colors.white38,
                                        ),
                                      ),
                                    ),
                              onTap: () async {
                                await audio.playAtIndex(index);
                                if (context.mounted) Navigator.pop(context);
                              },
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SwipeToDeleteTile extends StatefulWidget {
  const _SwipeToDeleteTile({
    super.key,
    required this.canDismiss,
    required this.borderRadius,
    required this.onDismissed,
    required this.child,
    this.backgroundMargin = EdgeInsets.zero,
  });

  final bool canDismiss;
  final double borderRadius;
  final EdgeInsetsGeometry backgroundMargin;
  final VoidCallback onDismissed;
  final Widget child;

  @override
  State<_SwipeToDeleteTile> createState() => _SwipeToDeleteTileState();
}

class _SwipeToDeleteTileState extends State<_SwipeToDeleteTile> {
  double _progress = 0.0;

  Widget _buildSwipeBackground() {
    final p = _progress.clamp(0.0, 1.0);
    return Container(
      margin: widget.backgroundMargin,
      decoration: BoxDecoration(
        color: const Color(0xFFFF5C72).withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(widget.borderRadius),
      ),
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.only(right: 24),
      child: Transform.scale(
        scale: 0.9 + 0.15 * p,
        child: const Icon(
          Icons.delete_outline_rounded,
          color: Color(0xFFFF7A8A),
          size: 24,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = _progress.clamp(0.0, 1.0);
    final bg = _buildSwipeBackground();
    return Dismissible(
      key: widget.key ?? UniqueKey(),
      direction: widget.canDismiss
          ? DismissDirection.endToStart
          : DismissDirection.none,
      dismissThresholds: const {DismissDirection.endToStart: 0.35},
      background: bg,
      secondaryBackground: bg,
      onUpdate: (details) {
        if ((details.progress - _progress).abs() > 0.01 ||
            (details.progress == 0.0 && _progress != 0.0)) {
          setState(() => _progress = details.progress);
        }
      },
      confirmDismiss: (_) async => widget.canDismiss,
      onDismissed: (_) => widget.onDismissed(),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        child: Stack(
          children: [
            if (p > 0)
              Positioned.fill(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FractionallySizedBox(
                    widthFactor: p,
                    heightFactor: 1.0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColors.accent.withValues(
                          alpha: (0.20 + 0.65 * p).clamp(0.0, 1.0),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            widget.child,
          ],
        ),
      ),
    );
  }
}

class _EchoWavePainter extends CustomPainter {
  const _EchoWavePainter({required this.color, required this.phase});
  final Color color;
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height / 2;
    final path = Path()..moveTo(0, midY);
    for (double x = 0; x <= size.width; x += 2) {
      final norm = (x / size.width) * 2 - 1;
      final envelope = math.exp(-norm * norm * 1.4);
      final wave =
          math.sin(x * 0.055 - phase) * 20 + math.sin(x * 0.028 + phase) * 6;
      final y = midY + wave * envelope;
      path.lineTo(x, y);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _EchoWavePainter oldDelegate) =>
      oldDelegate.phase != phase || oldDelegate.color != color;
}

class _ScallopedCirclePainter extends CustomPainter {
  const _ScallopedCirclePainter({required this.color, required this.progress});
  final Color color;
  final double progress;

  double _shapeRadius(int shapeIndex, double theta, double baseRadius) {
    switch (shapeIndex % 4) {
      case 0: // Circle
        return baseRadius * 0.94;
      case 1: // Rounded square (squircle)
        final c = math.cos(theta).abs();
        final s = math.sin(theta).abs();
        final superEllipse = math.pow(math.pow(c, 4) + math.pow(s, 4), -0.25);
        return baseRadius * 0.84 * superEllipse;
      case 2: // 8-lobe scallop
        return baseRadius * (0.93 + 0.08 * math.cos(8 * theta));
      default: // 4-pointed soft star
        return baseRadius * (0.86 + 0.16 * math.cos(4 * theta));
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final baseRadius = (math.min(size.width, size.height) / 2) - 4;
    const shapeCount = 4;
    final scaled = progress * shapeCount;
    final fromIndex = scaled.floor() % shapeCount;
    final toIndex = (fromIndex + 1) % shapeCount;
    final t = Curves.easeInOutCubic.transform(scaled - scaled.floor());
    final rotation = progress * 2 * math.pi;

    const steps = 180;
    final path = Path();
    for (var i = 0; i <= steps; i++) {
      final theta = (i / steps) * 2 * math.pi;
      final r1 = _shapeRadius(fromIndex, theta, baseRadius);
      final r2 = _shapeRadius(toIndex, theta, baseRadius);
      final r = lerpDouble(r1, r2, t)!;
      final angle = theta + rotation;
      final point = Offset(
        center.dx + r * math.cos(angle),
        center.dy + r * math.sin(angle),
      );
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();

    if (!kIsWeb) {
      canvas.drawShadow(path, color.withValues(alpha: 0.45), 14, false);
    }
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _ScallopedCirclePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

class _EchoSeekerPainter extends CustomPainter {
  const _EchoSeekerPainter({
    required this.progress,
    required this.phase,
    required this.activeColor,
    required this.inactiveColor,
  });

  final double progress;
  final double phase;
  final Color activeColor;
  final Color inactiveColor;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height / 2;
    final splitX = (progress * size.width).clamp(0.0, size.width);

    // Unplayed straight track
    canvas.drawLine(
      Offset(splitX, midY),
      Offset(size.width, midY),
      Paint()
        ..color = inactiveColor
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round,
    );

    // Played animated squiggly wave track
    if (splitX > 1) {
      final path = Path()..moveTo(0, midY);
      for (double x = 0; x <= splitX; x += 2) {
        final y = midY + math.sin(x * 0.18 - phase * 2) * 3.2;
        path.lineTo(x, y);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = activeColor.withValues(alpha: 0.28)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = activeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.8
          ..strokeCap = StrokeCap.round,
      );
    }

    // Pill playhead thumb
    final thumbRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(splitX, midY), width: 4.5, height: 18),
      const Radius.circular(3),
    );
    canvas.drawShadow(
      Path()..addRRect(thumbRect),
      activeColor.withValues(alpha: 0.6),
      6,
      false,
    );
    canvas.drawRRect(thumbRect, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _EchoSeekerPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.phase != phase ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.inactiveColor != inactiveColor;
}

class _VinylWaveformPainter extends CustomPainter {
  const _VinylWaveformPainter({
    required this.progress,
    required this.seed,
    required this.activeColor,
    required this.inactiveColor,
  });

  final double progress;
  final int seed;
  final Color activeColor;
  final Color inactiveColor;

  @override
  void paint(Canvas canvas, Size size) {
    const barCount = 44;
    final midY = size.height / 2;
    final playheadX = (progress * size.width).clamp(0.0, size.width);
    final step = size.width / (barCount - 1);

    // Center baseline (active left of playhead, inactive right)
    final activeLinePaint = Paint()
      ..color = activeColor.withValues(alpha: 0.75)
      ..strokeWidth = 1.4;
    final inactiveLinePaint = Paint()
      ..color = inactiveColor
      ..strokeWidth = 1.2;
    canvas.drawLine(Offset(0, midY), Offset(playheadX, midY), activeLinePaint);
    canvas.drawLine(
      Offset(playheadX, midY),
      Offset(size.width, midY),
      inactiveLinePaint,
    );

    final activeBarPaint = Paint()
      ..color = activeColor.withValues(alpha: 0.85)
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;
    final inactiveBarPaint = Paint()
      ..color = inactiveColor
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;

    for (var i = 0; i < barCount; i++) {
      final x = i * step;
      final hash = ((seed * 31 + i * 17) ^ (i * 131)) & 0xFF;
      final halfHeight = 6.0 + (hash % 24);
      final isPlayed = x <= playheadX;
      final paint = isPlayed ? activeBarPaint : inactiveBarPaint;

      canvas.drawLine(
        Offset(x, midY - halfHeight),
        Offset(x, midY + halfHeight),
        paint,
      );
      canvas.drawCircle(Offset(x, midY - halfHeight), 1.6, paint);
      canvas.drawCircle(Offset(x, midY + halfHeight), 1.6, paint);
    }

    // Playhead vertical line + center thumb
    final playheadLine = Paint()
      ..color = Colors.white.withValues(alpha: 0.9)
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(playheadX, 6),
      Offset(playheadX, size.height - 6),
      playheadLine,
    );

    canvas.drawCircle(
      Offset(playheadX, midY),
      5.5,
      Paint()..color = activeColor,
    );
    canvas.drawCircle(
      Offset(playheadX, midY),
      2.5,
      Paint()..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(covariant _VinylWaveformPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.seed != seed ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.inactiveColor != inactiveColor;
}

class _SleeveSeekerPainter extends CustomPainter {
  const _SleeveSeekerPainter({
    required this.progress,
    required this.activeColor,
    required this.trackColor,
  });

  final double progress;
  final Color activeColor;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height / 2;
    final thumbX = (progress * size.width).clamp(8.0, size.width - 8.0);
    const trackHeight = 6.0;

    // Outer recessed groove capsule
    final bgRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(size.width / 2, midY),
        width: size.width,
        height: trackHeight,
      ),
      const Radius.circular(trackHeight / 2),
    );
    canvas.drawRRect(bgRect, Paint()..color = trackColor);
    canvas.drawRRect(
      bgRect,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.08)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );

    // Subtle vinyl groove tick marks along the track
    const tickCount = 28;
    for (var i = 1; i < tickCount; i++) {
      final tx = (i / tickCount) * size.width;
      final isMajor = i % 7 == 0;
      canvas.drawLine(
        Offset(tx, midY - (isMajor ? 6.5 : 4.0)),
        Offset(tx, midY + (isMajor ? 6.5 : 4.0)),
        Paint()
          ..color = tx <= thumbX
              ? activeColor.withValues(alpha: 0.45)
              : Colors.white.withValues(alpha: 0.12)
          ..strokeWidth = isMajor ? 1.4 : 1.0
          ..strokeCap = StrokeCap.round,
      );
    }

    // Active played capsule with soft glow
    if (thumbX > 2) {
      final activeRect = RRect.fromRectAndRadius(
        Rect.fromLTRB(
          0,
          midY - trackHeight / 2,
          thumbX,
          midY + trackHeight / 2,
        ),
        const Radius.circular(trackHeight / 2),
      );
      if (!kIsWeb) {
        canvas.drawShadow(
          Path()..addRRect(activeRect),
          activeColor.withValues(alpha: 0.45),
          6,
          false,
        );
      }
      canvas.drawRRect(
        activeRect,
        Paint()
          ..shader = LinearGradient(
            colors: [activeColor.withValues(alpha: 0.7), activeColor],
          ).createShader(activeRect.outerRect),
      );
    }

    // Mini vinyl-spindle thumb
    final thumbCenter = Offset(thumbX, midY);
    if (!kIsWeb) {
      canvas.drawCircle(
        thumbCenter,
        9.5,
        Paint()
          ..color = activeColor.withValues(alpha: 0.25)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }
    canvas.drawCircle(
      thumbCenter,
      7.5,
      Paint()..color = const Color(0xFF141418),
    );
    canvas.drawCircle(
      thumbCenter,
      7.5,
      Paint()
        ..color = activeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
    canvas.drawCircle(thumbCenter, 2.4, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _SleeveSeekerPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.trackColor != trackColor;
}

class _PulseCurveSeekerPainter extends CustomPainter {
  const _PulseCurveSeekerPainter({
    required this.progress,
    required this.activeColor,
    required this.inactiveColor,
  });

  final double progress;
  final Color activeColor;
  final Color inactiveColor;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height / 2;
    const amplitude = 13.0;
    final splitX = (progress * size.width).clamp(0.0, size.width);

    double yForX(double x) =>
        midY + math.sin((x / size.width) * 2 * math.pi) * amplitude;

    // Full unplayed S-curve
    final inactivePath = Path()..moveTo(0, yForX(0));
    for (double x = 2; x <= size.width; x += 2) {
      inactivePath.lineTo(x, yForX(x));
    }
    canvas.drawPath(
      inactivePath,
      Paint()
        ..color = inactiveColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );

    // Played S-curve with gradient fade from left
    if (splitX > 2) {
      final activePath = Path()..moveTo(0, yForX(0));
      for (double x = 2; x <= splitX; x += 2) {
        activePath.lineTo(x, yForX(x));
      }
      canvas.drawPath(
        activePath,
        Paint()
          ..shader = LinearGradient(
            colors: [
              activeColor.withValues(alpha: 0.05),
              activeColor.withValues(alpha: 0.7),
              activeColor,
            ],
            stops: const [0.0, 0.45, 1.0],
          ).createShader(Rect.fromLTWH(0, 0, splitX, size.height))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.0
          ..strokeCap = StrokeCap.round,
      );
    }

    // Playhead dot on the S-curve
    final thumbCenter = Offset(splitX, yForX(splitX));
    canvas.drawCircle(
      thumbCenter,
      9,
      Paint()
        ..color = activeColor.withValues(alpha: 0.28)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawCircle(thumbCenter, 6.0, Paint()..color = activeColor);
    canvas.drawCircle(
      thumbCenter,
      6.0,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(covariant _PulseCurveSeekerPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.inactiveColor != inactiveColor;
}
