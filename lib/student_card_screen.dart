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
  String kind = 'info'; // info | ok | warn | error
  String number = '';
  File? photo;
  File? selfie;
  Map<String, dynamic>? card;
  String? transferState; // none | pending | rejected

  SupabaseClient get db => Supabase.instance.client;
  bool get isAnon => db.auth.currentUser?.isAnonymous ?? true;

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

  // يحافظ على هوية الهاتف: لا يُنشئ حساباً جديداً إلا إذا
  // أكد الخادم أن الحساب الحالي غير موجود
  Future<void> ensureSession() async {
    if (db.auth.currentUser != null) {
      try {
        await db.auth.getUser();
        return;
      } on AuthRetryableFetchException {
        return; // مشكلة إنترنت: أبقِ الهوية
      } on AuthException {
        try {
          await db.auth.signOut(scope: SignOutScope.local);
        } catch (_) {}
      } catch (_) {
        return; // خطأ غير متعلق بالحساب: أبقِ الهوية
      }
    }
    await db.auth.signInAnonymously();
  }

  String? qrOf(Map d) {
    final v = d['qr'] ?? d['qr_token'];
    final s = v?.toString() ?? '';
    return s.isEmpty ? null : s;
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
          final qr = data is Map ? qrOf(data) : null;
          if (qr == null || data['name'] == null) {
            say('بطاقتك غير مكتملة البيانات. راجع الشؤون العلمية.', 'warn');
          } else {
            number = found;
            card = Map<String, dynamic>.from(data);
            card!['qr'] = qr;
            say('تم التحقق من بطاقتك', 'ok');
          }
      }
    } catch (e) {
      say('تعذّر الاتصال. تأكد من الإنترنت ثم أعد المحاولة.\n$e', 'error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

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
              'صوّر البطاقة مرة أخرى ليظهر رمزك. '
              'لا تمسح بيانات التطبيق قبل ذلك.', 'ok');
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
  }ht: 4),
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
            
          ]),
        ),
      ),
    );
  }
}
  Widget selfieButton() {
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

  Widget accountBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.amber.withOpacity(0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.amber),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('حسابك غير مربوط ببريد. اربطه الآن حتى لا تفقد '
            'بطاقتك عند تغيير الهاتف أو مسح بيانات التطبيق.'),
        const SizedBox(height: 8),
        FilledButton.icon(
            onPressed: busy ? null : openAccount,
            icon: const Icon(Icons.link),
            label: const Text('ربط حسابي / تسجيل الدخول')),
      ]),
    );
  }

  Future<void> openAccount() async {
    await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (_) => const AccountSheet());
    if (mounted) setState(() {});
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
            if (isAnon) ...[
              accountBanner(),
              const SizedBox(height: 16),
            ],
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
            if (!isAnon)
              TextButton.icon(
                  onPressed: busy ? null : openAccount,
                  icon: const Icon(Icons.manage_accounts),
                  label: Text(
                      'حسابي: ${db.auth.currentUser?.email ?? ''}')),
          ]),
        ),
      ),
    );
  }
}

