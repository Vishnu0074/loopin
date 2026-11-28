import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/features_entry_card.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  static const _version = '1.0.0+1';
  static const _repository = 'github.com/Vishnu0074/loopin';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('About Loopin')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
            children: [
              const SizedBox(height: 12),
              Center(
                child: Column(
                  children: [
                    Container(
                      width: 104,
                      height: 104,
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(30),
                        border: Border.all(color: AppColors.divider),
                      ),
                      padding: const EdgeInsets.all(14),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: Image.asset(
                          'assets/loopin.png',
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const Icon(
                            Icons.graphic_eq_rounded,
                            size: 52,
                            color: AppColors.accent,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    const Text(
                      'Loopin',
                      style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'A simple place for music you want to repeat.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.muted, height: 1.4),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(30),
                      ),
                      child: const Text(
                        'Version $_version',
                        style: TextStyle(color: AppColors.muted, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),
              _sectionTitle('A little about Loopin'),
              _panel(
                child: const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Loopin is a music player built around a simple idea: your music should feel personal, easy to discover, and effortless to return to. Explore tracks, build your listening queue, save favorites, follow lyrics, and pick up where you left off.\n\nWe’re continuing to improve the listening experience with thoughtful features and a focus on reliable playback.',
                    style: TextStyle(color: AppColors.muted, height: 1.6),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              _sectionTitle('Explore'),
              _panel(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.code_rounded),
                      title: const Text('Open-source notices'),
                      subtitle: const Text('Third-party packages and licences'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => showLicensePage(
                        context: context,
                        applicationName: 'Loopin',
                        applicationVersion: _version,
                        applicationIcon: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Image.asset('assets/loopin.png', width: 48, height: 48),
                        ),
                      ),
                    ),
                    const Divider(height: 1, color: AppColors.divider),
                    ListTile(
                      leading: const Icon(Icons.code_outlined),
                      title: const Text('Source code'),
                      subtitle: const Text(_repository),
                      trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                      onTap: () => _showRepository(context),
                    ),
                    const Divider(height: 1, color: AppColors.divider),
                    ListTile(
                      leading: const Icon(Icons.shield_outlined),
                      title: const Text('Privacy & data'),
                      subtitle: const Text('How Loopin uses account and listening data'),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => _showPrivacy(context),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              _sectionTitle('Explore features'),
              const FeaturesEntryCard(),
              const SizedBox(height: 24),
              _sectionTitle('Made with care'),
              _panel(
                child: const Padding(
                  padding: EdgeInsets.all(16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.favorite_rounded, color: AppColors.accent, size: 20),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Designed and developed independently. Thank you for listening and helping Loopin get better.',
                          style: TextStyle(color: AppColors.muted, height: 1.5),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 28),
              const Center(
                child: Text(
                  'LOOPIN  •  KEEP THE MUSIC GOING',
                  style: TextStyle(
                    color: Colors.white30,
                    fontSize: 10,
                    letterSpacing: 1.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _sectionTitle(String title) => Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 10),
        child: Text(
          title,
          style: const TextStyle(fontSize: 14, color: AppColors.muted, fontWeight: FontWeight.w700),
        ),
      );

  static Widget _panel({required Widget child}) => Material(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: child,
      );

  void _showRepository(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Loopin source code'),
        content: const SelectableText('https://$_repository'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        ],
      ),
    );
  }

  void _showPrivacy(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Privacy & data'),
        content: const SingleChildScrollView(
          child: Text(
            'When you sign in, Loopin uses account information to provide account features such as syncing favorites and listening activity. Playback and app preferences may also be processed to provide the features you use.\n\nYou can use the app without signing in, though account-based sync features will not be available. This screen is an in-app overview, not a replacement for a published privacy policy.',
            style: TextStyle(height: 1.5),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        ],
      ),
    );
  }
}
