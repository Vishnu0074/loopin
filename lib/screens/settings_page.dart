import 'package:flutter/material.dart';
import 'package:loopin/screens/music_preferences_page.dart';

import '../services/auth_service.dart';
import '../services/external_link_service.dart';
import '../services/local_data_service.dart';
import '../services/realtime_player_service.dart';
import '../services/sync_player_service.dart';
import '../theme/app_palette.dart';
import '../theme/app_theme.dart';
import '../theme/theme_controller.dart';
import '../widgets/animated_morphing_eq.dart';
import 'about_page.dart';
import 'admin_page.dart';
import 'audio_settings_page.dart';
import 'debug_console_page.dart';
import 'login_page.dart';
import 'profile_page.dart';
import 'storage_page.dart';
import 'top_supporters_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool staff = false;
  bool _isLoggedIn = false;
  bool _standaloneMode = true;
  bool _modeLoading = true;
  bool _modeUpdating = false;
  int? _occupiedBytes;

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
    _loadStorageUsage();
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

  Future<void> _loadStorageUsage() async {
    try {
      final summary = await LocalDataService().getStorageUsage();
      if (mounted) setState(() => _occupiedBytes = summary.totalBytes);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Settings',
          style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -0.3),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
            children: [
              _sectionLabel(palette, 'ACCOUNT'),
              _card(
                palette,
                children: [
                  _navTile(
                    palette,
                    icon: Icons.person_outline_rounded,
                    title: 'Profile',
                    subtitle: _isLoggedIn
                        ? 'Account details from Loopin'
                        : 'View account profile',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const ProfilePage()),
                    ).then((_) => _checkAuth()),
                  ),
                  if (!_isLoggedIn) ...[
                    _divider(palette),
                    _navTile(
                      palette,
                      icon: Icons.login_rounded,
                      accented: true,
                      title: 'Sign in',
                      subtitle: 'Optional · Sync favorites and listening rooms',
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const LoginPage()),
                      ).then((_) => _checkAuth()),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 24),
              _sectionLabel(palette, 'PLAYBACK & AUDIO'),
              _card(
                palette,
                children: [
                  _navTile(
                    palette,
                    leading: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: palette.accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      alignment: Alignment.center,
                      child: AnimatedMorphingEq(
                        size: 18,
                        color: palette.accent,
                      ),
                    ),
                    title: 'Audio quality & effects',
                    subtitle: 'Quality, balance, mono and equalizer',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const AudioSettingsPage(),
                      ),
                    ),
                  ),
                  _divider(palette),
                  _navTile(
                    palette,
                    icon: Icons.tune_rounded,
                    title: 'Music preferences',
                    subtitle: 'Languages and favourite artists',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const MusicPreferencesPage(),
                      ),
                    ),
                  ),
                  _divider(palette),
                  _switchTile(
                    palette,
                    icon: _standaloneMode
                        ? Icons.cloud_off_rounded
                        : Icons.cloud_sync_rounded,
                    title: 'Standalone mode',
                    subtitle: _modeLoading
                        ? 'Checking connection mode…'
                        : _standaloneMode
                        ? 'Offline · Backend, stats, profile & Sync disabled'
                        : 'Connected for remote playback and Sync rooms',
                    value: _standaloneMode,
                    onChanged: _modeLoading || _modeUpdating
                        ? null
                        : _setStandaloneMode,
                  ),
                ],
              ),
              const SizedBox(height: 24),
              _sectionLabel(palette, 'STORAGE'),
              _card(
                palette,
                children: [
                  _navTile(
                    palette,
                    icon: Icons.storage_rounded,
                    title: 'Storage & local data',
                    subtitle: _occupiedBytes == null
                        ? 'View occupied space & clear cached data'
                        : '${LocalDataService.formatBytes(_occupiedBytes!)} occupied · Cache, history & playlists',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const StoragePage()),
                    ).then((_) => _loadStorageUsage()),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              AnimatedBuilder(
                animation: themeController,
                builder: (context, _) {
                  final selected = themeController.palette;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _sectionLabel(selected, 'APPEARANCE'),
                      _card(
                        selected,
                        children: [
                          for (var i = 0; i < AppPalette.all.length; i++) ...[
                            if (i > 0) _divider(selected),
                            _themeTile(selected, AppPalette.all[i]),
                            if (AppPalette.all[i].id == LoopinThemeId.custom &&
                                selected.id == LoopinThemeId.custom)
                              _customAccentPicker(selected),
                          ],
                        ],
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 24),
              _sectionLabel(palette, 'DEVELOPER'),
              _card(
                palette,
                children: [
                  _navTile(
                    palette,
                    icon: Icons.bug_report_outlined,
                    accented: true,
                    title: 'Diagnose',
                    subtitle: 'View, copy and inspect diagnostic logs',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const DebugConsolePage(),
                      ),
                    ),
                  ),
                ],
              ),
              if (staff) ...[
                const SizedBox(height: 24),
                _sectionLabel(palette, 'ADMINISTRATION'),
                _card(
                  palette,
                  children: [
                    _navTile(
                      palette,
                      icon: Icons.admin_panel_settings_outlined,
                      title: 'Loopin Admin',
                      subtitle: 'Switch services and inspect liked songs',
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const AdminPage()),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 24),
              _sectionLabel(palette, 'ABOUT'),
              _card(
                palette,
                children: [
                  _navTile(
                    palette,
                    icon: Icons.info_outline_rounded,
                    title: 'About Loopin',
                    subtitle: 'Story, creator credits and licences',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const AboutPage()),
                    ),
                  ),
                  _divider(palette),
                  _navTile(
                    palette,
                    icon: Icons.favorite_outline_rounded,
                    accented: true,
                    title: 'Thanks for loopin! 🩷',
                    subtitle: 'Support Loopin via UPI',
                    onTap: () {
                      final upiUri = Uri(
                        scheme: 'upi',
                        host: 'pay',
                        queryParameters: const {
                          'pa': 'vishnusajan72@oksbi',
                          'pn': 'Vishnu Sajan',
                          'tn': 'Thanks for Loopin! 🩷',
                          'cu': 'INR',
                        },
                      );
                      ExternalLinkService.open(context, upiUri.toString());
                    },
                  ),
                  _divider(palette),
                  _navTile(
                    palette,
                    icon: Icons.volunteer_activism_outlined,
                    title: 'Top supporters',
                    subtitle: 'View people supporting Loopin',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const TopSupportersPage(),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionLabel(AppPalette palette, String text) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 10),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 11,
        letterSpacing: 1.4,
        color: palette.muted,
        fontWeight: FontWeight.w800,
      ),
    ),
  );

  Widget _divider(AppPalette palette) =>
      Divider(height: 1, indent: 64, color: palette.divider);

  Widget _card(AppPalette palette, {required List<Widget> children}) =>
      Material(
        color: palette.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: palette.divider),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(children: children),
      );

  Widget _iconBadge(
    AppPalette palette,
    IconData icon, {
    bool accented = false,
  }) => Container(
    width: 36,
    height: 36,
    decoration: BoxDecoration(
      color: accented
          ? palette.accent.withValues(alpha: 0.14)
          : palette.surfaceElevated,
      borderRadius: BorderRadius.circular(11),
    ),
    child: Icon(
      icon,
      size: 19,
      color: accented ? palette.accent : palette.text,
    ),
  );

  Widget _navTile(
    AppPalette palette, {
    IconData? icon,
    Widget? leading,
    bool accented = false,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) => ListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    leading: leading ?? _iconBadge(palette, icon!, accented: accented),
    title: Text(
      title,
      style: TextStyle(
        color: palette.text,
        fontSize: 14.5,
        fontWeight: FontWeight.w600,
      ),
    ),
    subtitle: Text(
      subtitle,
      style: TextStyle(color: palette.muted, fontSize: 12),
    ),
    trailing: Icon(Icons.chevron_right_rounded, size: 20, color: palette.muted),
    onTap: onTap,
  );

  Widget _switchTile(
    AppPalette palette, {
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool>? onChanged,
  }) => SwitchListTile.adaptive(
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    secondary: _iconBadge(palette, icon, accented: value),
    title: Text(
      title,
      style: TextStyle(
        color: palette.text,
        fontSize: 14.5,
        fontWeight: FontWeight.w600,
      ),
    ),
    subtitle: Text(
      subtitle,
      style: TextStyle(color: palette.muted, fontSize: 12),
    ),
    activeThumbColor: palette.accent,
    activeTrackColor: palette.accent.withValues(alpha: 0.35),
    value: value,
    onChanged: onChanged,
  );

  Widget _themeTile(AppPalette selected, AppPalette item) {
    final isSelected = selected.id == item.id;
    final swatchAccent = item.id == LoopinThemeId.custom
        ? themeController.customAccent
        : item.accent;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: item.background,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: isSelected ? swatchAccent : selected.divider,
            width: isSelected ? 1.6 : 1.0,
          ),
        ),
        alignment: Alignment.center,
        child: Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: swatchAccent,
          ),
        ),
      ),
      title: Text(
        item.name,
        style: TextStyle(
          color: selected.text,
          fontSize: 14.5,
          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
        ),
      ),
      subtitle: Text(
        item.description,
        style: TextStyle(color: selected.muted, fontSize: 12),
      ),
      trailing: Icon(
        isSelected ? Icons.check_circle_rounded : Icons.circle_outlined,
        size: 20,
        color: isSelected ? swatchAccent : selected.divider,
      ),
      onTap: () => themeController.select(item.id),
    );
  }

  Widget _customAccentPicker(AppPalette selected) {
    final active = themeController.customAccent;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Divider(height: 1, thickness: 1, color: selected.divider),
          const SizedBox(height: 12),
          Text(
            'Accent colour',
            style: TextStyle(
              color: selected.muted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final color in AppPalette.customAccentPresets)
                GestureDetector(
                  onTap: () => themeController.setCustomAccent(color),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: active.toARGB32() == color.toARGB32()
                            ? Colors.white
                            : Colors.transparent,
                        width: 2.2,
                      ),
                    ),
                    child: active.toARGB32() == color.toARGB32()
                        ? const Icon(
                            Icons.check_rounded,
                            size: 18,
                            color: Colors.white,
                          )
                        : null,
                  ),
                ),
              GestureDetector(
                onTap: () => _showCustomColorPickerDialog(selected),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: selected.surfaceElevated,
                    shape: BoxShape.circle,
                    border: Border.all(color: selected.divider),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.colorize_rounded,
                    size: 17,
                    color: selected.text,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showCustomColorPickerDialog(AppPalette selected) async {
    var hsv = HSVColor.fromColor(themeController.customAccent);
    final picked = await showDialog<Color>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) {
          final preview = hsv.toColor();
          return AlertDialog(
            title: const Text('Pick accent colour'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  height: 48,
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: preview,
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                const SizedBox(height: 16),
                _hsvSlider(
                  label: 'Hue',
                  value: hsv.hue,
                  max: 360,
                  accent: preview,
                  onChanged: (v) => setDialogState(() => hsv = hsv.withHue(v)),
                ),
                _hsvSlider(
                  label: 'Saturation',
                  value: hsv.saturation,
                  max: 1,
                  accent: preview,
                  onChanged: (v) =>
                      setDialogState(() => hsv = hsv.withSaturation(v)),
                ),
                _hsvSlider(
                  label: 'Brightness',
                  value: hsv.value,
                  max: 1,
                  accent: preview,
                  onChanged: (v) =>
                      setDialogState(() => hsv = hsv.withValue(v)),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: preview,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.pop(dialogContext, preview),
                child: const Text('Apply'),
              ),
            ],
          );
        },
      ),
    );
    if (picked != null) {
      await themeController.setCustomAccent(picked);
    }
  }

  Widget _hsvSlider({
    required String label,
    required double value,
    required double max,
    required Color accent,
    required ValueChanged<double> onChanged,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(fontSize: 12)),
      Slider(
        value: value.clamp(0, max),
        min: 0,
        max: max,
        activeColor: accent,
        onChanged: onChanged,
      ),
    ],
  );
}
