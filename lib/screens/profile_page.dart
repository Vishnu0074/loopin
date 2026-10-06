import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../bloc/auth_bloc.dart';
import '../models/auth_user.dart';
import '../services/auth_service.dart';
import '../services/playlist_service.dart';
import '../theme/app_theme.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});
  @override State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _api = AuthService();
  AuthUser? _user;
  bool _loading = true;
  String? _error;
  Map<String,dynamic> _stats = const {};

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _loadStats() async { try { final d=await PlaylistService().stats(); if(mounted) setState(() => _stats=d); } catch (_) {} }

  Future<void> _load() async {
    try {
      await _loadStats();
      final data = await _api.get('/auth/me/');
      if (!mounted) return;
      setState(() { _user = AuthUser.fromJson(data); _loading = false; _error = null; });
    } catch (error) {
      if (!mounted) return;
      setState(() { _loading = false; _error = error.toString(); });
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = _user;
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          children: [
            Center(child: CircleAvatar(
              radius: 42, backgroundColor: AppColors.surfaceElevated,
              child: Text(_initials(user), style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800)),
            )),
            const SizedBox(height: 14),
            Center(child: Text(user == null ? 'Loopin user' : _displayName(user),
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800))),
            const SizedBox(height: 5),
            Center(child: Text(user?.email ?? 'Loading profile…', style: const TextStyle(color: AppColors.muted))),
            const SizedBox(height: 28),
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else if (_error != null)
              Card(color: AppColors.surface, child: ListTile(
                leading: const Icon(Icons.error_outline_rounded),
                title: const Text('Could not load profile'),
                subtitle: Text(_error!), onTap: _load,
              ))
            else ...[
              _field(Icons.email_outlined, 'Email', user!.email),
              _field(Icons.phone_outlined, 'Phone', user.phoneNumber),
              _field(Icons.alternate_email_rounded, 'Username', user.username),
              _field(Icons.badge_outlined, 'Account', user.isStaff ? 'Staff / Admin' : 'Listener'),
              const SizedBox(height: 18),
              const Text('Your listening', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: _statCard(Icons.schedule_rounded, 'Played', (_stats['total_played_hours'] ?? 0).toString() + ' h')),
                const SizedBox(width: 10),
                Expanded(child: _statCard(Icons.today_rounded, 'Today', (_stats['daily_minutes'] ?? 0).toString() + ' min')),
                const SizedBox(width: 10),
                Expanded(child: _statCard(Icons.local_fire_department_rounded, 'Streak', (_stats['listening_streak_days'] ?? 0).toString() + ' d')),
              ]),
              const SizedBox(height: 18),
              Card(color: AppColors.surface, child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Top played', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                ...((_stats['top_songs'] as List? ?? const []).take(5).map((x) => ListTile(contentPadding: EdgeInsets.zero, dense: true, leading: Text((x['plays'] ?? 0).toString(), style: const TextStyle(color: AppColors.accent, fontWeight: FontWeight.w800)), title: Text(x['title']?.toString() ?? 'Unknown'), subtitle: Text(x['artist']?.toString() ?? ''), trailing: const Icon(Icons.play_arrow_rounded, size: 18)))),
              ]))),
              const SizedBox(height: 28),
              OutlinedButton.icon(
                onPressed: _logout,
                icon: const Icon(Icons.logout_rounded),
                label: const Text('Log out'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  foregroundColor: Colors.redAccent,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('You will need to sign in again to access your account.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Log out')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    context.read<AuthBloc>().add(const LogoutRequested());
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Widget _statCard(IconData icon, String title, String value) => Card(color: AppColors.surface, child: Padding(padding: const EdgeInsets.all(10), child: Column(children: [Icon(icon, color: AppColors.accent), const SizedBox(height: 5), Text(value, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)), Text(title, style: const TextStyle(color: AppColors.muted, fontSize: 10))])));

  Widget _field(IconData icon, String title, String value) => Card(
    color: AppColors.surface,
    child: ListTile(leading: Icon(icon), title: Text(title), subtitle: Text(value.isEmpty ? 'Not provided' : value)),
  );

  String _displayName(AuthUser user) {
    final name = (user.firstName + ' ' + user.lastName).trim();
    return name.isEmpty ? user.username : name;
  }

  String _initials(AuthUser? user) {
    if (user == null) return 'L';
    final name = _displayName(user).trim();
    final parts = name.split(RegExp(r'\s+')).where((part) => part.isNotEmpty).toList();
    if (parts.length >= 2) return (parts.first[0] + parts.last[0]).toUpperCase();
    return name.isEmpty ? 'L' : name.substring(0, 1).toUpperCase();
  }
}
