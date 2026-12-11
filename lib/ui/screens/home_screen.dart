import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../config/app_config.dart';
import '../../models/accident_alert.dart';
import '../../models/user_role.dart';
import '../../providers/app_providers.dart';
import '../../services/alarm_service.dart';
import '../../services/alert_processor.dart';
import '../../services/background_service.dart';
import '../../services/mqtt_service.dart';
import '../../services/notification_service.dart';
import '../../utils/geo.dart';
import 'history_screen.dart';
import 'login_screen.dart';
import 'permissions_screen.dart';
import 'registration_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  Future<void> _selectRole(
    BuildContext context,
    WidgetRef ref,
    AppRole role,
  ) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => RegistrationScreen(initialRole: role),
      ),
    );
    if (saved == true && context.mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const PermissionsScreen()),
      );
      await ref.read(mqttStatusProvider.notifier).startMonitoring();
    }
  }

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Logout?'),
        content: const Text(
          'This will stop background accident monitoring and sign you out. '
          'Your registration is saved so you can log back in anytime.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Logout'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await ref.read(activeProfileProvider.notifier).logout();
    }
  }

  Future<void> _showTestAlertDialog(
    BuildContext context,
    WidgetRef ref,
    ActiveProfile profile,
  ) async {
    double selectedKm = 2.0;

    final chosenKm = await showDialog<double>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          title: const Text('Simulate Local Test Alert'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Injects a fake accident alert locally (no MQTT broker needed) '
                'to test the distance alarm rules:\n'
                '• User: alarm <= 5 km\n'
                '• Hospital: alarm <= 10 km',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                children: [2.0, 7.0, 12.0].map((km) {
                  return ChoiceChip(
                    label: Text('${km.toInt()} km'),
                    selected: selectedKm == km,
                    onSelected: (_) => setState(() => selectedKm = km),
                  );
                }).toList(),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, selectedKm),
              child: const Text('Trigger Test Alert'),
            ),
          ],
        ),
      ),
    );

    if (chosenKm == null || !context.mounted) return;

    final profileRepo = ref.read(profileRepositoryProvider);
    double refLat = 19.876543;
    double refLng = 75.343210;

    if (profile.role == AppRole.hospital && profile.hospitalProfile != null) {
      refLat = profile.hospitalProfile!.latitude;
      refLng = profile.hospitalProfile!.longitude;
    } else {
      final cached = await profileRepo.getLastKnownLocation();
      if (cached != null) {
        refLat = cached.lat;
        refLng = cached.lng;
      } else {
        final fresh =
            await ref.read(locationServiceProvider).getLastKnownOrCurrent();
        if (fresh != null) {
          refLat = fresh.lat;
          refLng = fresh.lng;
        }
        await profileRepo.saveLastKnownLocation(refLat, refLng);
      }
    }

    final target = offsetCoordinate(refLat, refLng, chosenKm);
    final testId = 'TEST-${DateTime.now().millisecondsSinceEpoch}';
    final payloadJson = jsonEncode({
      'id': testId,
      'type': 'ACCIDENT',
      'vehicle': 'MH20TEST01',
      'lat': target.lat,
      'lng': target.lng,
      'speed': 54.5,
      'ts': DateTime.now().millisecondsSinceEpoch ~/ 1000,
      'node': 'SIM',
    });

    final running = await BackgroundServiceController.isRunning();
    if (running) {
      BackgroundServiceController.injectTestAlert(payloadJson);
    } else {
      final processor = AlertProcessor(
        profileRepo: profileRepo,
        historyRepo: ref.read(historyRepositoryProvider),
        alarmService: AlarmService(),
        notificationService: NotificationService(),
        locationService: ref.read(locationServiceProvider),
      );
      final res = await processor.processAlertPayload(
        payloadJson,
        bypassDedupe: true,
      );
      await ref.read(alertHistoryProvider.notifier).reload();
      if (res.triggeredAlarm && res.alert != null) {
        ref.read(activeAlarmProvider.notifier).state = ActiveAlarmPayload(
          alert: res.alert!,
          distanceKm: res.distanceKm ?? chosenKm,
          role: res.role ?? profile.role,
        );
      }
    }

    if (context.mounted) {
      final threshold = profile.role == AppRole.hospital
          ? AppConfig.hospitalAlertRadiusKm
          : AppConfig.userAlertRadiusKm;
      final willAlarm = chosenKm <= threshold;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            willAlarm
                ? 'Test alert injected at ${chosenKm.toInt()} km -> Alarm triggered!'
                : 'Test alert injected at ${chosenKm.toInt()} km -> Saved as Out of range.',
          ),
        ),
      );
    }
  }

  Future<void> _showHospitalAckDialog(
    BuildContext context,
    WidgetRef ref,
    AlertAck ack,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(
          Icons.local_hospital,
          color: Colors.green,
          size: 40,
        ),
        title: const Text('Alert Acknowledged by Hospital'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              ack.hospital,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 17,
              ),
            ),
            const SizedBox(height: 8),
            Text('Alert ID: ${ack.id}', style: const TextStyle(fontSize: 13)),
            if (ack.registrationId != null && ack.registrationId!.isNotEmpty)
              Text(
                'Reg ID: ${ack.registrationId}',
                style: const TextStyle(fontSize: 13),
              ),
            if (ack.emergencyType != null && ack.emergencyType!.isNotEmpty)
              Text(
                'Facility: ${ack.emergencyType}',
                style: const TextStyle(fontSize: 13),
              ),
            if (ack.ambulanceCount != null)
              Text(
                'Ambulances: ${ack.ambulanceCount}',
                style: const TextStyle(fontSize: 13),
              ),
            if ((ack.address != null && ack.address!.isNotEmpty) ||
                (ack.city != null && ack.city!.isNotEmpty))
              Text(
                'Address: ${[ack.address, ack.city].where((e) => e != null && e.isNotEmpty).join(", ")}',
                style: const TextStyle(fontSize: 13),
              ),
            if (ack.phone != null && ack.phone!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Phone: ${ack.phone}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
        actions: [
          if (ack.phone != null && ack.phone!.isNotEmpty)
            OutlinedButton.icon(
              onPressed: () {
                launchUrl(Uri(scheme: 'tel', path: ack.phone!.trim()));
              },
              icon: const Icon(Icons.call),
              label: const Text('Call Hospital'),
            ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    ref.read(lastAcknowledgedAlertProvider.notifier).state = null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profileAsync = ref.watch(activeProfileProvider);
    final mqttStatus = ref.watch(mqttStatusProvider);
    final brokerSettings = ref.watch(brokerSettingsProvider).valueOrNull;

    ref.listen<AlertAck?>(lastAcknowledgedAlertProvider, (prev, next) {
      if (next != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) {
            _showHospitalAckDialog(context, ref, next);
          }
        });
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: const Text('Accident Alert'),
        actions: [
          if (profileAsync.valueOrNull != null)
            IconButton(
              tooltip: 'Logout',
              icon: const Icon(Icons.logout),
              onPressed: () => _confirmLogout(context, ref),
            ),
          IconButton(
            tooltip: 'Alert History',
            icon: const Icon(Icons.history),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const HistoryScreen()),
            ),
          ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
        ],
      ),
      body: profileAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error: $e')),
        data: (profile) {
          if (profile == null) {
            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                const SizedBox(height: 12),
                const Icon(
                  Icons.emergency_share,
                  size: 64,
                  color: Colors.red,
                ),
                const SizedBox(height: 16),
                const Text(
                  'Welcome to Accident Alert',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  'Register a new account or log in to monitor LoRa/MQTT accident alerts.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey.shade700),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const LoginScreen()),
                  ),
                  icon: const Icon(Icons.login),
                  label: const Text('Already Registered? Login'),
                ),
                const SizedBox(height: 24),
                const Text(
                  'Or Register New Account:',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                ),
                const SizedBox(height: 12),
                _RoleCard(
                  icon: Icons.person,
                  title: 'I am a User',
                  subtitle:
                      'Uses live phone GPS (balanced ~15s). Alarms within 5.0 km.',
                  color: Colors.blue,
                  onTap: () => _selectRole(context, ref, AppRole.user),
                ),
                const SizedBox(height: 14),
                _RoleCard(
                  icon: Icons.local_hospital,
                  title: 'I am a Hospital',
                  subtitle:
                      'Full hospital profile + fixed coordinates. Alarms within 10.0 km.',
                  color: Colors.red,
                  onTap: () => _selectRole(context, ref, AppRole.hospital),
                ),
              ],
            );
          }

          final chipColor = switch (mqttStatus.phase) {
            MqttConnectionPhase.connected => Colors.green,
            MqttConnectionPhase.connecting => Colors.orange,
            MqttConnectionPhase.disconnected => Colors.red,
          };
          final chipLabel = switch (mqttStatus.phase) {
            MqttConnectionPhase.connected => 'Connected',
            MqttConnectionPhase.connecting => 'Connecting',
            MqttConnectionPhase.disconnected => 'Disconnected',
          };
          final lastMsgText = mqttStatus.lastMessageAt != null
              ? DateFormat('HH:mm:ss').format(mqttStatus.lastMessageAt!)
              : 'None yet';

          final threshold = profile.role == AppRole.hospital
              ? AppConfig.hospitalAlertRadiusKm
              : AppConfig.userAlertRadiusKm;
          final rootTopic = brokerSettings?.rootTopic ?? AppConfig.rootTopic;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Chip(
                            avatar: CircleAvatar(
                              backgroundColor: chipColor,
                              radius: 6,
                            ),
                            label: Text(
                              chipLabel,
                              style: TextStyle(
                                color: chipColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            backgroundColor: chipColor.withValues(alpha: 0.12),
                          ),
                          const Spacer(),
                          Text(
                            'Last msg: $lastMsgText',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey.shade700,
                            ),
                          ),
                        ],
                      ),
                      const Divider(height: 24),
                      Text(
                        '${profile.role.label}: ${profile.displayName}',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Alert radius: ${threshold.toStringAsFixed(1)} km (Built-in)',
                        style: TextStyle(color: Colors.grey.shade700),
                      ),
                      if (profile.role == AppRole.hospital &&
                          profile.hospitalProfile != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Reg ID: ${profile.hospitalProfile!.registrationId} • '
                          '${profile.hospitalProfile!.emergencyType}',
                          style: const TextStyle(fontSize: 13),
                        ),
                        Text(
                          'Ambulances: ${profile.hospitalProfile!.ambulanceCount} • '
                          'ICU/Trauma: ${profile.hospitalProfile!.hasIcuAndTrauma ? "Yes" : "No"}',
                          style: const TextStyle(fontSize: 13),
                        ),
                        Text(
                          '${profile.hospitalProfile!.address}, ${profile.hospitalProfile!.city}',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade700,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: mqttStatus.isServiceRunning
                                ? Colors.red.shade700
                                : Colors.green.shade700,
                          ),
                          onPressed: () async {
                            if (mqttStatus.isServiceRunning) {
                              await ref
                                  .read(mqttStatusProvider.notifier)
                                  .stopMonitoring();
                            } else {
                              await ref
                                  .read(mqttStatusProvider.notifier)
                                  .startMonitoring();
                            }
                          },
                          icon: Icon(
                            mqttStatus.isServiceRunning
                                ? Icons.stop_circle
                                : Icons.play_circle,
                          ),
                          label: Text(
                            mqttStatus.isServiceRunning
                                ? 'Stop Background Monitoring'
                                : 'Start Background Monitoring',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _MqttxInfoCard(
                profile: profile,
                alertTopic: AppConfig.alertTopic(rootTopic),
              ),
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.science, color: Colors.deepPurple),
                  title: const Text('Test alert (Local)'),
                  subtitle: const Text(
                    'Simulate an accident at 2 km, 7 km, or 12 km locally',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _showTestAlertDialog(context, ref, profile),
                ),
              ),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.security, color: Colors.orange),
                  title: const Text('Permissions & Battery'),
                  subtitle: const Text(
                    'Location, background GPS, notifications, battery exemption',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const PermissionsScreen(),
                    ),
                  ),
                ),
              ),
              Card(
                child: ListTile(
                  leading: const Icon(Icons.history, color: Colors.blue),
                  title: const Text('Alert History'),
                  subtitle: const Text('View recent alarmed & out-of-range events'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const HistoryScreen()),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _MqttxInfoCard extends ConsumerWidget {
  final ActiveProfile profile;
  final String alertTopic;

  const _MqttxInfoCard({
    required this.profile,
    required this.alertTopic,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder<({double lat, double lng, DateTime? updatedAt})?>(
      future: ref.read(profileRepositoryProvider).getLastKnownLocation(),
      builder: (context, snapshot) {
        final double? lat;
        final double? lng;
        if (profile.role == AppRole.hospital &&
            profile.hospitalProfile != null) {
          lat = profile.hospitalProfile!.latitude;
          lng = profile.hospitalProfile!.longitude;
        } else {
          lat = snapshot.data?.lat;
          lng = snapshot.data?.lng;
        }

        final coordStr = (lat != null && lng != null)
            ? '${lat.toStringAsFixed(6)}, ${lng.toStringAsFixed(6)}'
            : 'Waiting for GPS fix...';

        return Card(
          color: Colors.blueGrey.shade50,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'MQTTX Live Testing Info',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
                const SizedBox(height: 6),
                Text(
                  'Topic: $alertTopic',
                  style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Your Coords: $coordStr',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    if (lat != null && lng != null)
                      TextButton.icon(
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: coordStr));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Coordinates copied for MQTTX!'),
                            ),
                          );
                        },
                        icon: const Icon(Icons.copy, size: 16),
                        label: const Text('Copy'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RoleCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  const _RoleCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 2,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: color.withValues(alpha: 0.14),
                child: Icon(icon, size: 30, color: color),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(color: Colors.grey.shade700),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.arrow_forward_ios, size: 16),
            ],
          ),
        ),
      ),
    );
  }
}
