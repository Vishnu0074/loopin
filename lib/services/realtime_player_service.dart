import 'dart:async';
import 'dart:convert';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'auth_service.dart';
import '../models/song.dart';

class RealtimePlayerService {
  static final RealtimePlayerService _instance = RealtimePlayerService._();
  factory RealtimePlayerService() => _instance;
  RealtimePlayerService._();

  static const _socketBase = String.fromEnvironment(
    'LOOPIN_WS_URL',
    defaultValue: 'wss://loopin-api-xuaf.onrender.com/ws/player/',
  );

  WebSocketChannel? _channel;
  StreamSubscription? _subscription;
  Future<void>? _connecting;
  Future<void> Function(String command, Map<String, dynamic> payload)? _onCommand;

  bool get connected => _channel != null;

  Future<void> connect({
    Future<void> Function(String command, Map<String, dynamic> payload)? onCommand,
  }) async {
    _onCommand = onCommand ?? _onCommand;
    if (_channel != null || _connecting != null) return _connecting ?? Future.value();

    _connecting = _connectInternal();
    try {
      await _connecting;
    } finally {
      _connecting = null;
    }
  }

  Future<void> _connectInternal() async {
    final token = await AuthService().accessToken();
    if (token == null || token.isEmpty) return;

    try {
      final uri = Uri.parse(_socketBase).replace(
        queryParameters: {'token': token},
      );
      final channel = WebSocketChannel.connect(uri);
      _channel = channel;

      _subscription = channel.stream.listen(
        (raw) async {
          try {
            final data = raw is String ? jsonDecode(raw) : null;
            if (data is Map && data['type'] == 'player_command') {
              final command = data['command']?.toString();
              if (command != null && _onCommand != null) {
                await _onCommand!(command, Map<String, dynamic>.from(data));
              }
            }
          } catch (_) {}
        },
        onDone: _reset,
        onError: (_, __) => _reset(),
        cancelOnError: false,
      );

      channel.sink.add(jsonEncode({'action': 'subscribe'}));
    } catch (_) {
      _reset();
    }
  }

  void _reset() {
    _subscription?.cancel();
    _subscription = null;
    _channel = null;
  }

  Future<void> sync({
    required Song? currentSong,
    required Duration position,
    required Duration? duration,
    required bool playing,
    required List<Song> queue,
    String? lyrics,
  }) async {
    await connect();
    final channel = _channel;
    if (channel == null) return;

    final payload = {
      'action': 'state',
      'state': {
        'track': currentSong == null
            ? null
            : {
                'id': currentSong.id,
                'title': currentSong.title,
                'artist': currentSong.artist,
                'album': currentSong.album,
                'image_url': currentSong.imageUrl,
                'media_url': currentSong.mediaUrl,
              },
        'position_ms': position.inMilliseconds,
        'duration_ms': (duration ?? Duration.zero).inMilliseconds,
        'playing': playing,
        'queue': queue
            .map((song) => {
                  'id': song.id,
                  'title': song.title,
                  'artist': song.artist,
                  'image_url': song.imageUrl,
                  'media_url': song.mediaUrl,
                })
            .toList(),
        'lyrics': lyrics,
      },
    };

    try {
      channel.sink.add(jsonEncode(payload));
    } catch (_) {
      _reset();
    }
  }

  Future<void> publishLyrics(String trackId, String lyrics) async {
    await connect();
    final channel = _channel;
    if (channel == null) return;
    try {
      channel.sink.add(jsonEncode({
        'action': 'lyrics',
        'track_id': trackId,
        'lyrics': lyrics,
      }));
    } catch (_) {
      _reset();
    }
  }

  Future<void> publishQueue(List<Song> queue) async {
    await connect();
    final channel = _channel;
    if (channel == null) return;
    try {
      channel.sink.add(jsonEncode({
        'action': 'queue',
        'queue': queue
            .map((song) => {
                  'id': song.id,
                  'title': song.title,
                  'artist': song.artist,
                  'image_url': song.imageUrl,
                })
            .toList(),
      }));
    } catch (_) {
      _reset();
    }
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
    await _channel?.sink.close();
    _channel = null;
  }
}
