import 'package:flutter/material.dart';
import '../models/audio_settings.dart';
import '../services/audio_settings_service.dart';
import '../services/audio_service.dart';

class AudioSettingsPage extends StatefulWidget {
  const AudioSettingsPage({super.key});
  @override State<AudioSettingsPage> createState() => _AudioSettingsPageState();
}

class _AudioSettingsPageState extends State<AudioSettingsPage> {
  AudioSettings s = const AudioSettings();
  bool loading = true;
  final _svc = AudioSettingsService();

  static const _defaultBands = {'60': 0.0, '230': 0.0, '910': 0.0, '3600': 0.0, '14000': 0.0};
  
  static const Map<String, ({String description, Map<String, double> bands})> _presets = {
    'Flat': (
      description: 'Studio flat response with no colorization',
      bands: _defaultBands,
    ),
    'Lo-fi Glow': (
      description: 'Soft, warm, slightly dark with rolled-off highs',
      bands: {'60': 2.5, '230': 4.5, '910': 0.5, '3600': -2.5, '14000': -5.0},
    ),
    'Bass Mood': (
      description: 'Deeper low end and enhanced sub-bass presence',
      bands: {'60': 7.0, '230': 4.5, '910': 0.0, '3600': -1.0, '14000': 1.5},
    ),
    'Night Drive': (
      description: 'Punchy bass + brighter highs for immersive drive sessions',
      bands: {'60': 5.5, '230': 3.0, '910': -1.5, '3600': 2.5, '14000': 4.5},
    ),
    'Dream Haze': (
      description: 'Atmospheric, soft mids and airy shimmer',
      bands: {'60': 2.0, '230': 2.5, '910': -2.5, '3600': 2.0, '14000': 5.5},
    ),
    'Vocal Air': (
      description: 'Clearer vocals and extended high-end clarity',
      bands: {'60': -3.0, '230': -1.5, '910': 3.5, '3600': 5.5, '14000': 4.0},
    ),
    'Deep Focus': (
      description: 'Balanced, non-fatiguing sound for long listening',
      bands: {'60': 2.5, '230': 1.5, '910': 1.0, '3600': -1.0, '14000': -3.0},
    ),
    'Cinematic Pulse': (
      description: 'Powerful low end + spacious air and dynamic scale',
      bands: {'60': 6.5, '230': 2.0, '910': -2.5, '3600': 2.5, '14000': 4.5},
    ),
    'Acoustic Glow': (
      description: 'Presence, string detail, and natural vocal warmth',
      bands: {'60': -1.0, '230': 1.0, '910': 3.0, '3600': 4.5, '14000': 3.5},
    ),
  };

  @override void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    final v = await _svc.load();
    if (mounted) setState(() { s = v; loading = false; });
  }

  Future<void> _save(AudioSettings v) async {
    setState(() => s = v);
    await _svc.save(v);
    await GlobalAudioService().applyAudioSettings(v);
  }

  String _activePreset(Map<String, double> bands) {
    for (final entry in _presets.entries) {
      if (_sameBands(entry.value.bands, bands)) return entry.key;
    }
    return 'Custom';
  }

  String _formatFreq(String freqKey) {
    final hz = double.tryParse(freqKey);
    if (hz == null) return freqKey;
    if (hz >= 1000) {
      final khz = hz / 1000.0;
      final khzStr = khz % 1 == 0 ? khz.toInt().toString() : khz.toStringAsFixed(1);
      return '$khzStr kHz';
    }
    return '${hz.toInt()} Hz';
  }

  bool _sameBands(Map<String, double> a, Map<String, double> b) {
    for (final key in _defaultBands.keys) {
      if (((a[key] ?? 0) - (b[key] ?? 0)).abs() > .05) return false;
    }
    return true;
  }

  @override Widget build(BuildContext context) {
    if (loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final bands = s.equalizerBands.isEmpty ? _defaultBands : s.equalizerBands;
    final preset = _activePreset(bands);
    final activePresetData = _presets[preset];

    return Scaffold(
      appBar: AppBar(title: const Text('Audio')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          const Text('QUALITY', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white54)),
          const SizedBox(height: 8),
          Card(child: Column(children: ['auto', '96', '160', '320'].map((q) => RadioListTile<String>(
            value: q, groupValue: s.quality,
            onChanged: (v) { if (v != null) _save(s.copyWith(quality: v)); },
            title: Text(q == 'auto' ? 'Automatic' : '$q kbps'),
          )).toList())),
          const SizedBox(height: 24),
          const Text('STEREO BALANCE', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white54)),
          const SizedBox(height: 4),
          Row(children: [
            const Text('L', style: TextStyle(fontWeight: FontWeight.w800)),
            Expanded(child: Slider(
              min: -1, max: 1, value: s.balance.clamp(-1, 1).toDouble(),
              onChanged: (v) => setState(() => s = s.copyWith(balance: v)),
              onChangeEnd: (v) => _save(s.copyWith(balance: v)),
            )),
            const Text('R', style: TextStyle(fontWeight: FontWeight.w800)),
          ]),
          Center(
            child: Text(
              s.balance.abs() < .05
                  ? 'Center'
                  : s.balance < 0
                      ? 'Left ${(-s.balance * 100).round()}%'
                      : 'Right ${(s.balance * 100).round()}%',
            ),
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            value: s.mono, onChanged: (v) => _save(s.copyWith(mono: v)),
            title: const Text('Mono'), subtitle: const Text('Force a mono-style output where supported'),
          ),
          const SizedBox(height: 18),
          Row(children: [
            const Expanded(child: Text('EQ MOODS', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white54))),
            Text(preset, style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.white70)),
          ]),
          if (activePresetData != null) ...[
            const SizedBox(height: 4),
            Text(activePresetData.description, style: const TextStyle(fontSize: 12, color: Colors.white38)),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8, runSpacing: 8,
            children: _presets.keys.map((name) => ChoiceChip(
              label: Text(name), selected: preset == name,
              onSelected: (_) => _save(s.copyWith(equalizerEnabled: true, equalizerBands: Map<String, double>.from(_presets[name]!.bands))),
            )).toList(),
          ),
          const SizedBox(height: 14),
          SwitchListTile(
            value: s.equalizerEnabled,
            onChanged: (v) => _save(s.copyWith(equalizerEnabled: v)),
            title: const Text('Equalizer'),
            subtitle: const Text('Apply the selected mood to the active playback session'),
          ),
          if (s.equalizerEnabled)
            ...bands.entries.map((entry) => Column(children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text(_formatFreq(entry.key)),
                Text('${entry.value > 0 ? "+" : ""}${entry.value.toStringAsFixed(1)} dB'),
              ]),
              Slider(
                min: -12, max: 12, value: entry.value.clamp(-12, 12).toDouble(),
                onChanged: (v) => setState(() => s = s.copyWith(equalizerBands: {...bands, entry.key: v})),
                onChangeEnd: (v) => _save(s.copyWith(equalizerBands: {...bands, entry.key: v})),
              ),
            ])),
          const SizedBox(height: 8),
          const Text('Tip: Lo-fi Glow and Dream Haze are intentionally softer and darker; Bass Mood and Cinematic Pulse add more weight.', style: TextStyle(color: Colors.white38, height: 1.4)),
        ],
      ),
    );
  }
}
