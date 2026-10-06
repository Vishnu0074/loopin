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

  @override Widget build(BuildContext context) {
    if (loading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    final bands = s.equalizerBands.isEmpty
        ? <String, double>{'60': 0, '230': 0, '910': 0, '3600': 0, '14000': 0}
        : s.equalizerBands;

    final eqWidgets = <Widget>[];
    if (s.equalizerEnabled) {
      for (final entry in bands.entries) {
        eqWidgets.add(Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(entry.key + ' Hz'),
            Text(entry.value.toStringAsFixed(1) + ' dB'),
          ]),
          Slider(
            min: -12, max: 12, value: entry.value.clamp(-12, 12).toDouble(),
            onChanged: (v) => setState(() => s = s.copyWith(equalizerBands: {...bands, entry.key: v})),
            onChangeEnd: (v) => _save(s.copyWith(equalizerBands: {...bands, entry.key: v})),
          ),
        ]));
      }
    }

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
            title: Text(q == 'auto' ? 'Automatic' : q + ' kbps'),
          )).toList())),
          const SizedBox(height: 24),
          const Text('BALANCE', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white54)),
          Row(children: [
            const Text('L'),
            Expanded(child: Slider(
              min: -1, max: 1, value: s.balance.clamp(-1, 1).toDouble(),
              onChanged: (v) => setState(() => s = s.copyWith(balance: v)),
              onChangeEnd: (v) => _save(s.copyWith(balance: v)),
            )),
            const Text('R'),
          ]),
          Center(child: Text(s.balance.abs() < .05 ? 'Center' : s.balance < 0 ? 'Left ' + (-s.balance * 100).round().toString() + '%' : 'Right ' + (s.balance * 100).round().toString() + '%')),
          const SizedBox(height: 12),
          SwitchListTile(
            value: s.mono, onChanged: (v) => _save(s.copyWith(mono: v)),
            title: const Text('Mono'), subtitle: const Text('Force a mono-style output where supported'),
          ),
          SwitchListTile(
            value: s.equalizerEnabled, onChanged: (v) => _save(s.copyWith(equalizerEnabled: v)),
            title: const Text('Equalizer'),
          ),
          ...eqWidgets,
        ],
      ),
    );
  }
}