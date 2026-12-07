import 'package:flutter/material.dart';

import '../api.dart';
import '../ui.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final email = TextEditingController();
  final password = TextEditingController();
  late final TextEditingController server;
  bool busy = false;
  bool hidePw = true;

  @override
  void initState() {
    super.initState();
    server = TextEditingController(text: Api.I.baseUrl);
  }

  Future<void> _login() async {
    if (email.text.trim().isEmpty || password.text.isEmpty) {
      snack(context, 'Enter email and password', error: true);
      return;
    }
    setState(() => busy = true);
    try {
      await Api.I.setBaseUrl(server.text);
      await Api.I.login(email.text.trim(), password.text);
    } catch (e) {
      if (mounted) snack(context, errText(e), error: true);
    }
    if (mounted) setState(() => busy = false);
  }

  void _fill(String e, String p) {
    setState(() {
      email.text = e;
      password.text = p;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(Icons.volunteer_activism, size: 72, color: cs.primary),
                  const SizedBox(height: 8),
                  const Text('Relief Connect',
                      textAlign: TextAlign.center, style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
                  const Text('Disaster relief management', textAlign: TextAlign.center),
                  const SizedBox(height: 28),
                  TextField(
                    controller: email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                        labelText: 'Email', prefixIcon: Icon(Icons.email_outlined), border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: password,
                    obscureText: hidePw,
                    decoration: InputDecoration(
                      labelText: 'Password',
                      prefixIcon: const Icon(Icons.lock_outline),
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        icon: Icon(hidePw ? Icons.visibility : Icons.visibility_off),
                        onPressed: () => setState(() => hidePw = !hidePw),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: busy ? null : _login,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: busy
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Text('Log in'),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RegisterScreen())),
                    child: const Text('New here? Create an account'),
                  ),
                  const Divider(),
                  const Text('Demo accounts (tap to fill)', textAlign: TextAlign.center),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    children: [
                      ActionChip(label: const Text('Admin'), onPressed: () => _fill('admin@relief.com', 'admin123')),
                      ActionChip(label: const Text('Manager'), onPressed: () => _fill('manager@relief.com', 'manager123')),
                      ActionChip(label: const Text('Volunteer'), onPressed: () => _fill('volunteer@relief.com', 'vol123')),
                      ActionChip(label: const Text('Victim'), onPressed: () => _fill('victim@relief.com', 'victim123')),
                    ],
                  ),
                  ExpansionTile(
                    title: const Text('Server settings'),
                    children: [
                      TextField(
                        controller: server,
                        decoration: const InputDecoration(
                          labelText: 'Server URL',
                          helperText: 'Emulator: http://10.0.2.2:8000   Real phone: http://<PC-IP>:8000',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final name = TextEditingController();
  final email = TextEditingController();
  final phone = TextEditingController();
  final password = TextEditingController();
  String role = 'Volunteer';
  bool busy = false;

  Future<void> _submit() async {
    if (name.text.trim().isEmpty ||
        email.text.trim().isEmpty ||
        phone.text.trim().isEmpty ||
        password.text.isEmpty) {
      snack(context, 'Please fill in all fields', error: true);
      return;
    }
    setState(() => busy = true);
    try {
      await Api.I.register({
        'name': name.text.trim(),
        'email': email.text.trim(),
        'phone': phone.text.trim(),
        'password': password.text,
        'role': role,
      });
      if (!mounted) return;
      snack(context, 'Account created. Please log in.');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) snack(context, errText(e), error: true);
    }
    if (mounted) setState(() => busy = false);
  }

  Widget _field(TextEditingController c, String label, IconData icon,
      {bool obscure = false, TextInputType? type}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: c,
        obscureText: obscure,
        keyboardType: type,
        decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon), border: const OutlineInputBorder()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Create account')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            _field(name, 'Full name', Icons.person_outline),
            _field(email, 'Email', Icons.email_outlined, type: TextInputType.emailAddress),
            _field(phone, 'Phone', Icons.phone_outlined, type: TextInputType.phone),
            _field(password, 'Password (min 6 characters)', Icons.lock_outline, obscure: true),
            DropdownButtonFormField<String>(
              value: role,
              decoration: const InputDecoration(labelText: 'I am a', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'Volunteer', child: Text('Volunteer')),
                DropdownMenuItem(value: 'Victim', child: Text('Victim (need relief)')),
              ],
              onChanged: (v) => setState(() => role = v ?? 'Volunteer'),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: busy ? null : _submit,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: busy
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Register'),
                ),
              ),
            ),
            const SizedBox(height: 8),
            const Text('Admin and Manager roles are assigned by the admin.',
                style: TextStyle(color: Colors.black54), textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}
