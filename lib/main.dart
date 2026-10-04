import 'package:flutter/material.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'screens/splash.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await JustAudioBackground.init(
    androidNotificationChannelId: 'com.example.loopin.audio',
    androidNotificationChannelName: 'Loopin Playback',
    androidNotificationOngoing: true,
  );
  runApp(const LoopinApp());
}

class LoopinApp extends StatelessWidget {
  const LoopinApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Loopin',
      theme: AppTheme.dark(),
      home: const SplashScreen(),
    );
  }
}
