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
  List<Map<String, dynamic>> transfers = [];

  SupabaseClient get db => Supabase.instance.client;

  void say(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  Future<void> loadTransfers() async {
    try {
      final r = await db.rpc('list_transfer_requests');
      final list = (r as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      if (mounted) setState(() => transfers = list);
    } catch (_) {
      // دالة النقل غير منشورة بعد: يبقى القسم فارغاً دون كسر الشاشة
    }
  }

  Future<void> load([String? action, String? id]) async {
    try {
      final result =
          await db.rpc('affairs', params: {'p_action': action, 'p_id': id});
      if (mounted) setState(() => data = Map<String, dynamic>.from(result));
      await loadTransfers();
    } catch (e) {
      if (mounted) say('خطأ: $e');
    }
  }

  Future<void> decide(int id, bool approve) async {
    try {
      final res = await db.rpc(approve ? 'approve_transfer' : 'reject_transfer',
          params: {'p_id': id});
      say(res == 'approved'
          ? 'تم نقل البطاقة إلى الهاتف الجديد'
          : res == 'rejected'
              ? 'تم رفض الطلب'
              : 'تعذّر التنفيذ: $res');
      await loadTransfers();
    } catch (e) {
      say('خطأ: $e');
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
    setState(() {
      data = null;
      transfers = [];
    });
  }

  Future<void> showCard(dynamic c) async {
    String? url;
    String? face;
    if (c['photo'] != null) {
      url = await db.storage.from('cards').createSignedUrl(c['photo'], 300);
    }
    if (c['selfie'] != null) {
      face = await db.storage.from('cards').createSignedUrl(c['selfie'], 300);
    }
    if (!mounted) return;
    showDialog(
        context: context,
        builder: (_) => AlertDialog(
              title: Text(c['name']),
              content: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('صورة البطاقة'),
                  url == null ? const Text('لا توجد') : Image.network(url),
                  const SizedBox(height: 12),
                  const Text('الصورة الشخصية (سيلفي)'),
                  face == null ? const Text('لا توجد') : Image.network(face),
                ]),
              ),
            ));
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
              onTap: () => showCard(c),
              title: Text(c['name']),
              subtitle: Text('${c['no']}  •  ${c['dept'] ?? ''}'),
              trailing: FilledButton(
                  onPressed: () => load('card', c['no']),
                  child: const Text('اعتماد')),
            ),
          const Divider(),
          Text('طلبات نقل البطاقة (${transfers.length})',
              style: const TextStyle(fontSize: 18)),
          if (transfers.isEmpty)
            const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('لا توجد طلبات')),
          for (final t in transfers)
            ListTile(
              onTap: () => showCard({
                'name': t['full_name'] ?? t['university_no'],
                'photo': t['photo_path'],
                'selfie': t['selfie_path'],
              }),
              title: Text('${t['full_name'] ?? ''}'),
              subtitle: Text('${t['university_no']}  •  ${t['department'] ?? ''}'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                    icon: const Icon(Icons.check, color: Colors.green),
                    onPressed: () => decide(t['id'] as int, true)),
                IconButton(
                    icon: const Icon(Icons.close, color: Colors.red),
                    onPressed: () => decide(t['id'] as int, false)),
              ]),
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
