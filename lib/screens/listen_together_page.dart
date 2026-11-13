import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:share_plus/share_plus.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../models/song.dart';
import '../services/audio_service.dart';
import '../services/auth_service.dart';
import '../services/monochrome_api.dart';
import '../theme/app_theme.dart';

class ListenTogetherPage extends StatefulWidget {
  const ListenTogetherPage({super.key});
  @override
  State<ListenTogetherPage> createState() => _ListenTogetherPageState();
}

class _ListenTogetherPageState extends State<ListenTogetherPage> {
  final _auth = AuthService();
  final _api = MonochromeApi();
  final _audio = GlobalAudioService();
  final _codeInput = TextEditingController();
  final _searchInput = TextEditingController();
  WebSocketChannel? _socket;
  Completer<void>? _welcomeCompleter;
  StreamSubscription? _messages;
  StreamSubscription? _playerStates;
  StreamSubscription? _indices;
  AudioPlayer? _listener;
  Timer? _heartbeat;
  Timer? _clockSyncTimer;
  Timer? _controlTimer;
  int _serverClockOffsetMs = 0;
  bool _hasClockOffset = false;
  int _stateApplyGeneration = 0;
  int _queueIndex = 0;
  final Map<String, String> _resolvedStreams = {};
  String? _code;
  String? _error;
  bool _host = false, _connected = false, _busy = false, _searching = false, _playing = false;
  List<Song> _queue = [], _results = [];
  List<Map<String, dynamic>> _suggestions = [];
  Song? _current;
  String? _listenerTrackId;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    _playerStates = _audio.playerStateStream.listen((s) {
      if (_host && mounted) {
        setState(() => _playing = s.playing);
        _publishSnapshot();
      }
    });
    _indices = _audio.currentIndexStream.listen((_) {
      if (_host) _publishSnapshot(trackChanged: true);
    });
  }

  @override
  void dispose() {
    _heartbeat?.cancel();
    _clockSyncTimer?.cancel();
    _controlTimer?.cancel();
    _messages?.cancel();
    _socket?.sink.close();
    _playerStates?.cancel();
    _indices?.cancel();
    _listener?.dispose();
    _codeInput.dispose();
    _searchInput.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    setState(() { _busy = true; _error = null; });
    try {
      final data = await _auth.post('/listen-together/rooms/', {});
      await _connect(data['code'].toString());
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
      }
    }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _join() async {
    final code = _codeInput.text.trim().toUpperCase();
    if (code.length != 6) {
      setState(() => _error = 'Enter the 6-character room code.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      await _connect(code);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
      }
    }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _connect(String code) async {
    final token = await _auth.accessToken();
    if (token == null || token.isEmpty) throw StateError('Sign in to use Listen Together.');
    final base = Uri.parse(AuthService.baseUrl);
    final uri = Uri(scheme: base.scheme == 'https' ? 'wss' : 'ws', host: base.host,
      port: base.hasPort ? base.port : null, path: '/ws/listen-together/$code/',
      queryParameters: {'token': token});
    final channel = WebSocketChannel.connect(uri);
    await channel.ready.timeout(const Duration(seconds: 12));
    await _messages?.cancel();
    await _socket?.sink.close();
    _socket = channel;
    _code = code;
    _welcomeCompleter = Completer<void>();
    _messages = channel.stream.listen((raw) { unawaited(_onMessage(raw)); },
      onError: (Object error) {
        if (_welcomeCompleter != null && !_welcomeCompleter!.isCompleted) _welcomeCompleter!.completeError(error);
        if (mounted) setState(() { _connected = false; _error = 'Connection lost. Reopen the room to reconnect.'; });
      },
      onDone: () {
        if (_welcomeCompleter != null && !_welcomeCompleter!.isCompleted) _welcomeCompleter!.completeError(StateError('Room connection was rejected or closed.'));
        if (mounted) setState(() => _connected = false);
      });
    try {
      await _welcomeCompleter!.future.timeout(const Duration(seconds: 8));
    } catch (_) {
      await channel.sink.close();
      await _messages?.cancel();
      _messages = null;
      _socket = null;
      _welcomeCompleter = null;
      _code = null;
      rethrow;
    }
    if (mounted) setState(() { _connected = true; _error = null; });
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(const Duration(seconds: 2), (_) { if (_host) _publishSnapshot(); });
    _sendClockPing();
    _clockSyncTimer?.cancel();
    _clockSyncTimer = Timer.periodic(const Duration(seconds: 5), (_) => _sendClockPing());
  }

  int _int(dynamic value) => value is num ? value.toInt() : int.tryParse('$value') ?? 0;

  void _sendClockPing() {
    _send({'action': 'ping', 'client_time_ms': DateTime.now().millisecondsSinceEpoch});
  }
  Song? _song(dynamic value) => value is Map ? Song.fromJson(Map<String, dynamic>.from(value)) : null;
  List<Song> _songs(dynamic value) => value is List
      ? value.whereType<Map>().map((e) => Song.fromJson(Map<String, dynamic>.from(e))).toList()
      : <Song>[];
  void _send(Map<String, dynamic> value) {
    if (_socket != null && _connected) _socket!.sink.add(jsonEncode(value));
  }

  Future<void> _onMessage(dynamic raw) async {
    try {
      final decoded = jsonDecode(raw.toString());
      if (decoded is! Map) return;
      final data = Map<String, dynamic>.from(decoded);
      final type = data['type'];
      if (type == 'pong') {
        final sent = _int(data['client_time_ms']);
        final received = DateTime.now().millisecondsSinceEpoch;
        final server = _int(data['server_time_ms']);
        if (sent > 0 && server > 0 && received >= sent) {
          final estimate = server - ((sent + received) ~/ 2);
          _serverClockOffsetMs = _hasClockOffset
              ? ((_serverClockOffsetMs * 3) + estimate) ~/ 4
              : estimate;
          _hasClockOffset = true;
        }
        return;
      }
      if (type == 'welcome') {
        final state = Map<String, dynamic>.from(data['state'] ?? {});
        if (mounted) setState(() {
          _host = data['is_host'] == true; _code = data['code']?.toString();
          _suggestions = List<Map<String, dynamic>>.from(data['suggestions'] ?? []);
          _queue = _songs(state['queue']); _current = _song(state['track']);
          _playing = state['playing'] == true; _revision = _int(state['revision']);
          _queueIndex = _int(state['current_index']);
        });
        _preloadUpcoming(_queue, _queueIndex);
        if (_current != null && !_host) unawaited(_applyState(state, _int(state['server_time_ms'])));
        if (_welcomeCompleter != null && !_welcomeCompleter!.isCompleted) _welcomeCompleter!.complete();
      } else if (type == 'playback' || type == 'snapshot') {
        final state = Map<String, dynamic>.from(data['state'] ?? {});
        if (_int(state['revision']) <= _revision) return;
        _revision = _int(state['revision']);
        if (mounted) setState(() {
          _current = _song(state['track']); _playing = state['playing'] == true;
          _queue = _songs(state['queue']);
          _queueIndex = _int(state['current_index']);
        });
        _preloadUpcoming(_queue, _queueIndex);
        final target = type == 'playback'
            ? _int(data['target_epoch_ms'] ?? state['target_epoch_ms'])
            : _int(state['server_time_ms']);
        if (!_host) unawaited(_applyState(state, target));
      } else if (type == 'queue_update') {
        final state = Map<String, dynamic>.from(data['state'] ?? {});
        _revision = _int(state['revision']);
        if (mounted) setState(() {
          _queue = _songs(state['queue']);
          _queueIndex = _int(state['current_index']);
        });
        _preloadUpcoming(_queue, _queueIndex);
      } else if (type == 'suggestions' || type == 'suggestion_decided') {
        if (mounted) setState(() => _suggestions = List<Map<String, dynamic>>.from(data['suggestions'] ?? []));
      } else if (type == 'room_ended') {
        await _leave(localOnly: true);
        if (mounted) setState(() => _error = 'The host ended this room.');
      } else if (type == 'error' && mounted) {
        setState(() => _error = data['message']?.toString());
      }
    } catch (e) { debugPrint('Listen Together message error: $e'); }
  }

  Future<void> _applyState(Map<String, dynamic> state, int targetEpochMs) async {
    final song = _song(state['track']);
    if (song == null) return;
    final generation = ++_stateApplyGeneration;
    final player = _host ? await _audio.player : (_listener ??= AudioPlayer());
    final trackChanged = _host ? false : (_listenerTrackId != song.id || player.audioSource == null);
    if (trackChanged) {
      final url = _resolvedStreams.remove(song.id) ?? await _api.resolveStream(song);
      if (url == null || url.isEmpty) throw StateError('Could not resolve ${song.title}');
      if (generation != _stateApplyGeneration) return;
      await player.setUrl(url, preload: true);
      _listenerTrackId = song.id;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final targetServer = targetEpochMs > 0 ? targetEpochMs : _int(state['server_time_ms']);
    final targetLocal = targetServer > 0 ? targetServer - _serverClockOffsetMs : now;
    final elapsed = targetServer > 0
        ? (now + _serverClockOffsetMs - targetServer).clamp(0, 10000).toInt()
        : 0;
    final position = _int(state['position_ms']) + (state['playing'] == true ? elapsed : 0);
    final signedDrift = player.position.inMilliseconds - position;
    final drift = signedDrift.abs();
    if (generation != _stateApplyGeneration) return;
    if (trackChanged || drift > 180) {
      await player.seek(Duration(milliseconds: position));
      await player.setSpeed(1.0);
    } else if (state['playing'] == true && drift >= 45) {
      final correction = (1.0 - signedDrift / 12000).clamp(0.985, 1.015).toDouble();
      await player.setSpeed(correction);
    } else if (player.speed != 1.0) {
      await player.setSpeed(1.0);
    }
    if (generation != _stateApplyGeneration) return;
    _controlTimer?.cancel();
    final delay = (targetLocal - DateTime.now().millisecondsSinceEpoch).clamp(0, 3000).toInt();
    _controlTimer = Timer(Duration(milliseconds: delay), () {
      if (generation != _stateApplyGeneration) return;
      if (state['playing'] == true) {
        if (!player.playing) unawaited(player.play());
      } else if (player.playing) {
        unawaited(player.pause());
      }
    });
  }

  Future<void> _publishSnapshot({bool trackChanged = false}) async {
    if (!_host || !_connected) return;
    try {
      final player = await _audio.player;
      final index = _audio.currentIndex;
      final queue = _audio.queue;
      final song = index != null && index >= 0 && index < queue.length ? queue[index] : null;
      if (song != null && (trackChanged || song.id != _current?.id)) {
        _current = song;
        _send({'action': 'playback', 'event': 'track', 'track': song.toJson(),
        'target_epoch_ms': DateTime.now().millisecondsSinceEpoch + _serverClockOffsetMs + 150});
      }
      _send({'action': 'heartbeat', 'position_ms': player.position.inMilliseconds,
        'sampled_at_server_ms': DateTime.now().millisecondsSinceEpoch + _serverClockOffsetMs,
        'playing': player.playing, 'track': song?.toJson(),
        'queue': queue.map((s) => s.toJson()).toList(), 'current_index': index ?? 0});
      if (mounted) setState(() { _queue = List<Song>.from(queue); _current = song; _playing = player.playing; });
    } catch (_) {}
  }

  void _preloadUpcoming(List<Song> queue, int currentIndex) {
    if (_host || !_connected || queue.isEmpty) return;
    for (final song in queue.skip(currentIndex + 1).take(3)) {
      if (_resolvedStreams.containsKey(song.id)) continue;
      unawaited(_api.resolveStream(song).then((url) {
        if (url != null && url.isNotEmpty && mounted) _resolvedStreams[song.id] = url;
      }).catchError((Object _) {}));
    }
  }

  Future<void> _search() async {
    final query = _searchInput.text.trim();
    if (query.length < 2) return;
    setState(() { _searching = true; _error = null; });
    try {
      final found = await _api.search(query, pages: 1, limit: 15);
      if (mounted) setState(() => _results = found);
    } catch (e) {
      if (mounted) setState(() => _error = 'Search failed: ${e.toString()}');
    }
    finally { if (mounted) setState(() => _searching = false); }
  }

  void _suggest(Song song) {
    _send({'action': 'suggest', 'track': song.toJson()});
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Suggestion sent to the host.')));
  }

  Future<void> _decide(Map<String, dynamic> item, bool add) async {
    final song = _song(item['track']);
    if (song == null) return;
    if (!add) {
      _send({'action': 'suggestion_decision', 'suggestion_id': item['id'], 'decision': 'dismissed'});
      return;
    }
    try {
      final url = await _api.resolveStream(song);
      if (url == null) throw StateError('No playable stream found.');
      final playable = Song(id: song.id, title: song.title, artist: song.artist, album: song.album,
        imageUrl: song.imageUrl, mediaUrl: url, isrc: song.isrc, language: song.language,
        durationSeconds: song.durationSeconds, tempo: song.tempo, genre: song.genre, lyricsId: song.lyricsId);
      await _audio.appendSongToQueue(playable);
      final updatedQueue = List<Song>.from(_audio.queue);
      if (!updatedQueue.any((entry) => entry.id == playable.id)) updatedQueue.add(playable);
      if (mounted) setState(() => _queue = updatedQueue);
      _send({'action': 'suggestion_decision', 'suggestion_id': item['id'], 'decision': 'added',
        'queue': updatedQueue.map((s) => s.toJson()).toList(), 'current_index': _audio.currentIndex ?? 0});
    } catch (e) { if (mounted) setState(() => _error = e.toString()); }
  }

  Future<void> _toggle() async {
    final player = await _audio.player;
    final wasPlaying = player.playing;
    final now = DateTime.now().millisecondsSinceEpoch;
    const leadMs = 220;
    final targetLocal = now + leadMs;
    final targetServer = targetLocal + _serverClockOffsetMs;
    final position = player.position.inMilliseconds + (wasPlaying ? leadMs : 0);

    _controlTimer?.cancel();
    _controlTimer = Timer(const Duration(milliseconds: leadMs), () {
      if (wasPlaying) {
        unawaited(player.pause());
      } else {
        unawaited(player.play());
      }
    });
    if (mounted) setState(() => _playing = !wasPlaying);
    _send({'action': 'playback', 'event': wasPlaying ? 'pause' : 'play',
      'position_ms': position, 'target_epoch_ms': targetServer});
  }

  Future<void> _next() async {
    final index = _audio.currentIndex ?? 0;
    if (index + 1 < _audio.queue.length) {
      await _audio.playAtIndex(index + 1);
      await _publishSnapshot(trackChanged: true);
    }
  }

  Future<void> _leave({bool localOnly = false}) async {
    if (!localOnly && _host) _send({'action': 'end_room'});
    _heartbeat?.cancel();
    _clockSyncTimer?.cancel();
    _controlTimer?.cancel();
    _stateApplyGeneration++;
    _resolvedStreams.clear();
    await _messages?.cancel(); await _socket?.sink.close();
    _messages = null; _socket = null; _welcomeCompleter = null;
    await _listener?.stop();
    if (mounted) setState(() {
      _code = null; _connected = false; _host = false; _suggestions = [];
      _queue = []; _current = null; _listener = null; _listenerTrackId = null; _playing = false;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.transparent,
    appBar: AppBar(title: const Text('Listen Together'), backgroundColor: Colors.transparent),
    body: SafeArea(child: _code == null ? _entry() : _room()),
  );

  Widget _entry() => ListView(padding: const EdgeInsets.all(22), children: [
    const SizedBox(height: 24),
    const Icon(Icons.headphones_rounded, color: AppColors.accent, size: 58),
    const SizedBox(height: 18),
    const Text('Music is better together.', textAlign: TextAlign.center,
      style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
    const SizedBox(height: 8),
    const Text('Create a room and share its short code. Everyone listens to the same track, in sync.',
      textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted, height: 1.5)),
    const SizedBox(height: 30),
    SizedBox(height: 50, child: FilledButton.icon(onPressed: _busy ? null : _create,
      icon: const Icon(Icons.add), label: const Text('Create a room'),
      style: FilledButton.styleFrom(backgroundColor: AppColors.accent))),
    const SizedBox(height: 26),
    const Text('JOIN A ROOM', style: TextStyle(color: AppColors.muted, fontSize: 11, letterSpacing: 1.5)),
    const SizedBox(height: 10),
    TextField(controller: _codeInput, textCapitalization: TextCapitalization.characters, maxLength: 6,
      style: const TextStyle(color: Colors.white, letterSpacing: 4),
      decoration: const InputDecoration(hintText: 'ENTER CODE', counterText: '', border: OutlineInputBorder())),
    OutlinedButton(onPressed: _busy ? null : _join, child: const Text('Join room')),
    if (_error != null) _errorText(_error!),
  ]);

  Widget _room() => ListView(padding: const EdgeInsets.fromLTRB(18, 8, 18, 28), children: [
    Row(children: [
      Icon(Icons.circle, color: _connected ? Colors.greenAccent : Colors.orangeAccent, size: 9),
      const SizedBox(width: 8),
      Text(_connected ? 'CONNECTED' : 'RECONNECTING', style: const TextStyle(color: AppColors.muted, fontSize: 11)),
      const Spacer(),
      Text(_host ? 'HOST' : 'LISTENER', style: const TextStyle(color: AppColors.accent, fontWeight: FontWeight.bold, fontSize: 11)),
    ]),
    const SizedBox(height: 12),
    Container(padding: const EdgeInsets.all(18), decoration: BoxDecoration(color: Colors.white.withValues(alpha: .06),
      borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.accent.withValues(alpha: .25))),
      child: Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('ROOM CODE', style: TextStyle(color: AppColors.muted, fontSize: 10, letterSpacing: 1.4)),
          const SizedBox(height: 5),
          Text(_code ?? '', style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: 5)),
        ])),
        IconButton(onPressed: () => Share.share('Join my Loopin listening room! Code: ${_code ?? ''}'),
          icon: const Icon(Icons.share_rounded, color: AppColors.accent)),
      ])),
    const SizedBox(height: 20),
    _heading('NOW PLAYING'),
    _nowPlaying(),
    const SizedBox(height: 20),
    _heading(_host ? 'LISTENER SUGGESTIONS' : 'SUGGEST A SONG'),
    if (_host) _suggestionsPanel() else _searchPanel(),
    const SizedBox(height: 20),
    _heading('UP NEXT  •  ${_queue.length}'),
    ..._queue.asMap().entries.map((e) => _songTile(e.value, e.key + 1)),
    if (_error != null) _errorText(_error!),
    const SizedBox(height: 12),
    OutlinedButton(onPressed: _leave, child: Text(_host ? 'End room' : 'Leave room')),
  ]);

  Widget _nowPlaying() {
    final song = _current;
    return Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: const Color(0xFF1A1A20),
      borderRadius: BorderRadius.circular(18)), child: Column(children: [
      Row(children: [
        ClipRRect(borderRadius: BorderRadius.circular(12), child: song?.imageUrl.isNotEmpty == true
          ? Image.network(song!.imageUrl, width: 64, height: 64, fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _art())
          : _art()),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(song?.title ?? 'Waiting for the host', maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(song?.artist ?? 'The host will start playback', maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppColors.muted, fontSize: 12)),
        ])),
      ]),
      if (_host) ...[
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(onPressed: _next, icon: const Icon(Icons.skip_next_rounded, color: Colors.white, size: 30)),
          IconButton(onPressed: _toggle, icon: Icon(_playing ? Icons.pause_circle_filled : Icons.play_circle_fill,
            color: AppColors.accent, size: 48)),
        ]),
        const Text('Only you control playback', style: TextStyle(color: AppColors.muted, fontSize: 10)),
      ] else
        const Padding(padding: EdgeInsets.only(top: 12), child: Text('Playback is controlled by the host',
          style: TextStyle(color: AppColors.muted, fontSize: 11))),
    ]));
  }

  Widget _searchPanel() => Column(children: [
    Row(children: [
      Expanded(child: TextField(controller: _searchInput, style: const TextStyle(color: Colors.white),
        onSubmitted: (_) => _search(), decoration: const InputDecoration(hintText: 'Search songs', prefixIcon: Icon(Icons.search)))),
      IconButton(onPressed: _searching ? null : _search, icon: const Icon(Icons.search, color: AppColors.accent)),
    ]),
    if (_searching) const LinearProgressIndicator(minHeight: 2),
    ..._results.map((s) => _songTile(s, null, trailing: IconButton(onPressed: () => _suggest(s),
      icon: const Icon(Icons.add_circle_outline, color: AppColors.accent)))),
  ]);

  Widget _suggestionsPanel() {
    if (_suggestions.isEmpty) return const Text('No suggestions yet. Listeners can search and send songs here.',
      style: TextStyle(color: AppColors.muted, fontSize: 12));
    return Column(children: _suggestions.map((item) {
      final song = _song(item['track']);
      if (song == null) {
        return const SizedBox.shrink();
      }
      return _songTile(song, null, subtitle: 'Suggested by ${item['user']?.toString() ?? 'listener'}',
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(onPressed: () => _decide(item, true), icon: const Icon(Icons.playlist_add_rounded, color: AppColors.accent)),
          IconButton(onPressed: () => _decide(item, false), icon: const Icon(Icons.close_rounded, color: AppColors.muted)),
        ]));
    }).toList());
  }

  Widget _songTile(Song song, int? number, {Widget? trailing, String? subtitle}) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
    leading: number == null ? ClipRRect(borderRadius: BorderRadius.circular(8),
      child: song.imageUrl.isEmpty ? _art(42) : Image.network(song.imageUrl, width: 42, height: 42,
        fit: BoxFit.cover, errorBuilder: (_, __, ___) => _art(42)))
      : SizedBox(width: 28, child: Text(number.toString(), style: const TextStyle(color: AppColors.muted))),
    title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13)),
    subtitle: Text(subtitle ?? song.artist, maxLines: 1, overflow: TextOverflow.ellipsis,
      style: const TextStyle(color: AppColors.muted, fontSize: 11)),
    trailing: trailing,
  );

  Widget _heading(String value) => Padding(padding: const EdgeInsets.only(bottom: 10),
    child: Text(value, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 1)));

  Widget _art([double size = 64]) => Container(width: size, height: size, color: Colors.white10,
    child: const Icon(Icons.music_note_rounded, color: AppColors.muted));

  Widget _errorText(String value) => Padding(padding: const EdgeInsets.only(top: 12),
    child: Text(value, style: const TextStyle(color: Colors.redAccent, fontSize: 12)));
}
