// ضعه في lib/student_main.dart وشغّله: flutter run -t lib/student_main.dart
import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
https://supabase.com/dashboard/project/vnnlqphzlmxiqozuaonn/settings/api-keys
const supabaseUrl = 'https://vnnlqphzlmxiqozuaonn.supabase.co';
const supabaseKey = 'sb_publishable_xmcIIOyuvzkx5AcRlEj8TQ_FFN_Jhvi';
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseKey);
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: const Color(0xFFC62835)), // أحمر البطاقة
    builder: (_, child) =>
        Directionality(textDirection: TextDirection.rtl, child: child!),
    home: const StudentCardScreen(),
  ));
}

class StudentCardScreen extends StatefulWidget {
  const StudentCardScreen({super.key});
  @override
  State<StudentCardScreen> createState() => _StudentCardScreenState();
}

class _StudentCardScreenState extends State<StudentCardScreen> {
  bool busy = false;
  String message = 'صوّر وجه بطاقتك الجامعية';
  Map<String, dynamic>? card;

  Future<String?> readNumber(String path) async {
    final reader = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final result = await reader.processImage(InputImage.fromFilePath(path));
      final match =
          RegExp(r'(\d{2})\s*-\s*(\d{8})').firstMatch(result.text);
      return match == null ? null : '${match[1]}-${match[2]}';
    } finally {
      reader.close();
    }
  }

  Future<void> scan() async {
    final photo = await ImagePicker()
        .pickImage(source: ImageSource.camera, maxWidth: 2000);
    if (photo == null) return;
    setState(() {
      busy = true;
      card = null;
    });
    try {
      final number = await readNumber(photo.path);
      if (number == null) {
        message = 'لم أقرأ الرقم الجامعي. صوّر البطاقة في ضوء جيد دون ظل.';
        return;
      }
      final db = Supabase.instance.client;
      if (db.auth.currentUser == null) await db.auth.signInAnonymously();
      final data = await db.rpc('claim_card', params: {'p_no': number});
      if (data == null) {
        message = 'الرقم $number غير مسجّل أو مربوط بهاتف آخر. راجع الشؤون العلمية.';
      } else if (data['approved'] != true) {
        message = 'طلبك ينتظر موافقة الشؤون العلمية. صوّر البطاقة بعد الموافقة.';
      } else {
        card = Map<String, dynamic>.from(data);
        message = number;
      }
    } catch (e) {
      message = 'تعذّر الاتصال. تأكد من الإنترنت ثم أعد المحاولة.\n$e';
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
            const SizedBox(height: 24),
            busy
                ? const CircularProgressIndicator()
                : FilledButton.icon(
                    onPressed: scan,
                    icon: const Icon(Icons.photo_camera),
                    label: const Text('تصوير البطاقة')),
          ]),
        ),
      ),
    );
  }
}
