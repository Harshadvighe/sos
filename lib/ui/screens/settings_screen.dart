import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/broker_settings.dart';
import '../../models/user_role.dart';
import '../../providers/app_providers.dart';
import '../../services/mqtt_service.dart';
import 'registration_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _hostCtrl;
  late TextEditingController _portCtrl;
  late TextEditingController _tlsPortCtrl;
  late TextEditingController _userCtrl;
  late TextEditingController _passCtrl;
  late TextEditingController _rootTopicCtrl;

  bool _useTls = false;
  bool _testing = false;
  bool _showPublicNotice = false;
  String? _testResult;
  bool? _testOk;

  @override
  void initState() {
    super.initState();
    final s =
        ref.read(brokerSettingsProvider).valueOrNull ?? BrokerSettings.fromConfig();
    _hostCtrl = TextEditingController(text: s.host);
    _portCtrl = TextEditingController(text: s.port.toString());
    _tlsPortCtrl = TextEditingController(text: s.tlsPort.toString());
    _userCtrl = TextEditingController(text: s.username);
    _passCtrl = TextEditingController(text: s.password);
    _rootTopicCtrl = TextEditingController(text: s.rootTopic);
    _useTls = s.useTls;

    _loadPublicNoticeFlag();
  }

  Future<void> _loadPublicNoticeFlag() async {
    final dismissed = await ref
        .read(settingsRepositoryProvider)
        .isPublicBrokerNoticeDismissed();
    if (mounted) {
      setState(() => _showPublicNotice = !dismissed);
    }
  }

  @override
  void dispose() {
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _tlsPortCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _rootTopicCtrl.dispose();
    super.dispose();
  }

  BrokerSettings _buildFromForm() {
    return BrokerSettings(
      host: _hostCtrl.text.trim(),
      port: int.tryParse(_portCtrl.text.trim()) ?? 1883,
      useTls: _useTls,
      tlsPort: int.tryParse(_tlsPortCtrl.text.trim()) ?? 8883,
      username: _userCtrl.text.trim(),
      password: _passCtrl.text,
      rootTopic: _rootTopicCtrl.text.trim(),
    );
  }

  Future<void> _saveSettings() async {
    if (!_formKey.currentState!.validate()) return;
    final settings = _buildFromForm();
    await ref.read(brokerSettingsProvider.notifier).save(settings);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Broker settings saved & reconnecting.')),
      );
    }
  }

  Future<void> _resetDefaults() async {
    await ref.read(brokerSettingsProvider.notifier).reset();
    final defaults = BrokerSettings.fromConfig();
    setState(() {
      _hostCtrl.text = defaults.host;
      _portCtrl.text = defaults.port.toString();
      _tlsPortCtrl.text = defaults.tlsPort.toString();
      _userCtrl.text = defaults.username;
      _passCtrl.text = defaults.password;
      _rootTopicCtrl.text = defaults.rootTopic;
      _useTls = defaults.useTls;
      _testResult = null;
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Reset to AppConfig defaults.')),
      );
    }
  }

  Future<void> _testConnection() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _testing = true;
      _testResult = null;
    });

    final clientId =
        await ref.read(settingsRepositoryProvider).getOrCreateClientId();
    final res = await MqttService.testConnection(
      settings: _buildFromForm(),
      clientId: clientId,
    );

    if (mounted) {
      setState(() {
        _testing = false;
        _testOk = res.ok;
        _testResult = res.message;
      });
    }
  }

  Future<void> _switchRole(AppRole targetRole) async {
    final profile = ref.read(activeProfileProvider).valueOrNull;
    final hasTargetProfile = targetRole == AppRole.user
        ? profile?.userProfile != null
        : profile?.hospitalProfile != null;

    if (hasTargetProfile) {
      await ref.read(activeProfileProvider.notifier).switchRole(targetRole);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Switched role to ${targetRole.label}.')),
        );
      }
    } else if (mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => RegistrationScreen(initialRole: targetRole),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(activeProfileProvider).valueOrNull;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_showPublicNotice)
              Card(
                color: Colors.amber.shade50,
                margin: const EdgeInsets.only(bottom: 16),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.info_outline, color: Colors.amber),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Public broker: messages are visible to others. '
                          'Do not send personal data.',
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: () async {
                          await ref
                              .read(settingsRepositoryProvider)
                              .dismissPublicBrokerNotice();
                          if (mounted) {
                            setState(() => _showPublicNotice = false);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
            const Text(
              'Role Management',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Current Role: ${profile?.role.label ?? "Not registered"}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('User'),
                          selected: profile?.role == AppRole.user,
                          onSelected: (_) => _switchRole(AppRole.user),
                        ),
                        ChoiceChip(
                          label: const Text('Hospital'),
                          selected: profile?.role == AppRole.hospital,
                          onSelected: (_) => _switchRole(AppRole.hospital),
                        ),
                        if (profile != null) ...[
                          TextButton(
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => RegistrationScreen(
                                    initialRole: profile.role,
                                  ),
                                ),
                              );
                            },
                            child: const Text('Edit Profile'),
                          ),
                          TextButton.icon(
                            onPressed: () async {
                              await ref
                                  .read(activeProfileProvider.notifier)
                                  .logout();
                              if (context.mounted) {
                                Navigator.of(context).pop();
                              }
                            },
                            icon: const Icon(Icons.logout, size: 18),
                            label: const Text('Logout'),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'MQTT Broker Overrides',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _hostCtrl,
              decoration: const InputDecoration(
                labelText: 'Broker Host',
                border: OutlineInputBorder(),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Required' : null,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _portCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'TCP Port',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _tlsPortCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'TLS Port',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Use TLS (Port 8883)'),
              subtitle: const Text(
                'Loads CA cert from assets/certs/broker.emqx.io-ca.crt',
              ),
              value: _useTls,
              onChanged: (v) => setState(() => _useTls = v),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _rootTopicCtrl,
              decoration: const InputDecoration(
                labelText: 'Root Topic',
                border: OutlineInputBorder(),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Required' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _userCtrl,
              decoration: const InputDecoration(
                labelText: 'Username (Optional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _passCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Password (Optional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            if (_testResult != null)
              Container(
                padding: const EdgeInsets.all(10),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: (_testOk == true ? Colors.green : Colors.red)
                      .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _testResult!,
                  style: TextStyle(
                    color: _testOk == true ? Colors.green.shade800 : Colors.red.shade800,
                  ),
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _testing ? null : _testConnection,
                    icon: _testing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.network_check),
                    label: const Text('Test connection'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _saveSettings,
                    icon: const Icon(Icons.save),
                    label: const Text('Save'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _resetDefaults,
              child: const Text('Reset to AppConfig Defaults'),
            ),
          ],
        ),
      ),
    );
  }
}
