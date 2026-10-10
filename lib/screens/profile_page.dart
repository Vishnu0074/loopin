import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../bloc/auth_bloc.dart';
import '../models/auth_user.dart';
import '../services/auth_service.dart';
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

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await _api.get('/auth/me/');
      if (!mounted) return;
      setState(() {
        _user = AuthUser.fromJson(data);
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = _user;
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 580),
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
              children: [
                Center(
                  child: CircleAvatar(
                    radius: 42,
                    backgroundColor: AppColors.surfaceElevated,
                    child: Text(
                      _initials(user),
                      style: const TextStyle(fontSize: 25, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Center(
                  child: Text(
                    user == null ? 'Loopin user' : _displayName(user),
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(height: 5),
                Center(
                  child: Text(
                    user?.email ?? 'Loading profile…',
                    style: const TextStyle(color: AppColors.muted),
                  ),
                ),
                const SizedBox(height: 28),
                if (_loading)
                  const Center(child: CircularProgressIndicator())
                else if (_error != null)
                  Card(
                    color: AppColors.surface,
                    child: ListTile(
                      leading: const Icon(Icons.error_outline_rounded),
                      title: const Text('Could not load profile'),
                      subtitle: Text(_error!),
                      onTap: _load,
                    ),
                  )
                else ...[
                  _field(Icons.email_outlined, 'Email', user!.email),
                  _field(Icons.phone_outlined, 'Phone', user.phoneNumber),
                  _field(Icons.alternate_email_rounded, 'Username', user.username),
                  _field(Icons.badge_outlined, 'Account', user.isStaff ? 'Staff / Admin' : 'Listener'),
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

  Widget _field(IconData icon, String title, String value) => Card(
    color: AppColors.surface,
    child: ListTile(leading: Icon(icon), title: Text(title), subtitle: Text(value.isEmpty ? 'Not provided' : value)),
  );

  String _displayName(AuthUser user) {
    final name = '${user.firstName} ${user.lastName}'.trim();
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
