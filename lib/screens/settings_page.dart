import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          const Text('Playback', style: TextStyle(fontSize: 14, color: AppColors.muted, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          _card(
            children: const [
              ListTile(
                leading: Icon(Icons.graphic_eq_rounded),
                title: Text('Audio quality'),
                subtitle: Text('Automatic'),
                trailing: Icon(Icons.chevron_right_rounded),
              ),
              Divider(height: 1, color: AppColors.divider),
              ListTile(
                leading: Icon(Icons.notifications_none_rounded),
                title: Text('Notifications'),
                subtitle: Text('Playback controls and updates'),
                trailing: Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          const SizedBox(height: 24),
          const Text('About', style: TextStyle(fontSize: 14, color: AppColors.muted, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          _card(
            children: const [
              ListTile(
                leading: Icon(Icons.info_outline_rounded),
                title: Text('About Loopin'),
                subtitle: Text('A simple place for music you want to repeat.'),
              ),
              ListTile(
                leading: Icon(Icons.shield_outlined),
                title: Text('Privacy'),
                subtitle: Text('Loopin does not require an account to start listening.'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _card({required List<Widget> children}) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }
}
