import 'package:flutter/material.dart';
import '../services/auth_service.dart';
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
  static const _languages = ['Malayalam','English','Hindi','Tamil','Telugu','Kannada','Bengali','Punjabi','Marathi','Gujarati','Urdu','Arabic'];
  final _artistController = TextEditingController();
  final Set<String> _selectedLanguages = {};
  final List<String> _artists = [];
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    try {
      final data = await _api.get('/auth/preferences/');
      if (!mounted) return;
      setState(() {
        _selectedLanguages.addAll((data['preferred_languages'] as List? ?? []).map((e) => e.toString()));
        _artists.addAll((data['preferred_artists'] as List? ?? []).map((e) => e.toString()));
        _loading = false;
      });
    } catch (_) { if (mounted) setState(() => _loading = false); }
  }

  Future<void> _save() async {
    if (_selectedLanguages.length < 3) {
      LoopinSnackBar.show(context, 'Select at least three languages.', type: LoopinSnackBarType.error);
      return;
    }
    setState(() => _saving = true);
    try {
      await _api.patch('/auth/preferences/', {
        'preferred_languages': _languages.where(_selectedLanguages.contains).toList(),
        'preferred_artists': _artists,
      });
      if (!mounted) return;
      LoopinSnackBar.show(context, 'Your music preferences are saved.');
      if (widget.onboarding) Navigator.of(context).pushNamedAndRemoveUntil('/', (_) => false);
      else Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) LoopinSnackBar.show(context, error.toString(), type: LoopinSnackBarType.error);
    } finally { if (mounted) setState(() => _saving = false); }
  }

  @override
  void dispose() { _artistController.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Music preferences')),
    body: _loading ? const Center(child: CircularProgressIndicator()) : ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('Your languages, your Loopin', style: AppFonts.display(fontSize: 28, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text('Choose at least three languages. Your first selection gets the highest recommendation priority.', style: TextStyle(color: AppColors.muted)),
        const SizedBox(height: 20),
        Wrap(spacing: 8, runSpacing: 8, children: _languages.map((language) => FilterChip(
          label: Text(language), selected: _selectedLanguages.contains(language),
          onSelected: (selected) => setState(() { selected ? _selectedLanguages.add(language) : _selectedLanguages.remove(language); }),
        )).toList()),
        const SizedBox(height: 28),
        Text('Favourite artists (optional)', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: TextField(controller: _artistController, decoration: const InputDecoration(hintText: 'Add an artist'))),
          IconButton(onPressed: () { final value = _artistController.text.trim(); if (value.isNotEmpty && !_artists.contains(value)) setState(() { _artists.add(value); _artistController.clear(); }); }, icon: const Icon(Icons.add_circle_outline)),
        ]),
        Wrap(spacing: 8, children: _artists.map((artist) => InputChip(label: Text(artist), onDeleted: () => setState(() => _artists.remove(artist)))).toList()),
        const SizedBox(height: 32),
        FilledButton(onPressed: _saving ? null : _save, child: _saving ? const CircularProgressIndicator() : const Text('Save preferences')),
      ],
    ),
  );
}
