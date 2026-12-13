import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/auth_bloc.dart';
import '../services/auth_service.dart';
import '../services/audio_service.dart';
import '../services/recommendation_service.dart';
import '../theme/app_theme.dart';

class PrivacyDataSection extends StatefulWidget {
  const PrivacyDataSection({super.key});

  @override
  State<PrivacyDataSection> createState() => _PrivacyDataSectionState();
}

class _PrivacyDataSectionState extends State<PrivacyDataSection> {
  final _api = AuthService();
  String? _workingAction;

  Future<void> _runAction({required String action, required String title, required String description, required String confirmLabel, bool destructive = false}) async {
    final passwordController = TextEditingController();
    final password = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(description),
            const SizedBox(height: 18),
            TextField(
              controller: passwordController,
              obscureText: true,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Current password', border: OutlineInputBorder()),
              onSubmitted: (_) => Navigator.pop(dialogContext, passwordController.text),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(
            style: destructive ? FilledButton.styleFrom(backgroundColor: const Color(0xFFB3263E)) : null,
            onPressed: () => Navigator.pop(dialogContext, passwordController.text),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    passwordController.dispose();
    if (password == null || password.isEmpty || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    setState(() => _workingAction = action);
    try {
      final result = await _api.submitDataAction(action: action, password: password);
      if (!mounted) return;
      if (action == 'reset_recommendations' || action == 'clear_personal_data') {
        await GlobalAudioService().clearUpcomingRecommendationQueue();
      }
      if (action == 'clear_personal_data') {
        RecommendationService().clearLocalPersonalData();
      }
      if (action == 'delete_account') {
        await _api.logout();
        if (!mounted) return;
        context.read<AuthBloc>().add(const LogoutRequested());
        Navigator.of(context).popUntil((route) => route.isFirst);
        return;
      }
      messenger.showSnackBar(SnackBar(content: Text(result['detail']?.toString() ?? 'Your request is complete.')));
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) setState(() => _workingAction = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = _workingAction != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('PRIVACY & DATA', style: TextStyle(color: AppColors.accent, fontSize: 10, letterSpacing: 1.7, fontWeight: FontWeight.w800)),
        const SizedBox(height: 5),
        const Text('Manage your music data', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        Material(
          color: AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: Colors.white.withValues(alpha: 0.055)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            _actionTile(
              icon: Icons.auto_awesome_outlined,
              title: 'Reset recommendations',
              subtitle: 'Clear your recommendation profile and start fresh. Your likes, playlists and history stay.',
              onTap: busy ? null : () => _runAction(action: 'reset_recommendations', title: 'Reset recommendations?', description: 'Loopin will ignore your previous listening signals and generated recommendation history. Your library and listening history will remain.', confirmLabel: 'Reset recommendations'),
            ),
            _separator(),
            _actionTile(
              icon: Icons.cleaning_services_outlined,
              title: 'Clear personal data',
              subtitle: 'Delete likes, playlists, listening history, statistics and audio settings. Keep your account.',
              destructive: true,
              onTap: busy ? null : () => _runAction(action: 'clear_personal_data', title: 'Clear all personal data?', description: 'This permanently deletes your music library data, listening records, playlists and audio settings. Your account remains active.', confirmLabel: 'Clear my data', destructive: true),
            ),
            _separator(),
            _actionTile(
              icon: Icons.delete_forever_outlined,
              title: 'Delete account permanently',
              subtitle: 'Delete your Loopin account, profile and all associated data. This cannot be undone.',
              destructive: true,
              onTap: busy ? null : () => _runAction(action: 'delete_account', title: 'Delete your account?', description: 'Your account and associated data will be permanently deleted. You will be signed out and need to register again to use Loopin.', confirmLabel: 'Delete account', destructive: true),
            ),
          ]),
        ),
        if (busy) ...[
          const SizedBox(height: 10),
          const LinearProgressIndicator(minHeight: 2),
        ],
      ],
    );
  }

  Widget _separator() => Divider(height: 1, indent: 62, color: Colors.white.withValues(alpha: 0.06));

  Widget _actionTile({required IconData icon, required String title, required String subtitle, required VoidCallback? onTap, bool destructive = false}) => ListTile(
    onTap: onTap,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    leading: Container(
      width: 40, height: 40,
      decoration: BoxDecoration(color: (destructive ? const Color(0xFFFF6B81) : AppColors.accent).withValues(alpha: 0.10), borderRadius: BorderRadius.circular(13)),
      child: Icon(icon, color: destructive ? const Color(0xFFFF6B81) : AppColors.accent, size: 20),
    ),
    title: Text(title, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: destructive ? const Color(0xFFFF8798) : null)),
    subtitle: Padding(padding: const EdgeInsets.only(top: 4), child: Text(subtitle, style: TextStyle(fontSize: 11, color: AppColors.muted))),
    trailing: _workingAction != null ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.chevron_right_rounded, size: 20),
  );
}
