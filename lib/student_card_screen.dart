import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class StudentPortal extends StatefulWidget {
  const StudentPortal({super.key});
  @override
  State<StudentPortal> createState() => _StudentPortalState();
}

class _StudentPortalState extends State<StudentPortal> {
  final name = TextEditingController();
  final dept = TextEditingController();
  bool busy = false;
  bool askDetails = false;
  String message = 'صوّر وجه بطاقتك الجامعية';
  String number = '';
  File? photo;
  File? selfie;
  Map<String, dynamic>? card;

  SupabaseClient get db => Supabase.instance.client;

  Future<String?> readNumber(String path) async {
    final reader = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final result = await reader.processImage(InputImage.fromFilePath(path));
      final match = RegExp(r'(\d{2})\s*-\s*(\d{8})').firstMatch(result.text);
      return match == null ? null : '${match[1]}-${match[2]}';
    } finally {
      reader.close();
    }
  }

  Future<void> scan() async {
    final shot = await ImagePicker()
        .pickImage(source: ImageSource.camera, maxWidth: 2000);
    if (shot == null) return;
    setState(() {
      busy = true;
      card = null;
      askDetails = false;
    });
    try {
      final found = await readNumber(shot.path);
      if (found == null) {
        message = 'لم أقرأ الرقم الجامعي. صوّر البطاقة في ضوء جيد دون ظل.';
        return;
      }
      if (db.auth.currentUser == null) await db.auth.signInAnonymously();
      final data = await db.rpc('claim_card', params: {'p_no': found});
      switch (data['state']) {
        case 'new':
          number = found;
          photo = File(shot.path);
          askDetails = true;
          message = 'الرقم $found غير مسجّل. اكتب بياناتك لإرسال طلب التسجيل.';
        case 'taken':
          message = 'هذه البطاقة مربوطة بهاتف آخر. راجع الشؤون العلمية.';
        case 'pending':
          message = 'طلبك ينتظر اعتماد الشؤون العلمية. صوّر البطاقة بعد الاعتماد.';
        default:
          card = Map<String, dynamic>.from(data);
          message = found;
      }
    } catch (e) {
      message = 'تعذّر الاتصال. تأكد من الإنترنت ثم أعد المحاولة.\n$e';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pickSelfie() async {
    final shot = await ImagePicker().pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.front,
        maxWidth: 1200);
    if (shot != null) setState(() => selfie = File(shot.path));
  }

  Future<void> submit() async {
    if (name.text.trim().length < 6) {
      setState(() => message = 'اكتب اسمك كاملاً كما في البطاقة.');
      return;
    }
    if (selfie == null) {
      setState(() => message = 'التقط صورة شخصية (سيلفي) أولاً.');
      return;
    }
    setState(() => busy = true);
    try {
      final path = '${db.auth.currentUser!.id}/card.jpg';
      await db.storage.from('cards').upload(path, photo!,
          fileOptions: const FileOptions(upsert: true));
      final selfiePath = '${db.auth.currentUser!.id}/selfie.jpg';
      await db.storage.from('cards').upload(selfiePath, selfie!,
          fileOptions: const FileOptions(upsert: true));
      await db.rpc('register_card', params: {
        'p_no': number,
        'p_name': name.text.trim(),
        'p_dept': dept.text.trim(),
        'p_photo': path,
        'p_selfie': selfiePath,
      });
      askDetails = false;
      message = 'تم إرسال طلبك. بعد اعتماد الشؤون العلمية صوّر بطاقتك مرة أخرى ليظهر رمزك.';
    } catch (e) {
      message = 'تعذّر الإرسال: $e';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('بطاقتي الجامعية')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            if (card != null) ...[
              QrImageView(
                  data: card!['qr'], size: 240, backgroundColor: Colors.white),
              const SizedBox(height: 16),
              Text(card!['name'], style: const TextStyle(fontSize: 20)),
              Text(card!['department'] ?? ''),
            ],
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
            if (askDetails) ...[
              TextField(
                  controller: name,
                  decoration:
                      const InputDecoration(labelText: 'الاسم كما في البطاقة')),
              TextField(
                  controller: dept,
                  decoration: const InputDecoration(labelText: 'القسم')),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                  onPressed: busy ? null : pickSelfie,
                  icon: Icon(selfie == null ? Icons.face : Icons.check_circle),
                  label: Text(selfie == null
                      ? 'التقاط صورة شخصية (سيلفي)'
                      : 'تم التقاط الصورة، اضغط لإعادتها')),
              const SizedBox(height: 16),
              FilledButton(
                  onPressed: busy ? null : submit,
                  child: const Text('إرسال طلب التسجيل')),
            ],
            const SizedBox(height: 24),
            busy
                ? const CircularProgressIndicator()
                : OutlinedButton.icon(
                    onPressed: scan,
                    icon: const Icon(Icons.photo_camera),
                    label: const Text('تصوير البطاقة')),
          ]),
        ),
      ),
    );
  }
}
