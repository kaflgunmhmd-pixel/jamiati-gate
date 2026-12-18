import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'affairs_screen.dart';
import 'guard_screen.dart';
import 'student_card_screen.dart';
import 'student_main.dart';

const red = Color(0xFFB3202D);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseKey);
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: red).copyWith(primary: red),
      scaffoldBackgroundColor: const Color(0xFFFFF8F5),
      appBarTheme: const AppBarTheme(
          backgroundColor: red, foregroundColor: Colors.white, centerTitle: true),
      filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
              minimumSize: const Size(0, 52),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)))),
      outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 52),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)))),
    ),
    builder: (_, child) =>
        Directionality(textDirection: TextDirection.rtl, child: child!),
    home: const Home(),
  ));
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with SingleTickerProviderStateMixin {
  late final controller = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1500))
    ..repeat(reverse: true);

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void open(Widget page) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.of(context).disableAnimations;
    final bob = still
        ? const AlwaysStoppedAnimation(0.0)
        : CurvedAnimation(parent: controller, curve: Curves.easeInOut);
    return Scaffold(
      body: Column(children: [
        Container(
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(
              28, MediaQuery.of(context).padding.top + 40, 28, 32),
          decoration: const BoxDecoration(
              color: red,
              borderRadius:
                  BorderRadius.vertical(bottom: Radius.circular(32))),
          child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('جامعة النيل الأبيض',
                    style: TextStyle(color: Colors.white70, fontSize: 15)),
                SizedBox(height: 6),
                Text('بوابة الجامعة',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.w800)),
              ]),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(24), children: [
            RoleButton(
                icon: Icons.badge_outlined,
                title: 'أنا طالب',
                subtitle: 'صوّر بطاقتك واحصل على رمزك',
                primary: true,
                tint: const Color(0x38FFFFFF),
                tintFg: Colors.white,
                bob: bob,
                onTap: () => open(const StudentPortal())),
            const SizedBox(height: 16),
            RoleButton(
                icon: Icons.verified_user_outlined,
                title: 'أنا البواب',
                subtitle: 'امسح الرمز وسجّل الدخول والمخالفات',
                tint: const Color(0xFFD9F0EE),
                tintFg: const Color(0xFF0E7C7B),
                bob: bob,
                onTap: () => open(const GuardScreen())),
            const SizedBox(height: 16),
            RoleButton(
                icon: Icons.fact_check_outlined,
                title: 'الشؤون العلمية',
                subtitle: 'اعتماد الطلاب ومراجعة المخالفات',
                tint: const Color(0xFFFBEBC8),
                tintFg: const Color(0xFF8A5A00),
                bob: bob,
                onTap: () => open(const AffairsScreen())),
          ]),
        ),
      ]),
    );
  }
}

class RoleButton extends StatelessWidget {
  final IconData icon;
  final String title, subtitle;
  final bool primary;
  final Color tint, tintFg;
  final Animation<double> bob;
  final VoidCallback onTap;
  const RoleButton({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.tint,
    required this.tintFg,
    required this.bob,
    required this.onTap,
    this.primary = false,
  });

  @override
  Widget build(BuildContext context) {
    final fg = primary ? Colors.white : const Color(0xFF3A1418);
    return Material(
      color: primary ? red : Colors.white,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: primary
              ? BorderSide.none
              : const BorderSide(color: Color(0xFFE8C9CC), width: 2)),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          constraints: const BoxConstraints(minHeight: 96),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(children: [
            AnimatedBuilder(
              animation: bob,
              builder: (_, child) =>
                  Transform.translate(offset: Offset(0, -4 * bob.value), child: child),
              child: CircleAvatar(
                  radius: 26,
                  backgroundColor: tint,
                  child: Icon(icon, color: tintFg, size: 28)),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title,
                        style: TextStyle(
                            color: fg, fontSize: 22, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(subtitle, style: TextStyle(color: fg, fontSize: 14)),
                  ]),
            ),
          ]),
        ),
      ),
    );
  }
}
