import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../services/external_link_service.dart';
import '../theme/app_palette.dart';
import '../theme/app_theme.dart';
import '../widgets/animated_morphing_eq.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  static const _fallbackVersion = '1.0.4+5';
  static final Future<String> _versionFuture = _loadAppVersion();
  static const _repositoryUrl = 'https://github.com/Vishnu0074/loopin';
  static const _githubUrl = 'https://github.com/Vishnu0074';

  static Future<String> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final version = info.version.trim();
      final build = info.buildNumber.trim();
      if (version.isEmpty) return _fallbackVersion;
      return build.isNotEmpty ? '$version+$build' : version;
    } catch (_) {
      return _fallbackVersion;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return Scaffold(
      appBar: AppBar(title: const Text('About Loopin')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 42),
            children: [
              _buildHero(palette),
              const SizedBox(height: 28),
              _sectionTitle(palette, 'THE STORY OF LOOPIN'),
              _buildStoryCard(palette),
              const SizedBox(height: 26),
              _sectionTitle(palette, 'CREATOR'),
              _buildCreatorCard(context, palette),
              const SizedBox(height: 26),
              _sectionTitle(palette, 'CONTRIBUTORS'),
              _buildContributorCard(context, palette),
              const SizedBox(height: 26),
              _sectionTitle(palette, 'EXPLORE'),
              _panel(
                palette,
                child: Column(
                  children: [
                    ListTile(
                      leading: Icon(Icons.code_rounded, color: palette.text),
                      title: const Text('Open-source notices'),
                      subtitle: Text(
                        'Third-party packages and licences',
                        style: TextStyle(color: palette.muted, fontSize: 12),
                      ),
                      trailing: Icon(
                        Icons.chevron_right_rounded,
                        color: palette.muted,
                      ),
                      onTap: () async {
                        final version = await _versionFuture;
                        if (!context.mounted) return;
                        showLicensePage(
                          context: context,
                          applicationName: 'Loopin',
                          applicationVersion: version,
                          applicationIcon: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Image.asset(
                              'assets/loopin.png',
                              width: 48,
                              height: 48,
                            ),
                          ),
                        );
                      },
                    ),
                    Divider(height: 1, color: palette.divider),
                    ListTile(
                      leading: Icon(Icons.code_outlined, color: palette.text),
                      title: const Text('Source code'),
                      subtitle: Text(
                        'github.com/Vishnu0074/loopin',
                        style: TextStyle(color: palette.muted, fontSize: 12),
                      ),
                      trailing: Icon(
                        Icons.open_in_new_rounded,
                        size: 18,
                        color: palette.muted,
                      ),
                      onTap: () =>
                          ExternalLinkService.open(context, _repositoryUrl),
                    ),
                    Divider(height: 1, color: palette.divider),
                    ListTile(
                      leading: Icon(Icons.shield_outlined, color: palette.text),
                      title: const Text('Privacy & data'),
                      subtitle: Text(
                        'How Loopin uses account and listening data',
                        style: TextStyle(color: palette.muted, fontSize: 12),
                      ),
                      trailing: Icon(
                        Icons.chevron_right_rounded,
                        color: palette.muted,
                      ),
                      onTap: () => _showPrivacy(context),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 32),
              Center(
                child: Text(
                  'LOOPIN  •  HIGH ON MUSIC ♬ˎˊ˗',
                  style: TextStyle(
                    color: palette.muted.withValues(alpha: 0.55),
                    fontSize: 10.5,
                    letterSpacing: 1.8,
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

  Widget _buildHero(AppPalette palette) {
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [palette.cardGradientStart, palette.cardGradientEnd],
        ),
        border: Border.all(color: palette.divider),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 5,
                height: 48,
                decoration: BoxDecoration(
                  color: palette.accent,
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'NOW PLAYING YOUR STORY',
                      style: TextStyle(
                        color: palette.accent,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.6,
                      ),
                    ),
                    Text(
                      'Made for the love of music.',
                      style: TextStyle(color: palette.muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              AnimatedMorphingEq(size: 27, color: palette.accent),
            ],
          ),
          const SizedBox(height: 22),
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: palette.divider),
            ),
            padding: const EdgeInsets.all(14),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Image.asset(
                'assets/loopin.png',
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) =>
                    AnimatedMorphingEq(size: 48, color: palette.accent),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Loopin',
            style: AppFonts.display(
              fontSize: 42,
              fontWeight: FontWeight.w700,
              color: palette.text,
              height: 1.0,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'High on Music ♬ˎˊ˗',
            style: TextStyle(
              color: palette.accent,
              fontSize: 13,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.4,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: palette.surfaceElevated,
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: palette.divider),
            ),
            child: FutureBuilder<String>(
              future: _versionFuture,
              initialData: _fallbackVersion,
              builder: (context, snapshot) => Text(
                'Version ${snapshot.data ?? _fallbackVersion}',
                style: TextStyle(color: palette.muted, fontSize: 11.5),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStoryCard(AppPalette palette) {
    return _panel(
      palette,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.auto_awesome_rounded,
                  color: palette.accent,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Text(
                  'A late-night hobby',
                  style: TextStyle(
                    color: palette.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              'Born after midnight as a quiet hobby —\n'
              'a developer chasing clean code, digging through hidden sources,\n'
              'and weaving streams, lyrics, and shared rooms from scratch,\n'
              'simply for the joy of building and never stopping.',
              style: TextStyle(
                color: palette.text.withValues(alpha: 0.9),
                fontSize: 13.5,
                height: 1.65,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'No shortcuts, no noise — just curiosity, late-night commits, and a love for keeping the music going.',
              style: TextStyle(
                color: palette.muted,
                fontSize: 13,
                height: 1.55,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCreatorCard(BuildContext context, AppPalette palette) {
    return _panel(
      palette,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: palette.accent.withValues(alpha: 0.14),
                  ),
                  child: Icon(
                    Icons.person_rounded,
                    color: palette.accent,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Vishnu',
                        style: TextStyle(
                          color: palette.text,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Creator & Independent Developer',
                        style: TextStyle(color: palette.muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: palette.divider),
          ListTile(
            leading: Icon(Icons.code_rounded, color: palette.accent),
            title: const Text('GitHub profile'),
            subtitle: Text(
              'github.com/Vishnu0074',
              style: TextStyle(
                color: palette.muted,
                fontSize: 12,
                decoration: TextDecoration.underline,
                decorationColor: palette.muted.withValues(alpha: 0.5),
              ),
            ),
            trailing: Icon(
              Icons.open_in_new_rounded,
              size: 18,
              color: palette.muted,
            ),
            onTap: () => ExternalLinkService.open(context, _githubUrl),
          ),
        ],
      ),
    );
  }

  Widget _buildContributorCard(BuildContext context, AppPalette palette) {
    return _panel(
      palette,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(13),
                color: palette.accent.withValues(alpha: 0.14),
              ),
              child: Icon(
                Icons.extension_rounded,
                color: palette.accent,
                size: 20,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Rao Thomas',
                    style: TextStyle(
                      color: palette.text,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Contributor · VS Code Extension',
                    style: TextStyle(
                      color: palette.accent,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Contributed the VS Code extension integration for Loopin, bringing playback and control right into the editor.',
                    style: TextStyle(
                      color: palette.muted,
                      fontSize: 12.5,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 10),
                  InkWell(
                    onTap: () => ExternalLinkService.open(
                      context,
                      'https://github.com/BingVader',
                    ),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.code_rounded,
                            color: palette.accent,
                            size: 16,
                          ),
                          const SizedBox(width: 7),
                          Text(
                            'github.com/BingVader',
                            style: TextStyle(
                              color: palette.accent,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Icon(
                            Icons.open_in_new_rounded,
                            color: palette.muted,
                            size: 13,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _sectionTitle(AppPalette palette, String title) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 10),
    child: Text(
      title,
      style: TextStyle(
        fontSize: 11,
        letterSpacing: 1.4,
        color: palette.muted,
        fontWeight: FontWeight.w800,
      ),
    ),
  );

  static Widget _panel(AppPalette palette, {required Widget child}) => Material(
    color: palette.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: BorderSide(color: palette.divider),
    ),
    clipBehavior: Clip.antiAlias,
    child: child,
  );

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
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}
