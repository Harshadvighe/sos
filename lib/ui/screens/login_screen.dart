import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/user_role.dart';
import '../../providers/app_providers.dart';
import 'permissions_screen.dart';
import 'registration_screen.dart';

class LoginScreen extends ConsumerStatefulWidget {
  final AppRole initialRole;

  const LoginScreen({super.key, this.initialRole = AppRole.user});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _phoneCtrl = TextEditingController();
  final _passCtrl = TextEditingController();

  late AppRole _role;
  bool _obscurePass = true;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _role = widget.initialRole;
    _prefillPhoneForRole();
  }

  Future<void> _prefillPhoneForRole() async {
    final repo = ref.read(profileRepositoryProvider);
    if (_role == AppRole.user) {
      final u = await repo.getRegisteredUser();
      if (u != null && mounted && _phoneCtrl.text.isEmpty) {
        _phoneCtrl.text = u.phone;
      }
    } else {
      final h = await repo.getRegisteredHospital();
      if (h != null && mounted && _phoneCtrl.text.isEmpty) {
        _phoneCtrl.text = h.phone;
      }
    }
  }

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);

    try {
      final ok = await ref.read(activeProfileProvider.notifier).login(
            role: _role,
            phone: _phoneCtrl.text.trim(),
            password: _passCtrl.text,
          );

      if (!mounted) return;
      if (ok) {
        await ref.read(mqttStatusProvider.notifier).startMonitoring();
        if (mounted) Navigator.of(context).pop(true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Invalid ${_role.label} phone or password. Register first if new.',
            ),
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _goToRegister() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => RegistrationScreen(initialRole: _role),
      ),
    );
    if (saved == true && mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const PermissionsScreen()),
      );
      await ref.read(mqttStatusProvider.notifier).startMonitoring();
      if (mounted) Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Login')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Icon(Icons.lock_open, size: 56, color: Colors.red),
            const SizedBox(height: 12),
            const Text(
              'Sign in to Accident Alert',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            SegmentedButton<AppRole>(
              segments: const [
                ButtonSegment(
                  value: AppRole.user,
                  label: Text('User'),
                  icon: Icon(Icons.person),
                ),
                ButtonSegment(
                  value: AppRole.hospital,
                  label: Text('Hospital'),
                  icon: Icon(Icons.local_hospital),
                ),
              ],
              selected: {_role},
              onSelectionChanged: (set) {
                setState(() {
                  _role = set.first;
                  _phoneCtrl.clear();
                });
                _prefillPhoneForRole();
              },
            ),
            const SizedBox(height: 20),
            TextFormField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Registered Phone Number',
                prefixIcon: Icon(Icons.phone),
                border: OutlineInputBorder(),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Required' : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _passCtrl,
              obscureText: _obscurePass,
              decoration: InputDecoration(
                labelText: 'Password',
                prefixIcon: const Icon(Icons.lock_outline),
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscurePass ? Icons.visibility : Icons.visibility_off,
                  ),
                  onPressed: () =>
                      setState(() => _obscurePass = !_obscurePass),
                ),
              ),
              validator: (v) =>
                  (v == null || v.isEmpty) ? 'Enter password' : null,
            ),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: _loading ? null : _login,
              icon: const Icon(Icons.login),
              label: Text(_loading ? 'Signing in...' : 'Login'),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: _goToRegister,
              child: Text('New ${_role.label}? Register here'),
            ),
          ],
        ),
      ),
    );
  }
}
