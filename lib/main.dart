import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'screens/login_page.dart';
import 'screens/home_shell.dart';
import 'screens/splash.dart';
import 'services/auth_service.dart';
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
        if (state is AuthChecking) return const SplashScreen();
        if (state is AuthAuthenticated || state is AuthGuest) {
          return const HomeShell();
        }
        return const LoginPage();
      },
    );
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LoopinApp());
}
