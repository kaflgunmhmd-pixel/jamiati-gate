import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AffairsScreen extends StatefulWidget {
  const AffairsScreen({super.key});
  @override
  State<AffairsScreen> createState() => _AffairsScreenState();
}

class _AffairsScreenState extends State<AffairsScreen> {
  final email = TextEditingController();
  final password = TextEditingController();
  Map<String, dynamic>? data;

  SupabaseClient get db => Supabase.instance.client;

  void say(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  Future<void> load([String? action, String? id]) async {
    try {
      final result =
          await db.rpc('affairs', params: {'p_action': action, 'p_id': id});
      if (mounted) setState(() => data = Map<String, dynamic>.from(result));
    } catch (e) {
      if (mounted) say('خطأ: $e');
    }
  }

  Future<void> login() async {
    try {
      await db.auth.signInWithPassword(
          email: email.text.trim(), password: password.text);
      await load();
    } catch (e) {
      say('فشل الدخول: $e');
    }
  }

  Future<void> logout() async {
    await db.auth.signOut();
    setState(() => data = null);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الشؤون العلمية'), actions: [
        IconButton(icon: const Icon(Icons.refresh), onPressed: load),
        IconButton(icon: const Icon(Icons.logout), onPressed: logout),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (data == null) ...[
          TextField(
              controller: email,
              decoration: const InputDecoration(labelText: 'البريد')),
          TextField(
              controller: password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'كلمة المرور')),
          const SizedBox(height: 16),
          FilledButton(onPressed: login, child: const Text('دخول')),
        ] else ...[
          const Text('طلاب ينتظرون الاعتماد',
              style: TextStyle(fontSize: 18)),
          for (final c in data!['cards'])
            ListTile(
              title: Text(c['name']),
              subtitle: Text(c['no']),
              trailing: FilledButton(
                  onPressed: () => load('card', c['no']),
                  child: const Text('اعتماد')),
            ),
          const Divider(),
          const Text('الحضور والمخالفات', style: TextStyle(fontSize: 18)),
          for (final l in data!['logs'])
            ListTile(
              title: Text('${l['name']} — ${l['kind']}'),
              subtitle: Text('${l['time']}  ${l['status'] ?? ''}'),
              trailing: l['kind'] == 'دخول' || l['status'] != null
                  ? null
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                          icon: const Icon(Icons.check, color: Colors.green),
                          onPressed: () => load('معتمدة', '${l['id']}')),
                      IconButton(
                          icon: const Icon(Icons.close, color: Colors.red),
                          onPressed: () => load('مرفوضة', '${l['id']}')),
                    ]),
            ),
        ],
      ]),
    );
  }
}
