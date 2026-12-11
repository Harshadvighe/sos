import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../models/accident_alert.dart';
import '../../models/user_role.dart';
import '../../providers/app_providers.dart';
import '../../services/background_service.dart';

class AlarmScreen extends ConsumerWidget {
  final ActiveAlarmPayload payload;

  const AlarmScreen({super.key, required this.payload});

  Future<void> _openMaps(BuildContext context) async {
    final uri = Uri.parse(
      'https://www.google.com/maps?q=${payload.alert.lat},${payload.alert.lng}',
    );
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open Google Maps.')),
      );
    }
  }

  Future<void> _callContact(BuildContext context, String phone) async {
    final clean = phone.trim();
    if (clean.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No phone number available.')),
      );
      return;
    }
    final uri = Uri(scheme: 'tel', path: clean);
    final ok = await launchUrl(uri);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open phone dialer.')),
      );
    }
  }

  void _hospitalAcknowledgeAndDispatch(WidgetRef ref) {
    final profile = ref.read(activeProfileProvider).valueOrNull;
    final hospitalName =
        profile?.hospitalProfile?.hospitalName ?? 'Hospital';

    BackgroundServiceController.acknowledgeAlarm(
      payload.alert.id,
      hospitalName: hospitalName,
    );
    ref.read(alarmSilencedProvider.notifier).state = false;
    ref.read(activeAlarmProvider.notifier).state = null;
  }

  void _silenceAlarm(WidgetRef ref) {
    BackgroundServiceController.silenceAlarm();
    ref.read(alarmSilencedProvider.notifier).state = true;
  }

  void _dismissUserAlarm(WidgetRef ref) {
    BackgroundServiceController.silenceAlarm();
    ref.read(alarmSilencedProvider.notifier).state = false;
    ref.read(activeAlarmProvider.notifier).state = null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final distText = payload.distanceKm.toStringAsFixed(1);
    final isHospital = payload.role == AppRole.hospital;
    final title = isHospital
        ? 'Accident within your area ($distText km). Prepare emergency team.'
        : 'Accident near you ($distText km)';

    final receivedStr = DateFormat('dd MMM yyyy, HH:mm:ss').format(
      payload.alert.receivedAt,
    );
    final profile = ref.watch(activeProfileProvider).valueOrNull;
    final phone = profile?.phone ?? '';
    final isSilenced = ref.watch(alarmSilencedProvider);
    final ack = payload.ackDetails;

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: Colors.red.shade900,
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const SizedBox(height: 8),
              const Icon(
                Icons.warning_amber_rounded,
                size: 72,
                color: Colors.amberAccent,
              ),
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 18),
              Card(
                color: Colors.white.withValues(alpha: 0.12),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      _DetailRow(
                        label: 'Vehicle Number',
                        value: payload.alert.vehicle,
                      ),
                      _DetailRow(
                        label: 'Distance',
                        value: '$distText km',
                      ),
                      _DetailRow(
                        label: 'Received Time',
                        value: receivedStr,
                      ),
                      _DetailRow(
                        label: 'Speed',
                        value: '${payload.alert.speed.toStringAsFixed(1)} km/h',
                      ),
                      _DetailRow(
                        label: 'Coordinates',
                        value:
                            '${payload.alert.lat.toStringAsFixed(5)}, ${payload.alert.lng.toStringAsFixed(5)}',
                      ),
                    ],
                  ),
                ),
              ),
              if (ack != null) ...[
                const SizedBox(height: 14),
                _DispatchedHospitalBanner(
                  ack: ack,
                  onCallHospital: (p) => _callContact(context, p),
                ),
              ],
              const SizedBox(height: 24),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor:
                      isSilenced ? Colors.grey.shade700 : Colors.orange.shade800,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: isSilenced ? null : () => _silenceAlarm(ref),
                icon: Icon(
                  isSilenced ? Icons.volume_off : Icons.notifications_off,
                ),
                label: Text(
                  isSilenced
                      ? 'Alarm Sound Stopped'
                      : 'Stop Alarm Sound (or press Volume Down)',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.red.shade900,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: () => _openMaps(context),
                icon: const Icon(Icons.map),
                label: const Text(
                  'Open in Google Maps',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 12),
              if (isHospital) ...[
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.amberAccent,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: () => _hospitalAcknowledgeAndDispatch(ref),
                  icon: const Icon(Icons.local_hospital),
                  label: const Text(
                    'Acknowledge & Dispatch',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white70),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: () => _callContact(context, phone),
                      icon: const Icon(Icons.call),
                      label: const Text('Call'),
                    ),
                  ),
                  if (!isHospital) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.blueGrey.shade700,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        onPressed: () => _dismissUserAlarm(ref),
                        icon: const Icon(Icons.close),
                        label: const Text('Close'),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DispatchedHospitalBanner extends StatelessWidget {
  final AlertAck ack;
  final void Function(String phone) onCallHospital;

  const _DispatchedHospitalBanner({
    required this.ack,
    required this.onCallHospital,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.green.shade800,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.local_hospital, color: Colors.white),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Dispatched by: ${ack.hospital}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ),
              ],
            ),
            if (ack.registrationId != null &&
                ack.registrationId!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Reg ID: ${ack.registrationId}',
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ],
            if (ack.emergencyType != null && ack.emergencyType!.isNotEmpty) ...[
              Text(
                'Facility: ${ack.emergencyType}'
                '${ack.ambulanceCount != null ? " • Ambulances: ${ack.ambulanceCount}" : ""}',
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ],
            if ((ack.address != null && ack.address!.isNotEmpty) ||
                (ack.city != null && ack.city!.isNotEmpty)) ...[
              Text(
                'Address: ${[ack.address, ack.city].where((e) => e != null && e.isNotEmpty).join(", ")}',
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ],
            if (ack.phone != null && ack.phone!.isNotEmpty) ...[
              const SizedBox(height: 8),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.green.shade900,
                ),
                onPressed: () => onCallHospital(ack.phone!),
                icon: const Icon(Icons.call, size: 18),
                label: Text('Call Hospital: ${ack.phone}'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;

  const _DetailRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Colors.white70)),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
