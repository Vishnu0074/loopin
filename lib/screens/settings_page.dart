import 'package:flutter/material.dart';
import 'package:loopin/screens/music_preferences_page.dart';
import '../theme/app_theme.dart';
import '../theme/app_palette.dart';
import '../theme/theme_controller.dart';
import '../widgets/animated_morphing_eq.dart';
import '../services/auth_service.dart';
import '../services/audio_service.dart';
import '../services/recommendation_engine_service.dart';
import '../services/realtime_player_service.dart';
import '../services/sync_player_service.dart';
import 'audio_settings_page.dart';
import 'admin_page.dart';
import 'login_page.dart';
import 'profile_page.dart';
import 'debug_console_page.dart';
import 'about_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool staff = false;
  bool _isLoggedIn = false;
  bool _standaloneMode = false;
  bool _modeLoading = true;
  bool _modeUpdating = false;
  bool _v2EngineEnabled = false;
  bool _engineLoading = true;
  bool _engineUpdating = false;

  Future<void> _checkAuth() async {
    final user = await AuthService().restore();
    if (!mounted) return;
    setState(() {
      staff = user?.isStaff == true;
      _isLoggedIn = user != null;
    });
  }

  @override
  void initState() {
    super.initState();
    _checkAuth();
    RecommendationEngineService().initialize().then((_) {
      if (!mounted) return;
      setState(() {
        _v2EngineEnabled = RecommendationEngineService().isV2Enabled;
        _engineLoading = false;
      });
    });
    Future.wait([
      RealtimePlayerService().initializeMode(),
      SyncPlayerService().initializeMode(),
    ]).then((_) {
      if (!mounted) return;
      setState(() {
        _standaloneMode = RealtimePlayerService().standaloneMode;
        _modeLoading = false;
      });
    });
  }

  Future<void> _setRecommendationEngine(bool useV2) async {
    if (_engineUpdating || _engineLoading) return;
    setState(() => _engineUpdating = true);
    try {
      await RecommendationEngineService().select(
        useV2 ? RecommendationEngine.v2 : RecommendationEngine.loopin,
      );
      if (mounted) setState(() => _v2EngineEnabled = useV2);

      // Keep the current track and playhead, but discard the old upcoming
      // recommendation batch so the selected engine takes effect immediately.
      await GlobalAudioService().clearUpcomingRecommendationQueue();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not change recommendation engine: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _engineUpdating = false);
    }
  }

  Future<void> _setStandaloneMode(bool enabled) async {
    if (_modeUpdating) return;
    setState(() => _modeUpdating = true);
    try {
      // Stop both the cloud player socket and any active LAN Sync socket/group.
      await RealtimePlayerService().setStandaloneMode(enabled);
      await SyncPlayerService().setStandaloneMode(enabled);
      if (mounted) setState(() => _standaloneMode = enabled);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not change connection mode: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _modeUpdating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final children = <Widget>[
      Text(
        'Account',
        style: TextStyle(
          fontSize: 14,
          color: palette.muted,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 8),
      _card(
        context,
        children: [
          ListTile(
            leading: const Icon(Icons.person_outline_rounded),
            title: const Text('Profile'),
            subtitle: Text(
              _isLoggedIn
                  ? 'Account details from Loopin'
                  : 'View account profile',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ProfilePage()),
            ).then((_) => _checkAuth()),
          ),
          if (!_isLoggedIn) ...[
            Divider(height: 1, color: palette.divider),
            ListTile(
              leading: Icon(Icons.login_rounded, color: palette.accent),
              title: const Text('Sign in (optional)'),
              subtitle: const Text(
                'Log in to sync favorites and listening rooms',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const LoginPage()),
              ).then((_) => _checkAuth()),
            ),
          ],
        ],
      ),
      if (!_isLoggedIn) ...[
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: FilledButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const LoginPage()),
            ).then((_) => _checkAuth()),
            icon: const Icon(Icons.login_rounded),
            label: const Text('Sign in (optional)'),
            style: FilledButton.styleFrom(
              backgroundColor: palette.accent,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
        ),
      ],
      const SizedBox(height: 24),
      Text(
        'Playback',
        style: TextStyle(
          fontSize: 14,
          color: palette.muted,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 8),
      _card(
        context,
        children: [
          ListTile(
            leading: const AnimatedMorphingEq(),
            title: const Text('Audio quality & effects'),
            subtitle: const Text('Quality, balance, mono and equalizer'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AudioSettingsPage()),
            ),
          ),
          Divider(height: 1, color: palette.divider),
          ListTile(
            leading: const Icon(Icons.tune_rounded),
            title: const Text('Music preferences'),
            subtitle: const Text('Languages and favourite artists'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const MusicPreferencesPage()),
              );
            },
          ),
          Divider(height: 1, color: palette.divider),
          SwitchListTile.adaptive(
            secondary: Icon(
              Icons.auto_awesome_rounded,
              color: _v2EngineEnabled ? palette.accent : null,
            ),
            title: const Text('Recommendation engine'),
            subtitle: Text(
              _engineLoading
                  ? 'Loading engine preference…'
                  : _v2EngineEnabled
                      ? 'V2 Engine · YouTube Music recommendations'
                      : 'Loopin Engine · Django and Monochrome pipeline',
            ),
            activeThumbColor: palette.accent,
            activeTrackColor: palette.accent.withValues(alpha: 0.35),
            value: _v2EngineEnabled,
            onChanged: _engineLoading || _engineUpdating
                ? null
                : _setRecommendationEngine,
          ),
          Divider(height: 1, color: palette.divider),

          const ListTile(
            leading: Icon(Icons.notifications_none_rounded),
            title: Text('Notifications'),
            subtitle: Text('Playback controls and updates'),
            trailing: Icon(Icons.chevron_right_rounded),
          ),
          Divider(height: 1, color: palette.divider),
          SwitchListTile(
            secondary: Icon(
              _standaloneMode
                  ? Icons.cloud_off_rounded
                  : Icons.cloud_sync_rounded,
            ),
            title: const Text('Standalone mode'),
            subtitle: Text(
              _modeLoading
                  ? 'Checking connection mode…'
                  : _standaloneMode
                  ? 'WebSocket connections are disabled. Playback stays on this device.'
                  : 'Keep Loopin connected for remote playback and Sync features.',
            ),
            value: _standaloneMode,
            onChanged: _modeLoading || _modeUpdating
                ? null
                : _setStandaloneMode,
          ),
        ],
      ),
    ];
    children.addAll([
      const SizedBox(height: 24),
      AnimatedBuilder(
        animation: themeController,
        builder: (context, _) {
          final selected = themeController.palette;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Appearance',
                style: TextStyle(
                  fontSize: 14,
                  color: selected.muted,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Material(
                color: selected.surface,
                borderRadius: BorderRadius.circular(20),
                clipBehavior: Clip.antiAlias,
                child: RadioGroup<LoopinThemeId>(
                  groupValue: selected.id,
                  onChanged: (value) {
                    if (value != null) themeController.select(value);
                  },
                  child: Column(
                    children: [
                      for (final palette in AppPalette.all)
                        RadioListTile<LoopinThemeId>(
                          value: palette.id,
                          activeColor: selected.accent,
                          title: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  palette.name,
                                  style: TextStyle(
                                    color: selected.text,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Container(
                                width: 54,
                                height: 22,
                                decoration: BoxDecoration(
                                  color: palette.background,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(color: palette.divider),
                                ),
                                alignment: Alignment.center,
                                child: Container(
                                  width: 28,
                                  height: 5,
                                  decoration: BoxDecoration(
                                    color: palette.accent,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          subtitle: Text(
                            palette.description,
                            style: TextStyle(
                              color: selected.muted,
                              fontSize: 12,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ]);
    // Developer diagnostics retain local log inspection and export tools.
    children.addAll([
      const SizedBox(height: 24),
      Text(
        'Developer tools',
        style: TextStyle(
          fontSize: 14,
          color: palette.muted,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 8),
      _card(
        context,
        children: [
          ListTile(
            leading: Icon(Icons.bug_report_outlined, color: palette.accent),
            title: const Text('Diagnose'),
            subtitle: const Text('View, copy and inspect diagnostic logs'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const DebugConsolePage()),
            ),
          ),
        ],
      ),
    ]);
    if (staff) {
      children.addAll([
        const SizedBox(height: 24),
        Text(
          'Administration',
          style: TextStyle(
            fontSize: 14,
            color: palette.muted,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        _card(
          context,
          children: [
            ListTile(
              leading: const Icon(Icons.admin_panel_settings_outlined),
              title: const Text('Loopin Admin'),
              subtitle: const Text('Switch services and inspect liked songs'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AdminPage()),
              ),
            ),
          ],
        ),
      ]);
    }
    children.addAll([
      const SizedBox(height: 24),
      Text(
        'About',
        style: TextStyle(
          fontSize: 14,
          color: palette.muted,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 8),
      _card(
        context,
        children: [
          ListTile(
            leading: const Icon(Icons.info_outline_rounded),
            title: const Text('About Loopin'),
            subtitle: const Text(
              'App details, credits and open-source licences',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AboutPage()),
            ),
          ),
        ],
      ),
    ]);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: children,
          ),
        ),
      ),
    );
  }

  Widget _card(BuildContext context, {required List<Widget> children}) =>
      Material(
        color: context.palette.surface,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Column(children: children),
      );
}
