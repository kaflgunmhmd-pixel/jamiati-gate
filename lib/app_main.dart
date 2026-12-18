import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'affairs_screen.dart';
import 'guard_screen.dart';
import 'student_card_screen.dart';
import 'student_main.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseKey);
  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: const Color(0xFFC62835)),
    builder: (_, child) =>
        Directionality(textDirection: TextDirection.rtl, child: child!),
    home: const Home(),
  ));
}

class Home extends StatelessWidget {
  const Home({super.key});

  @override
  Widget build(BuildContext context) {
    void open(Widget page) => Navigator.push(
        context, MaterialPageRoute(builder: (_) => page));
    return Scaffold(
      appBar: AppBar(title: const Text('بوابة الجامعة')),
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          FilledButton(
              onPressed: () => open(const StudentPortal()),
              child: const Text('أنا طالب')),
          const SizedBox(height: 16),
          OutlinedButton(
              onPressed: () => open(const GuardScreen()),
              child: const Text('أنا البواب')),
          const SizedBox(height: 16),
          OutlinedButton(
              onPressed: () => open(const AffairsScreen()),
              child: const Text('الشؤون العلمية')),
        ]),
      ),
    );
  }
}
