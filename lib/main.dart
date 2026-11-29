import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'screens/login_page.dart';
import 'screens/home_shell.dart';
import 'screens/music_player_page.dart';
import 'screens/splash.dart';
import 'services/auth_service.dart';
import 'services/debug_log_service.dart';
import 'theme/app_theme.dart';
import 'theme/theme_controller.dart';
import 'bloc/auth_bloc.dart';

final GlobalKey<ScaffoldMessengerState> loopinScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();

class LoopinApp extends StatelessWidget {
  const LoopinApp({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => AuthBloc(AuthService())..add(const AuthStarted()),
      child: Builder(
        builder: (context) {
          AuthService.onSessionExpired = () async {
            context.read<AuthBloc>().add(const SessionExpiredRequested());
          };

          return AnimatedBuilder(
            animation: themeController,
            builder: (context, _) => MaterialApp(
            scaffoldMessengerKey: loopinScaffoldMessengerKey,
            debugShowCheckedModeBanner: false,
            title: 'Loopin',
            theme: AppTheme.build(themeController.palette),
            home: BlocListener<AuthBloc, AuthState>(
              listenWhen: (previous, current) =>
                  current is AuthUnauthenticated &&
                  current.message != null &&
                  current.message!.isNotEmpty,
              listener: (context, state) {
                if (state is AuthUnauthenticated) {
                  loopinScaffoldMessengerKey.currentState
                    ?..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(state.message!),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                }
              },
              child: const _AuthGate(),
            ),
          ),
          );
        },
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

void main() {
  final diagnostics = LoopinDebugLogService.instance;
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    await diagnostics.initialize();
    await themeController.load();
    await MusicPlayerPage.preloadMode();
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      diagnostics.exception(
        details.exception,
        details.stack ?? StackTrace.current,
        source: 'flutter.framework',
      );
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      diagnostics.exception(error, stack, source: 'platform.dispatcher');
      return true;
    };
    diagnostics.record('app.start', {
      'platform': defaultTargetPlatform.name,
      'is_web': kIsWeb,
    });
    runApp(const LoopinApp());
  }, (error, stack) {
    diagnostics.exception(error, stack, source: 'dart.zone');
  });
}
