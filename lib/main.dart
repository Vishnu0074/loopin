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
    return Scaffold(
      backgroundColor: AppColors.background,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 760;
          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                top: -constraints.maxWidth * .18,
                right: -constraints.maxWidth * .12,
                child: Container(
                  width: constraints.maxWidth * .55,
                  height: constraints.maxWidth * .55,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        AppColors.accent.withOpacity(.16),
                        AppColors.accent.withOpacity(0),
                      ],
                    ),
                  ),
                ),
              ),
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Image.asset(
                          'assets/images/Lloopin.png',
                          height: wide ? 112 : 86,
                          fit: BoxFit.contain,
                        ),
                        const SizedBox(height: 22),
                        Text(
                          'Because one play is never enough.',
                          textAlign: TextAlign.center,
                          style: AppFonts.mono(
                            color: Colors.white.withOpacity(.88),
                            fontSize: wide ? 32 : 24,
                            fontWeight: FontWeight.w700,
                            letterSpacing: wide ? 3 : 1.5,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Because one play is never enough.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Colors.white.withOpacity(.48),
                            fontSize: wide ? 14 : 12,
                            letterSpacing: .3,
                          ),
                        ),
                        const SizedBox(height: 34),
                        SizedBox(
                          width: 92,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: const LinearProgressIndicator(
                              minHeight: 2,
                              backgroundColor: Colors.white12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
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
