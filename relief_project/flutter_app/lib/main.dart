import 'package:flutter/material.dart';

import 'api.dart';
import 'screens/auth.dart';
import 'screens/home.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Api.I.init();
  runApp(const ReliefApp());
}

class ReliefApp extends StatelessWidget {
  const ReliefApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Relief Connect',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0D7C66)),
      ),
      home: ValueListenableBuilder<bool>(
        valueListenable: Api.I.loggedIn,
        builder: (context, loggedIn, _) => loggedIn ? const HomeScreen() : const LoginScreen(),
      ),
    );
  }
}
