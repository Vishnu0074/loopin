import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../theme/app_palette.dart';
import '../theme/app_theme.dart';
import '../widgets/loopin_snackbar.dart';

class MusicPreferencesPage extends StatefulWidget {
  final bool onboarding;

  const MusicPreferencesPage({super.key, this.onboarding = false});

  @override
  State<MusicPreferencesPage> createState() => _MusicPreferencesPageState();
}

class _MusicPreferencesPageState extends State<MusicPreferencesPage> {
  final _api = AuthService();
  static const _languages = [
    'Malayalam',
    'English',
    'Hindi',
    'Tamil',
    'Telugu',
    'Kannada',
    'Bengali',
    'Punjabi',
    'Marathi',
    'Gujarati',
    'Urdu',
    'Arabic',
  ];

  final _artistController = TextEditingController();
  // LinkedHashSet preserves selection order: the first language has the
  // strongest influence on recommendations.
  final Set<String> _selectedLanguages = <String>{};
  final List<String> _artists = [];
  bool _loading = true;
  bool _saving = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      final data = await _api.get('/auth/preferences/');
      if (!mounted) return;
      setState(() {
        _selectedLanguages
          ..clear()
          ..addAll(
            (data['preferred_languages'] as List? ?? [])
                .map((value) => value.toString())
                .where(_languages.contains),
          );
        _artists
          ..clear()
          ..addAll(
            (data['preferred_artists'] as List? ?? [])
                .map((value) => value.toString())
                .where((value) => value.trim().isNotEmpty)
                .take(30),
          );
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = error.toString();
      });
    }
  }

  void _toggleLanguage(String language) {
    setState(() {
      if (!_selectedLanguages.add(language)) {
        _selectedLanguages.remove(language);
      }
    });
  }

  void _addArtist() {
    final value = _artistController.text.trim();
    if (value.isEmpty) return;
    if (_artists.any((artist) => artist.toLowerCase() == value.toLowerCase())) {
      _artistController.clear();
      return;
    }
    if (_artists.length >= 30) {
      LoopinSnackBar.show(
        context,
        'You can add up to 30 artists.',
        type: LoopinSnackBarType.error,
      );
      return;
    }
    setState(() {
      _artists.add(value);
      _artistController.clear();
    });
  }

  Future<void> _save() async {
    if (_selectedLanguages.length < 3) {
      LoopinSnackBar.show(
        context,
        'Choose at least three languages to continue.',
        type: LoopinSnackBarType.error,
      );
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      await _api.patch('/auth/preferences/', {
        'preferred_languages': _selectedLanguages.toList(),
        'preferred_artists': _artists,
      });
      if (!mounted) return;
      LoopinSnackBar.show(context, 'Your music taste is up to date.');
      if (widget.onboarding) {
        Navigator.of(context).pushNamedAndRemoveUntil('/', (_) => false);
      } else {
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      if (mounted) {
        LoopinSnackBar.show(
          context,
          error.toString(),
          type: LoopinSnackBarType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _artistController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.onboarding ? 'Set your taste' : 'Music preferences'),
        actions: [
          if (!widget.onboarding)
            IconButton(
              tooltip: 'Refresh preferences',
              onPressed: _loading || _saving ? null : _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 720;
                return ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    wide ? 32 : 20,
                    8,
                    wide ? 32 : 20,
                    28,
                  ),
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 760),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _hero(palette),
                            if (_loadError != null) ...[
                              const SizedBox(height: 14),
                              _loadWarning(palette),
                            ],
                            const SizedBox(height: 28),
                            _sectionHeading(
                              '01',
                              'Your languages',
                              'Pick at least three. We’ll use your order to shape your mix.',
                              palette,
                            ),
                            const SizedBox(height: 14),
                            _languageCard(palette, wide),
                            const SizedBox(height: 28),
                            _sectionHeading(
                              '02',
                              'Artists you love',
                              'Optional. Add the artists you want to hear more often.',
                              palette,
                            ),
                            const SizedBox(height: 14),
                            _artistCard(palette),
                            const SizedBox(height: 18),
                            _privacyNote(palette),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
      bottomNavigationBar: _loading
          ? null
          : SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
                decoration: BoxDecoration(
                  color: palette.background,
                  border: Border(top: BorderSide(color: palette.divider)),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: FilledButton(
                        onPressed: _saving ? null : _loadError != null ? _load : _save,
                        style: FilledButton.styleFrom(
                          backgroundColor: palette.accent,
                          foregroundColor:
                              Theme.of(context).colorScheme.onPrimary,
                          disabledBackgroundColor:
                              palette.accent.withValues(alpha: 0.45),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(17),
                          ),
                        ),
                        child: _saving
                            ? const SizedBox(
                                width: 21,
                                height: 21,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Theme.of(context).colorScheme.onPrimary,
                                ),
                              )
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    _loadError != null
                                        ? 'Retry loading preferences'
                                        : widget.onboarding
                                            ? 'Build my listening mix'
                                            : 'Save preferences',
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(width: 9),
                                  const Icon(Icons.arrow_forward_rounded,
                                      size: 19),
                                ],
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  Widget _hero(AppPalette palette) {
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [palette.cardGradientStart, palette.cardGradientEnd],
        ),
        border: Border.all(color: palette.divider),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -8,
            top: -18,
            child: Icon(
              Icons.graphic_eq_rounded,
              size: 112,
              color: palette.accent.withValues(alpha: 0.10),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: palette.accent.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Text(
                  widget.onboarding ? 'A BETTER MIX STARTS HERE' : 'MADE FOR YOUR TASTE',
                  style: TextStyle(
                    color: palette.accent,
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.35,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                widget.onboarding
                    ? 'Make Loopin\nsound like you.'
                    : 'Fine-tune your\nLoopin sound.',
                style: AppFonts.display(
                  fontSize: 38,
                  fontWeight: FontWeight.w700,
                  color: palette.text,
                  height: 1.02,
                ),
              ),
              const SizedBox(height: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 470),
                child: Text(
                  'A few choices help us find more of the music you actually want to hear.',
                  style: TextStyle(
                    color: palette.muted,
                    fontSize: 13,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sectionHeading(
    String number,
    String title,
    String subtitle,
    AppPalette palette,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: palette.accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Text(
            number,
            style: TextStyle(
              color: palette.accent,
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: palette.text,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                style: TextStyle(
                  color: palette.muted,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _languageCard(AppPalette palette, bool wide) {
    final selected = _selectedLanguages.toList();
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: _cardDecoration(palette),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Choose your languages',
                  style: TextStyle(
                    color: palette.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                '${selected.length} / 3 min.',
                style: TextStyle(
                  color: selected.length >= 3 ? palette.accent : palette.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          Wrap(
            spacing: 8,
            runSpacing: 9,
            children: _languages.map((language) {
              final index = selected.indexOf(language);
              final isSelected = index >= 0;
              return FilterChip(
                showCheckmark: false,
                selected: isSelected,
                onSelected: (_) => _toggleLanguage(language),
                avatar: isSelected
                    ? CircleAvatar(
                        radius: 10,
                        backgroundColor: palette.accent,
                        child: Text(
                          '${index + 1}',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onPrimary,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      )
                    : null,
                label: Text(language),
                labelStyle: TextStyle(
                  color: isSelected ? palette.accent : palette.text,
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                ),
                backgroundColor: palette.surfaceElevated,
                selectedColor: palette.accent.withValues(alpha: 0.13),
                side: BorderSide(
                  color: isSelected
                      ? palette.accent.withValues(alpha: 0.65)
                      : palette.divider,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
                padding:
                    const EdgeInsets.symmetric(horizontal: 5, vertical: 8),
              );
            }).toList(),
          ),
          if (selected.isNotEmpty) ...[
            const SizedBox(height: 15),
            Divider(height: 1, color: palette.divider),
            const SizedBox(height: 12),
            Text(
              'YOUR PRIORITY ORDER',
              style: TextStyle(
                color: palette.muted,
                fontSize: 9,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.25,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (var i = 0; i < selected.length; i++)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                    decoration: BoxDecoration(
                      color: palette.surfaceElevated,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${i + 1}',
                          style: TextStyle(
                            color: palette.accent,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          selected[i],
                          style: TextStyle(
                            color: palette.text,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 7),
            Text(
              'Tap a selected language to remove it. Add them in the order you prefer.',
              style: TextStyle(color: palette.muted, fontSize: 10),
            ),
          ],
        ],
      ),
    );
  }

  Widget _artistCard(AppPalette palette) {
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: _cardDecoration(palette),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Add favourite artists',
            style: TextStyle(
              color: palette.text,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 11),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _artistController,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _addArtist(),
                  decoration: InputDecoration(
                    hintText: 'Add an artist name',
                    prefixIcon: Icon(Icons.person_search_rounded,
                        color: palette.muted, size: 20),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    filled: true,
                    fillColor: palette.surfaceElevated,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: palette.divider),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: palette.accent),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 9),
              SizedBox(
                height: 50,
                width: 50,
                child: FilledButton(
                  onPressed: _addArtist,
                  style: FilledButton.styleFrom(
                    padding: EdgeInsets.zero,
                    backgroundColor: palette.accent,
                    foregroundColor: Theme.of(context).colorScheme.onPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Icon(Icons.add_rounded),
                ),
              ),
            ],
          ),
          if (_artists.isNotEmpty) ...[
            const SizedBox(height: 15),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _artists.map((artist) {
                return InputChip(
                  label: Text(artist),
                  onDeleted: () => setState(() => _artists.remove(artist)),
                  deleteIconColor: palette.muted,
                  labelStyle: TextStyle(
                    color: palette.text,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  backgroundColor: palette.accent.withValues(alpha: 0.10),
                  side: BorderSide(
                    color: palette.accent.withValues(alpha: 0.22),
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                );
              }).toList(),
            ),
          ] else ...[
            const SizedBox(height: 12),
            Text(
              'No artists added yet',
              style: TextStyle(color: palette.muted, fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }

  Widget _loadWarning(AppPalette palette) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: palette.divider),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded, color: palette.muted, size: 19),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Could not load saved preferences. You can still choose them again.',
              style: TextStyle(color: palette.muted, fontSize: 11),
            ),
          ),
          TextButton(onPressed: _load, child: const Text('Retry')),
        ],
      ),
    );
  }

  Widget _privacyNote(AppPalette palette) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.auto_awesome_rounded, color: palette.accent, size: 16),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            'Your choices guide recommendations. You can change them any time.',
            style: TextStyle(
              color: palette.muted,
              fontSize: 11,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }

  BoxDecoration _cardDecoration(AppPalette palette) => BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: palette.divider),
      );
}
