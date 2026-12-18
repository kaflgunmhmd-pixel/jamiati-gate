import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class GuardScreen extends StatefulWidget {
  const GuardScreen({super.key});
  @override
  State<GuardScreen> createState() => _GuardScreenState();
}

class _GuardScreenState extends State<GuardScreen> {
  final email = TextEditingController();
  final password = TextEditingController();
  final number = TextEditingController();
  Map<String, dynamic>? student;
  String code = '';

  SupabaseClient get db => Supabase.instance.client;
  bool get loggedIn =>
      db.auth.currentUser != null && !db.auth.currentUser!.isAnonymous;

  void say(String text) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(text)));

  Future<void> login() async {
    try {
      await db.auth.signInWithPassword(
          email: email.text.trim(), password: password.text);
      setState(() {});
    } catch (e) {
      say('فشل الدخول: $e');
    }
  }

  Future<void> send(String value, [String? kind]) async {
    try {
      final data = await db
          .rpc('gate_action', params: {'p_code': value, 'p_kind': kind});
      final info = data == null ? null : Map<String, dynamic>.from(data);
      if (info != null && info['photo'] != null) {
        info['photo'] =
            await db.storage.from('cards').createSignedUrl(info['photo'], 300);
      }
      if (!mounted) return;
      setState(() {
        code = value;
        student = info;
      });
      if (data == null) {
        say('لا يوجد طالب معتمد بهذا الرمز');
      } else if (kind != null) {
        say('تم تسجيل: $kind');
      }
    } catch (e) {
      say('خطأ: $e');
    }
  }

  Future<void> confirmViolation(String kind) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('تأكيد المخالفة'),
        content: Text('تسجيل مخالفة «$kind» على ${student!['name']}؟'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('تأكيد وإرسال')),
        ],
      ),
    );
    if (ok == true) await send(code, kind);
  }

  Future<void> scan() async {
    var done = false;
    final value = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (page) => Scaffold(
          appBar: AppBar(title: const Text('امسح رمز الطالب')),
          body: MobileScanner(onDetect: (capture) {
            final raw = capture.barcodes.firstOrNull?.rawValue;
            if (done || raw == null) return;
            done = true;
            Navigator.pop(page, raw);
          }),
        ),
      ),
    );
    if (value != null) await send(value);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('البواب'), actions: [
        IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () async {
              await db.auth.signOut();
              setState(() => student = null);
            }),
      ]),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        if (!loggedIn) ...[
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
          FilledButton.icon(
              onPressed: scan,
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('مسح الرمز')),
          TextField(
              controller: number,
              decoration: InputDecoration(
                  labelText: 'أو اكتب الرقم الجامعي',
                  suffixIcon: IconButton(
                      icon: const Icon(Icons.search),
                      onPressed: () => send(number.text.trim())))),
          if (student != null) ...[
            const SizedBox(height: 20),
            if (student!['photo'] != null)
              Image.network(student!['photo'], height: 180),
            Text(student!['name'], style: const TextStyle(fontSize: 22)),
            Text('${student!['no']}  •  ${student!['department'] ?? ''}'),
            const SizedBox(height: 12),
            FilledButton(
                onPressed: () => send(code, 'دخول'),
                child: const Text('تسجيل دخول وحضور')),
            const SizedBox(height: 16),
            const Text('إبلاغ الشؤون العلمية عن مخالفة:'),
            Wrap(spacing: 8, children: [
              for (final kind in const [
                'اللبس', 'الحساب', 'قصة الشعر',
                'مشاجرة', 'مخالفة خارجية', 'أخرى'
              ])
                OutlinedButton(
                    onPressed: () => confirmViolation(kind), child: Text(kind)),
            ]),
          ],
        ],
      ]),
    );
  }
}