// ===== نافذة الحساب: ربط بريد / دخول / استعادة كلمة السر =====
class AccountSheet extends StatefulWidget {
  const AccountSheet({super.key});
  @override
  State<AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends State<AccountSheet> {
  final email = TextEditingController();
  final pass = TextEditingController();
  final code = TextEditingController();
  bool busy = false;
  bool resetMode = false;
  bool codeSent = false;
  String message = '';

  SupabaseClient get db => Supabase.instance.client;
  bool get isAnon => db.auth.currentUser?.isAnonymous ?? true;

  bool validEmail() {
    if (!email.text.contains('@')) {
      setState(() => message = 'اكتب بريداً إلكترونياً صحيحاً.');
      return false;
    }
    return true;
  }

  bool valid() {
    if (!validEmail()) return false;
    if (pass.text.length < 6) {
      setState(() => message = 'كلمة السر 6 أحرف على الأقل.');
      return false;
    }
    return true;
  }

  Future<void> run(Future<void> Function() job) async {
    setState(() => busy = true);
    try {
      await job();
    } catch (e) {
      message = 'تعذّرت العملية: $e';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  // ربط الحساب الحالي (يحتفظ بالبطاقة)
  Future<void> linkAccount() async {
    if (!valid()) return;
    await run(() async {
      if (db.auth.currentUser == null) await db.auth.signInAnonymously();
      await db.auth.updateUser(
          UserAttributes(email: email.text.trim(), password: pass.text));
      message = 'تم ربط حسابك. يمكنك الدخول من أي هاتف '
          'بالبريد وكلمة السر.';
    });
  }

  // دخول على هاتف جديد
  Future<void> signIn() async {
    if (!valid()) return;
    await run(() async {
      await db.auth.signInWithPassword(
          email: email.text.trim(), password: pass.text);
      message = 'تم تسجيل الدخول. أغلق النافذة وصوّر بطاقتك.';
    });
  }

  Future<void> sendCode() async {
    if (!validEmail()) return;
    await run(() async {
      await db.auth.signInWithOtp(
          email: email.text.trim(), shouldCreateUser: false);
      codeSent = true;
      message = 'أرسلنا رمزاً إلى بريدك. اكتبه مع كلمة سر جديدة.';
    });
  }

  Future<void> resetPassword() async {
    if (code.text.trim().length < 6) {
      setState(() => message = 'اكتب الرمز الذي وصلك على البريد.');
      return;
    }
    if (pass.text.length < 6) {
      setState(() => message = 'كلمة السر الجديدة 6 أحرف على الأقل.');
      return;
    }
    await run(() async {
      await db.auth.verifyOTP(
          email: email.text.trim(),
          token: code.text.trim(),
          type: OtpType.email);
      await db.auth.updateUser(UserAttributes(password: pass.text));
      resetMode = false;
      codeSent = false;
      message = 'تم تغيير كلمة السر وتسجيل دخولك. أغلق النافذة وصوّر بطاقتك.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final user = db.auth.currentUser;
    return Padding(
      padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 20,
          bottom: MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                user == null || isAnon
                    ? 'حسابك غير مربوط ببريد.'
                    : 'مربوط بالبريد: ${user.email ?? ''}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              TextField(
                  controller: email,
                  keyboardType: TextInputType.emailAddress,
                  decoration:
                      const InputDecoration(labelText: 'البريد الإلكتروني')),
              if (resetMode && codeSent)
                TextField(
                    controller: code,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'الرمز الذي وصلك على البريد')),
              TextField(
                  controller: pass,
                  obscureText: true,
                  decoration: InputDecoration(
                      labelText:
                          resetMode ? 'كلمة السر الجديدة' : 'كلمة السر')),
              const SizedBox(height: 12),
              if (message.isNotEmpty)
                Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              if (busy)
                const Center(child: CircularProgressIndicator())
              else if (resetMode) ...[
                if (!codeSent)
                  FilledButton(
                      onPressed: sendCode,
                      child: const Text('إرسال رمز إلى بريدي'))
                else
                  FilledButton(
                      onPressed: resetPassword,
                      child: const Text('تعيين كلمة السر الجديدة')),
                TextButton(
                    onPressed: () => setState(() {
                          resetMode = false;
                          codeSent = false;
                          message = '';
                        }),
                    child: const Text('رجوع')),
              ] else ...[
                if (isAnon)
                  FilledButton(
                      onPressed: linkAccount,
                      child: const Text('ربط حسابي (هاتفي الحالي)')),
                const SizedBox(height: 8),
                OutlinedButton(
                    onPressed: signIn,
                    child: const Text('تسجيل الدخول (هاتف جديد)')),
                TextButton(
                    onPressed: () => setState(() {
                          resetMode = true;
                          message = '';
                        }),
                    child: const Text('نسيت كلمة السر؟')),
              ],
            ]),
      ),
    );
  }
}
