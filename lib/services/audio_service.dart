import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

class GlobalAudioService {
  static final GlobalAudioService _instance = GlobalAudioService._internal();

  late final Future<void> ready;
  AudioPlayer? _player;

  factory GlobalAudioService() => _instance;

  GlobalAudioService._internal() {
    ready = _initialize();
  }

  Future<void> _initialize() async {
    await JustAudioBackground.init(
      androidNotificationChannelId: 'com.example.loopin.audio',
      androidNotificationChannelName: 'Loopin Playback',
      androidNotificationOngoing: true,
    );

    // Important: create AudioPlayer only after JustAudioBackground has
    // finished creating its internal AudioHandler.
    _player = AudioPlayer();
  }

  Future<AudioPlayer> get player async {
    await ready;
    return _player!;
  }
}
