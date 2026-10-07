import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'screens/login_page.dart';
import 'screens/home_shell.dart';
import 'services/auth_service.dart';
import 'services/audio_service.dart';
import 'theme/app_theme.dart';
import 'bloc/auth_bloc.dart';

class LoopinApp extends StatelessWidget {
  const LoopinApp({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => AuthBloc(AuthService())..add(const AuthStarted()),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Loopin',
        theme: AppTheme.dark(),
        home: const _AuthGate(),
      ),
    );
  }
}

class _AuthGate extends StatelessWidget {
  const _AuthGate();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthBloc, AuthState>(
      builder: (context, state) {
        if (state is AuthChecking) return const _Splash();
        if (state is AuthAuthenticated || state is AuthGuest) {
          return const HomeShell();
        }
        return const LoginPage();
      },
    );
  }
}

class _Splash extends StatelessWidget {
  const _Splash();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Color(0xff0d0d0d),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              height: 100,
              width: 200,
              child: Image(image: AssetImage('assets/images/Lloopin.png')),
            ),
            Text(
              'Because one play is never enough!',
              style: TextStyle(color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  GlobalAudioService().ready.catchError(
    (error, stack) => debugPrint('Loopin audio initialization failed: $error'),
  );
  runApp(const LoopinApp());
}
