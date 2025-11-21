import 'package:just_audio/just_audio.dart';

class GlobalAudioService {
  static final GlobalAudioService _instance = GlobalAudioService._internal();
  final AudioPlayer audioPlayer = AudioPlayer();

  factory GlobalAudioService() => _instance;

  GlobalAudioService._internal();
}
