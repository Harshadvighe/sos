import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

class PermissionsScreen extends StatefulWidget {
  const PermissionsScreen({super.key});

  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<PermissionsScreen> {
  PermissionStatus _locationStatus = PermissionStatus.denied;
  PermissionStatus _bgLocationStatus = PermissionStatus.denied;
  PermissionStatus _notificationStatus = PermissionStatus.denied;
  PermissionStatus _batteryStatus = PermissionStatus.denied;

  @override
  void initState() {
    super.initState();
    _refreshStatuses();
  }

  Future<void> _refreshStatuses() async {
    final loc = await Permission.locationWhenInUse.status;
    final bgLoc = await Permission.locationAlways.status;
    final notif = await Permission.notification.status;
    final bat = await Permission.ignoreBatteryOptimizations.status;
    if (!mounted) return;
    setState(() {
      _locationStatus = loc;
      _bgLocationStatus = bgLoc;
      _notificationStatus = notif;
      _batteryStatus = bat;
    });
  }

  Future<void> _request(Permission permission) async {
    final res = await permission.request();
    if (res.isPermanentlyDenied && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Permission permanently denied. Please enable it in App Settings.',
          ),
          action: SnackBarAction(
            label: 'Settings',
            onPressed: openAppSettings,
          ),
        ),
      );
    }
    await _refreshStatuses();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Required Permissions')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Accident Alert monitors the MQTT broker in the background so '
            'emergencies wake you even when the screen is off. Grant these '
            'permissions for reliable alerts:',
            style: TextStyle(fontSize: 15),
          ),
          const SizedBox(height: 16),
          _PermissionTile(
            icon: Icons.my_location,
            title: 'Location (While Using App)',
            rationale:
                'Measures your distance to an accident so alarms only ring within 5 km (User) or helps set Hospital coordinates.',
            status: _locationStatus,
            onRequest: () => _request(Permission.locationWhenInUse),
          ),
          _PermissionTile(
            icon: Icons.location_on,
            title: 'Background Location (Allow All the Time)',
            rationale:
                'Keeps your User GPS updated every ~15 seconds while the monitoring service runs with the app minimized.',
            status: _bgLocationStatus,
            onRequest: () async {
              if (!_locationStatus.isGranted) {
                await Permission.locationWhenInUse.request();
              }
              await _request(Permission.locationAlways);
            },
          ),
          _PermissionTile(
            icon: Icons.notifications_active,
            title: 'Notifications & Full-Screen Alarms',
            rationale:
                'Displays the persistent monitoring notification and wakes the screen for nearby accident alarms.',
            status: _notificationStatus,
            onRequest: () => _request(Permission.notification),
          ),
          _PermissionTile(
            icon: Icons.battery_saver,
            title: 'Ignore Battery Optimizations',
            rationale:
                'Prevents Android from killing the background MQTT connection when the phone is locked.',
            status: _batteryStatus,
            onRequest: () => _request(Permission.ignoreBatteryOptimizations),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }
}

class _PermissionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String rationale;
  final PermissionStatus status;
  final VoidCallback onRequest;

  const _PermissionTile({
    required this.icon,
    required this.title,
    required this.rationale,
    required this.status,
    required this.onRequest,
  });

  @override
  Widget build(BuildContext context) {
    final granted = status.isGranted;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: granted ? Colors.green : Colors.orange),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                    ),
                  ),
                ),
                Chip(
                  label: Text(granted ? 'Granted' : 'Needed'),
                  backgroundColor: granted
                      ? Colors.green.withValues(alpha: 0.15)
                      : Colors.orange.withValues(alpha: 0.15),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(rationale, style: TextStyle(color: Colors.grey.shade700)),
            if (!granted) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: OutlinedButton(
                  onPressed: onRequest,
                  child: const Text('Grant Permission'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
