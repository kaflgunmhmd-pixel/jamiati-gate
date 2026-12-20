import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'account_screen.dart';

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
  String kind = 'info'; // info | ok | warn | error
  String number = '';
  File? photo;
  File? selfie;
  Map<String, dynamic>? card;

  // none = يمكنه طلب النقل، pending = بانتظار الموافقة، rejected = مرفوض
  String? transferState;

  SupabaseClient get db => Supabase.instance.client;

  void say(String text, [String k = 'info']) {
    message = text;
    kind = k;
  }

  Color get statusColor {
    switch (kind) {
      case 'ok':
        return Colors.green;
      case 'warn':
        return Colors.orange;
      case 'error':
        return Colors.red;
      default:
        return Colors.blueGrey;
    }
  }

  IconData get statusIcon {
    switch (kind) {
      case 'ok':
        return Icons.check_circle;
      case 'warn':
        return Icons.info;
      case 'error':
        return Icons.error;
      default:
        return Icons.badge;
    }
  }

  // يتأكد أن الجلسة المحفوظة ما زالت صالحة على الخادم
  Future<void> ensureSession() async {
    if (db.auth.currentUser != null) {
      try {
        await db.auth.getUser();
        return;
      } catch (_) {
        try {
          await db.auth.signOut(scope: SignOutScope.local);
        } catch (_) {}
      }
    }
    await db.auth.signInAnonymously();
  }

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
      transferState = null;
      selfie = null;
    });
    try {
      final found = await readNumber(shot.path);
      if (found == null) {
        say('لم أقرأ الرقم الجامعي. صوّر البطاقة في ضوء جيد دون ظل.', 'warn');
        return;
      }
      await ensureSession();
      final data = await db.rpc('claim_card', params: {'p_no': found});
      switch (data['state']) {
        case 'new':
          number = found;
          photo = File(shot.path);
          askDetails = true;
          say('الرقم $found غير مسجّل. اكتب بياناتك لإرسال طلب التسجيل.');
        case 'taken':
          number = found;
          await loadTransferState();
        case 'pending':
          say('طلبك ينتظر اعتماد الشؤون العلمية. صوّر البطاقة بعد الاعتماد.',
              'warn');
        default:
          if (data['qr'] == null || data['name'] == null) {
            say('بطاقتك غير مكتملة البيانات. راجع الشؤون العلمية.', 'warn');
          } else {
            number = found;
            card = Map<String, dynamic>.from(data);
            say('تم التحقق من بطاقتك', 'ok');
          }
      }
    } catch (e) {
      say('تعذّر الاتصال. تأكد من الإنترنت ثم أعد المحاولة.\n$e', 'error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  // يقرأ حالة طلب النقل لهذه البطاقة
  Future<void> loadTransferState() async {
    final r = await db.rpc('transfer_status', params: {'p_no': number});
    final st = (r is Map ? r['state'] : r).toString();
    if (st == 'pending') {
      transferState = 'pending';
      say('طلب نقل البطاقة ينتظر موافقة الشؤون العلمية. '
          'بعد الموافقة صوّر البطاقة مرة أخرى.', 'warn');
    } else if (st == 'rejected') {
      transferState = 'rejected';
      say('رُفض طلب النقل السابق. يمكنك إرسال طلب جديد '
          'أو مراجعة الشؤون العلمية.', 'error');
    } else {
      transferState = 'none';
      say('هذه البطاقة مربوطة بهاتف آخر. '
          'إن غيّرت هاتفك يمكنك طلب نقلها إلى هذا الهاتف.', 'warn');
    }
  }

  Future<void> pickSelfie() async {
    final shot = await ImagePicker().pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.front,
        maxWidth: 1200);
    if (shot != null) setState(() => selfie = File(shot.path));
  }

  // إرسال طلب نقل البطاقة إلى هذا الهاتف
  Future<void> sendTransfer() async {
    if (selfie == null) {
      setState(() => say('التقط صورة شخصية (سيلفي) أولاً.', 'warn'));
      return;
    }
    setState(() => busy = true);
    try {
      final selfiePath = '${db.auth.currentUser!.id}/transfer_selfie.jpg';
      await db.storage.from('cards').upload(selfiePath, selfie!,
          fileOptions: const FileOptions(upsert: true));
      final r = await db.rpc('request_transfer',
          params: {'p_no': number, 'p_selfie': selfiePath});
      switch (r['state']) {
        case 'requested':
          transferState = 'pending';
          say('تم إرسال طلب النقل. بعد موافقة الشؤون العلمية '
              'صوّر البطاقة مرة أخرى ليظهر رمزك.', 'ok');
        case 'limited':
          say('تجاوزت الحد المسموح لطلبات النقل اليوم. '
              'حاول غداً أو راجع الشؤون العلمية.', 'warn');
        case 'not_needed':
          transferState = null;
          say('البطاقة مربوطة بهذا الهاتف أصلاً. صوّرها مرة أخرى.', 'ok');
        default:
          say('تعذّر إرسال الطلب: بطاقة غير معروفة.', 'error');
      }
    } catch (e) {
      say('تعذّر الإرسال: $e', 'error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> submit() async {
    if (name.text.trim().length < 6) {
      setState(() => say('اكتب اسمك كاملاً كما في البطاقة.', 'warn'));
      return;
    }
    if (selfie == null) {
      setState(() => say('التقط صورة شخصية (سيلفي) أولاً.', 'warn'));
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
      say('تم إرسال طلبك. بعد اعتماد الشؤون العلمية '
          'صوّر بطاقتك مرة أخرى ليظهر رمزك.', 'ok');
    } catch (e) {
      say('تعذّر الإرسال: $e', 'error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  // ===== الجزء الثاني: ابدأ لصقه من هنا =====  Widget selfieButton() {
    return OutlinedButton.icon(
      onPressed: busy ? null : pickSelfie,
      icon: Icon(selfie == null ? Icons.face : Icons.check_circle),
      label: Text(selfie == null
          ? 'التقاط صورة شخصية (سيلفي)'
          : 'تم الالتقاط، اضغط لإعادتها'),
    );
  }

  Widget statusBox() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: statusColor.withOpacity(0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: statusColor.withOpacity(0.5)),
      ),
      child: Row(children: [
        Icon(statusIcon, color: statusColor),
        const SizedBox(width: 10),
        Expanded(child: Text(message)),
      ]),
    );
  }

  Widget cardView() {
    return Card(
      elevation: 3,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(children: [
          QrImageView(
              data: card!['qr'].toString(),
              size: 220,
              backgroundColor: Colors.white),
          const SizedBox(height: 12),
          Text('${card!['name'] ?? ''}',
              textAlign: TextAlign.center,
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          if ('${card!['department'] ?? ''}'.isNotEmpty)
            Text('${card!['department']}'),
          const SizedBox(height: 4),
          Text(number, style: const TextStyle(color: Colors.grey)),
        ]),
      ),
    );
  }

  Widget registerForm() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('طلب تسجيل بطاقة جديدة',
              style: TextStyle(fontWeight: FontWeight.bold)),
          TextField(
              controller: name,
              decoration:
                  const InputDecoration(labelText: 'الاسم كما في البطاقة')),
          TextField(
              controller: dept,
              decoration: const InputDecoration(labelText: 'القسم')),
          const SizedBox(height: 12),
          selfieButton(),
          const SizedBox(height: 8),
          FilledButton.icon(
              onPressed: busy ? null : submit,
              icon: const Icon(Icons.send),
              label: const Text('إرسال طلب التسجيل')),
        ]),
      ),
    );
  }

  Widget transferForm() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('نقل البطاقة إلى هذا الهاتف',
              style: TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          const Text('التقط سيلفي ثم أرسل الطلب، وستراجعه الشؤون العلمية.'),
          const SizedBox(height: 12),
          selfieButton(),
          const SizedBox(height: 8),
          FilledButton.icon(
              onPressed: busy ? null : sendTransfer,
              icon: const Icon(Icons.phonelink_setup),
              label: const Text('إرسال طلب النقل')),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canRequestTransfer =
        transferState == 'none' || transferState == 'rejected';
    return Scaffold(
      appBar: AppBar(title: const Text('بطاقتي الجامعية')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (card != null) ...[
              cardView(),
              const SizedBox(height: 16),
            ],
            statusBox(),
            const SizedBox(height: 16),
            if (askDetails) ...[
              registerForm(),
              const SizedBox(height: 16),
            ],
            if (canRequestTransfer) ...[
              transferForm(),
              const SizedBox(height: 16),
            ],
            if (busy)
              const Center(child: CircularProgressIndicator())
            else
              FilledButton.icon(
                  onPressed: scan,
                  style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16)),
                  icon: const Icon(Icons.photo_camera),
                  label: const Text('تصوير البطاقة',
                      style: TextStyle(fontSize: 16))),
            const SizedBox(height: 8),
            // احذف هذه الكتلة (TextButton) إن لم تنشئ account_screen.dart
            TextButton.icon(
                onPressed: busy
                    ? null
                    : () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const AccountScreen())),
                icon: const Icon(Icons.manage_accounts),
                label: const Text('حسابي (ربط بريد / تسجيل دخول)')),
          ]),
        ),
      ),
    );
  }
}
