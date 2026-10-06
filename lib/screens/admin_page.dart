import 'package:flutter/material.dart';
import '../services/auth_service.dart';

class AdminPage extends StatefulWidget {
  const AdminPage({super.key});
  @override State<AdminPage> createState() => _AdminPageState();
}
class _AdminPageState extends State<AdminPage> {
  final _api = AuthService();
  List<Map<String, dynamic>> rows = [];
  List<Map<String, dynamic>> likes = [];
  bool loading = true;
  @override void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    try {
      final results = await Future.wait([_api.get('/catalog/admin/services/'), _api.get('/listening/admin/likes/')]);
      if (!mounted) return;
      setState(() {
        rows = List<Map<String, dynamic>>.from((results[0]['services'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e)));
        likes = List<Map<String, dynamic>>.from((results[1]['likes'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e)));
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => loading = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }
  Future<void> _toggle(Map<String, dynamic> row, bool value) async {
    try {
      await _api.patch('/catalog/admin/services/', {'key': row['key'], 'enabled': value});
      setState(() => row['enabled'] = value);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Loopin Admin')),
    body: loading ? const Center(child: CircularProgressIndicator()) : RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Service controls', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          const Text('Changes are applied server-side to every app instance.', style: TextStyle(color: Colors.white60)),
          const SizedBox(height: 20),
          ...rows.map((row) => Card(child: SwitchListTile(
            value: row['enabled'] == true, onChanged: (value) => _toggle(row, value),
            title: Text(row['label'] ?? row['key']),
            subtitle: Text((row['message'] ?? '').toString().isNotEmpty ? row['message'].toString() : row['key'].toString()),
          ))),
          const SizedBox(height: 30),
          Row(children: [
            const Expanded(child: Text('Liked songs', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700))),
            Text(likes.length.toString(), style: const TextStyle(color: Colors.white54)),
          ]),
          const SizedBox(height: 10),
          if (likes.isEmpty)
            const Card(child: ListTile(leading: Icon(Icons.favorite_border_rounded), title: Text('No likes recorded yet')))
          else
            ...likes.map((like) => Card(child: ListTile(
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(like['image_url']?.toString() ?? '', width: 48, height: 48, fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const SizedBox(width: 48, height: 48, child: ColoredBox(color: Color(0xff1c1c1c), child: Icon(Icons.music_note_rounded))),
              )),
              title: Text(like['title']?.toString() ?? 'Unknown song', maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text((like['artist']?.toString() ?? 'Unknown artist') + ' • ' + (like['email']?.toString() ?? 'Unknown user'), maxLines: 2, overflow: TextOverflow.ellipsis),
            ))),
        ],
      ),
    ),
  );
}
