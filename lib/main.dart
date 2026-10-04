import 'package:flutter/material.dart';
import 'screens/splash.dart';
import 'services/audio_service.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Start audio setup early, but do not block the first Flutter frame.
  GlobalAudioService().ready.catchError((error, stackTrace) {
    debugPrint('Loopin audio initialization failed: $error');
  });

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
