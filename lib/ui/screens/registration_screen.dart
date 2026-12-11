import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/user_role.dart';
import '../../providers/app_providers.dart';

class RegistrationScreen extends ConsumerStatefulWidget {
  final AppRole initialRole;

  const RegistrationScreen({super.key, required this.initialRole});

  @override
  ConsumerState<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends ConsumerState<RegistrationScreen> {
  static const _emergencyTypes = [
    'Level 1 Trauma Center',
    'Multi-Specialty Emergency',
    '24x7 Ambulance & ICU',
    'Primary Health Center',
  ];

  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _regIdCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _ambulanceCtrl = TextEditingController(text: '2');
  final _vehicleCtrl = TextEditingController();
  final _latCtrl = TextEditingController();
  final _lngCtrl = TextEditingController();
  final _passCtrl = TextEditingController();

  String _emergencyType = _emergencyTypes[1];
  bool _hasIcuAndTrauma = true;
  bool _obscurePass = true;
  bool _fetchingGps = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadExisting();
  }

  Future<void> _loadExisting() async {
    final repo = ref.read(profileRepositoryProvider);
    if (widget.initialRole == AppRole.user) {
      final user = await repo.getRegisteredUser();
      if (user != null && mounted) {
        setState(() {
          _nameCtrl.text = user.name;
          _phoneCtrl.text = user.phone;
          _vehicleCtrl.text = user.vehicleNumber ?? '';
          _passCtrl.text = user.password;
        });
      }
    } else {
      final hospital = await repo.getRegisteredHospital();
      if (hospital != null && mounted) {
        setState(() {
          _nameCtrl.text = hospital.hospitalName;
          _regIdCtrl.text = hospital.registrationId;
          _phoneCtrl.text = hospital.phone;
          _emailCtrl.text = hospital.email;
          _addressCtrl.text = hospital.address;
          _cityCtrl.text = hospital.city;
          _ambulanceCtrl.text = hospital.ambulanceCount.toString();
          _emergencyType = _emergencyTypes.contains(hospital.emergencyType)
              ? hospital.emergencyType
              : _emergencyTypes[1];
          _hasIcuAndTrauma = hospital.hasIcuAndTrauma;
          _latCtrl.text = hospital.latitude.toStringAsFixed(6);
          _lngCtrl.text = hospital.longitude.toStringAsFixed(6);
          _passCtrl.text = hospital.password;
        });
      }
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _regIdCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _addressCtrl.dispose();
    _cityCtrl.dispose();
    _ambulanceCtrl.dispose();
    _vehicleCtrl.dispose();
    _latCtrl.dispose();
    _lngCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _useCurrentLocation() async {
    setState(() => _fetchingGps = true);
    final loc =
        await ref.read(locationServiceProvider).getCurrentBalancedLocation();
    if (!mounted) return;
    setState(() => _fetchingGps = false);
    if (loc == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not get GPS fix. Enable location & permissions.'),
        ),
      );
      return;
    }
    _latCtrl.text = loc.lat.toStringAsFixed(6);
    _lngCtrl.text = loc.lng.toStringAsFixed(6);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);

