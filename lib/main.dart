import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'screens/login_page.dart';
import 'screens/home_shell.dart';
import 'screens/music_preferences_page.dart';
import 'screens/music_player_page.dart';
import 'screens/onboarding_page.dart';
import 'screens/splash.dart';
import 'services/app_activity_service.dart';
import 'services/app_storage.dart';
import 'services/auth_service.dart';
import 'services/debug_log_service.dart';
import 'services/usage_monitoring_service.dart';
import 'theme/app_theme.dart';
import 'theme/theme_controller.dart';
import 'bloc/auth_bloc.dart';

final GlobalKey<ScaffoldMessengerState> loopinScaffoldMessengerKey =
    GlobalKey<ScaffoldMessengerState>();
final GlobalKey<NavigatorState> loopinNavigatorKey =
    GlobalKey<NavigatorState>();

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
            navigatorKey: loopinNavigatorKey,
            scaffoldMessengerKey: loopinScaffoldMessengerKey,
            debugShowCheckedModeBanner: false,
            title: 'Loopin',
            theme: AppTheme.build(themeController.palette),
            home: BlocListener<AuthBloc, AuthState>(
              listenWhen: (previous, current) => current is AuthUnauthenticated,
              listener: (context, state) {
                if (state is AuthUnauthenticated) {
                  loopinNavigatorKey.currentState?.popUntil(
                    (route) => route.isFirst,
                  );
                  if (state.message != null && state.message!.isNotEmpty) {
                    loopinScaffoldMessengerKey.currentState
                      ?..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: Text(state.message!),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                  }
                }
              },
              child: const _FirstRunGate(),
            ),
          ),
          );
        },
      ),
    );
  }
}

class _FirstRunGate extends StatefulWidget {
  const _FirstRunGate();

  @override
  State<_FirstRunGate> createState() => _FirstRunGateState();
}

class _FirstRunGateState extends State<_FirstRunGate> {
  static const _seenKey = 'loopin_onboarding_seen';
  final _storage = AppStorage();
  bool? _seen;

  @override
  void initState() {
    super.initState();
    _checkSeen();
  }

  Future<void> _checkSeen() async {
    try {
      final value = await _storage.read(key: _seenKey);
      if (mounted) setState(() => _seen = value == 'true');
    } catch (_) {
      if (mounted) setState(() => _seen = true);
    }
  }

  Future<void> _completeOnboarding() async {
    setState(() => _seen = true);
    try {
      await _storage.write(key: _seenKey, value: 'true');
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_seen == null) return const SplashScreen();
    if (_seen == false) {
      return OnboardingPage(onComplete: _completeOnboarding);
    }
    return const _AuthGate();
  }
}

class _AuthGate extends StatelessWidget {
  const _AuthGate();

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthBloc, AuthState>(
      builder: (context, state) {
        if (state is AuthChecking) return const SplashScreen();
        if (state is AuthAuthenticated) return const _PreferenceGate();
        if (state is AuthGuest) return const HomeShell();
        return const LoginPage();
      },
    );
  }
}

class _PreferenceGate extends StatefulWidget {
  const _PreferenceGate();

  @override
  State<_PreferenceGate> createState() => _PreferenceGateState();
}

class _PreferenceGateState extends State<_PreferenceGate> {
  late final Future<Map<String, dynamic>> _preferences;

  @override
  void initState() {
    super.initState();
    _preferences = AuthService().get('/auth/preferences/');
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: _preferences,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const SplashScreen();
        }

        // Preferences are optional for availability: an API/network failure
        // must never lock an authenticated listener out of the app.
        if (snapshot.hasError || !snapshot.hasData) {
          return const HomeShell();
        }

        final data = snapshot.data!;
        final languages = data['preferred_languages'];
        final completed = data['onboarding_completed'] == true &&
            languages is List && languages.length >= 3;
        return completed
            ? HomeShell(initialPreferences: data)
            : const MusicPreferencesPage(onboarding: true);
      },
    );
  }
}

void main() {
  final diagnostics = LoopinDebugLogService.instance;
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    await diagnostics.initialize();
    UsageMonitoringService.instance.configure(
      accessTokenProvider: AuthService().accessToken,
      apiBaseUrl: AuthService.baseUrl,
    );
    await UsageMonitoringService.instance.initialize();
    await themeController.load();
    await MusicPlayerPage.preloadMode();
    AppActivityService().initialize();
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
