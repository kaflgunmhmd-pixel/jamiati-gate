import 'dart:math';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MyCardPage extends StatefulWidget {
  const MyCardPage({super.key});
  @override
  State<MyCardPage> createState() => _MyCardPageState();
}

class _MyCardPageState extends State<MyCardPage> {
  final sb = Supabase.instance.client;
  bool loading = true;
  String status = '';
  String? error;
  Map<String, dynamic>? student;
  String _devId = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<String> _deviceId() async {
    final p = await SharedPreferences.getInstance();
    var id = p.getString('device_id');
    if (id == null) {
      final r = Random.secure();
      id = List.generate(24, (_) => r.nextInt(16).toRadixString(16)).join();
      await p.setString('device_id', id);
    }
    return id;
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      _devId = await _deviceId();
      final res = await sb.rpc('claim_device', params: {
        'p_device_id': _devId,
        'p_device_name': 'جهاز ${_devId.substring(0, 4)}',
      });
      status = res as String;
      if (status == 'ok' || status == 'bound') {
        student = await sb.from('students').select().limit(1).maybeSingle();
      }
    } catch (e) {
      error = e.toString();
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _transfer() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('نقل البطاقة'),
        content: const Text(
            'ستُفعَّل البطاقة على هذا الهاتف وتتوقف عن العمل على الهاتف السابق. هل تريد المتابعة؟'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('نقل')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await sb.rpc('transfer_device', params: {
        'p_device_id': _devId,
        'p_device_name': 'جهاز ${_devId.substring(0, 4)}',
      });
      await _load();
    } catch (e) {
      setState(() => error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('بطاقتي الجامعية')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: loading
              ? const CircularProgressIndicator()
              : error != null
                  ? _msg(Icons.error_outline,
                      'تعذر تحميل البطاقة. تحقق من الاتصال وحاول مرة أخرى.\n$error',
                      [FilledButton(onPressed: _load, child: const Text('إعادة المحاولة'))])
                  : status == 'other_device'
                      ? _msg(Icons.phonelink_lock,
                          'بطاقتك مفعّلة على هاتف آخر.\nيمكنك نقلها إلى هذا الهاتف الآن.',
                          [FilledButton(onPressed: _transfer, child: const Text('نقل البطاقة إلى هذا الهاتف'))])
                      : student == null
                          ? _msg(Icons.person_off, 'لا توجد بيانات طالب لهذا الحساب.', [])
                          : _card(),
        ),
      ),
    );
  }

  Widget _msg(IconData i, String text, List<Widget> actions) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(i, size: 64),
          const SizedBox(height: 16),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
          const SizedBox(height: 20),
          ...actions,
        ],
      );

  Widget _card() {
    final s = student!;
    final code = (s['card_number'] ?? s['id']).toString();
    return Card(
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('${s['name'] ?? ''}',
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text('${s['college'] ?? ''} - ${s['dept'] ?? ''}'),
            Text('الرقم الجامعي: ${s['id']}'),
            const SizedBox(height: 16),
            QrImageView(data: code, size: 200, backgroundColor: Colors.white),
          ],
        ),
      ),
    );
  }
}