    try {
      final notifier = ref.read(activeProfileProvider.notifier);
      if (widget.initialRole == AppRole.user) {
        final vehicle = _vehicleCtrl.text.trim();
        await notifier.saveUserProfile(
          UserProfile(
            name: _nameCtrl.text.trim(),
            phone: _phoneCtrl.text.trim(),
            vehicleNumber: vehicle.isEmpty ? null : vehicle,
            password: _passCtrl.text,
          ),
        );
      } else {
        await notifier.saveHospitalProfile(
          HospitalProfile(
            hospitalName: _nameCtrl.text.trim(),
            registrationId: _regIdCtrl.text.trim(),
            phone: _phoneCtrl.text.trim(),
            email: _emailCtrl.text.trim(),
            address: _addressCtrl.text.trim(),
            city: _cityCtrl.text.trim(),
            ambulanceCount: int.tryParse(_ambulanceCtrl.text.trim()) ?? 1,
            emergencyType: _emergencyType,
            hasIcuAndTrauma: _hasIcuAndTrauma,
            latitude: double.parse(_latCtrl.text.trim()),
            longitude: double.parse(_lngCtrl.text.trim()),
            password: _passCtrl.text,
          ),
        );
      }
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isHospital = widget.initialRole == AppRole.hospital;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          isHospital ? 'Hospital Registration' : 'User Registration',
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: (isHospital ? Colors.red : Colors.blue)
                    .withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                isHospital
                    ? 'Hospital Mode: Fixed coordinates with built-in 10.0 km emergency radius and ambulance dispatch acknowledgement.'
                    : 'User Mode: Live phone GPS (~15s balanced) with built-in 5.0 km accident alarm radius.',
                style: TextStyle(color: Colors.grey.shade800, fontSize: 13),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _nameCtrl,
              decoration: InputDecoration(
                labelText: isHospital ? 'Hospital Name *' : 'Full Name *',
                prefixIcon: Icon(
                  isHospital ? Icons.local_hospital : Icons.person,
                ),
                border: const OutlineInputBorder(),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Required' : null,
            ),
            if (isHospital) ...[
              const SizedBox(height: 14),
              TextFormField(
                controller: _regIdCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Hospital Registration / License ID *',
                  hintText: 'e.g. HOSP-MH20-001',
                  prefixIcon: Icon(Icons.badge_outlined),
                  border: OutlineInputBorder(),
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
            ],
            const SizedBox(height: 14),
            TextFormField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: isHospital
                    ? 'Emergency Helpline / Dispatch Phone *'
                    : 'Phone Number *',
                prefixIcon: const Icon(Icons.phone),
                border: const OutlineInputBorder(),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Required' : null,
            ),
            if (!isHospital) ...[
              const SizedBox(height: 14),
              TextFormField(
                controller: _vehicleCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Vehicle Number (Optional)',
                  hintText: 'e.g. MH20AB1234',
                  prefixIcon: Icon(Icons.directions_car),
                  border: OutlineInputBorder(),
                ),
              ),
            ],
            if (isHospital) ...[
              const SizedBox(height: 14),
              TextFormField(
                controller: _emailCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Hospital Email (Optional)',
                  hintText: 'emergency@hospital.org',
                  prefixIcon: Icon(Icons.email_outlined),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: _emergencyType,
                decoration: const InputDecoration(
                  labelText: 'Emergency Facility Type',
                  prefixIcon: Icon(Icons.medical_services_outlined),
                  border: OutlineInputBorder(),
                ),
                items: _emergencyTypes
                    .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _emergencyType = v);
                },
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _ambulanceCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Ambulances Available *',
                        prefixIcon: Icon(Icons.emergency),
                        border: OutlineInputBorder(),
                      ),
                      validator: (v) {
                        final n = int.tryParse(v?.trim() ?? '');
                        if (n == null || n < 0) return 'Enter 0 or more';
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        '24x7 ICU / Trauma',
                        style: TextStyle(fontSize: 13),
                      ),
                      value: _hasIcuAndTrauma,
                      onChanged: (v) => setState(() => _hasIcuAndTrauma = v),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _addressCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Hospital Street Address *',
                  prefixIcon: Icon(Icons.location_city),
                  border: OutlineInputBorder(),
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _cityCtrl,
                decoration: const InputDecoration(
                  labelText: 'City / District *',
                  prefixIcon: Icon(Icons.map_outlined),
                  border: OutlineInputBorder(),
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Fixed Hospital Coordinates *',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _fetchingGps ? null : _useCurrentLocation,
                    icon: _fetchingGps
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.my_location),
                    label: const Text('Use current location'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _latCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Latitude',
                        border: OutlineInputBorder(),
                      ),
                      validator: (v) {
                        final val = double.tryParse(v?.trim() ?? '');
                        if (val == null || val < -90 || val > 90) {
                          return '-90 to 90';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _lngCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Longitude',
                        border: OutlineInputBorder(),
                      ),
                      validator: (v) {
                        final val = double.tryParse(v?.trim() ?? '');
                        if (val == null || val < -180 || val > 180) {
                          return '-180 to 180';
                        }
                        return null;
                      },
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            TextFormField(
              controller: _passCtrl,
              obscureText: _obscurePass,
              decoration: InputDecoration(
                labelText: 'Account Password (for Login) *',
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
              validator: (v) => (v == null || v.length < 4)
                  ? 'Minimum 4 characters'
                  : null,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.check),
              label: Text(_saving ? 'Saving...' : 'Register & Login'),
            ),
          ],
        ),
      ),
    );
  }
}
