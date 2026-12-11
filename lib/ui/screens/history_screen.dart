import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../models/accident_alert.dart';
import '../../providers/app_providers.dart';

class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  Future<void> _openMap(BuildContext context, String url) async {
    final uri = Uri.parse(url);
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open Google Maps.')),
      );
    }
  }

  Color _statusColor(AlertStatus status) => switch (status) {
        AlertStatus.alarmed => Colors.red,
        AlertStatus.outOfRange => Colors.grey,
        AlertStatus.cancelled => Colors.orange,
        AlertStatus.acknowledged => Colors.green,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historyAsync = ref.watch(alertHistoryProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Alert History'),
        actions: [
          IconButton(
            tooltip: 'Clear history',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final confirm = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Clear Alert History?'),
                  content: const Text(
                    'This removes all locally stored alert records.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Clear'),
                    ),
                  ],
                ),
              );
              if (confirm == true) {
                await ref.read(alertHistoryProvider.notifier).clear();
              }
            },
          ),
        ],
      ),
      body: historyAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Error loading history: $e')),
        data: (items) {
          if (items.isEmpty) {
            return const Center(
              child: Text(
                'No alerts received yet.',
                style: TextStyle(color: Colors.grey, fontSize: 16),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: items.length,
            separatorBuilder: (context, index) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final item = items[index];
              final color = _statusColor(item.status);
              final distStr = item.distanceKm != null
                  ? '${item.distanceKm!.toStringAsFixed(1)} km'
                  : 'Distance unknown';
              final timeStr = DateFormat('dd MMM, HH:mm:ss').format(
                item.alert.receivedAt,
              );

              return Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: color.withValues(alpha: 0.15),
                    child: Icon(Icons.car_crash, color: color),
                  ),
                  title: Text(
                    '${item.alert.vehicle} • $distStr',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 4),
                      Text('Received: $timeStr'),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 8,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              item.acknowledgedBy != null &&
                                      item.status == AlertStatus.acknowledged
                                  ? 'Acknowledged (${item.acknowledgedBy})'
                                  : item.status.displayLabel,
                              style: TextStyle(
                                color: color,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (item.status == AlertStatus.acknowledged &&
                          item.ackDetails != null) ...[
                        const SizedBox(height: 6),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.green.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Dispatched: ${item.ackDetails!.hospital}'
                                '${item.ackDetails!.registrationId != null ? " (${item.ackDetails!.registrationId})" : ""}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12,
                                ),
                              ),
                              if (item.ackDetails!.phone != null &&
                                  item.ackDetails!.phone!.isNotEmpty)
                                Text(
                                  'Phone: ${item.ackDetails!.phone}',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              if (item.ackDetails!.emergencyType != null)
                                Text(
                                  '${item.ackDetails!.emergencyType}'
                                  '${item.ackDetails!.ambulanceCount != null ? " • ${item.ackDetails!.ambulanceCount} Ambulances" : ""}',
                                  style: const TextStyle(fontSize: 11),
                                ),
                              if (item.ackDetails!.address != null ||
                                  item.ackDetails!.city != null)
                                Text(
                                  [
                                    item.ackDetails!.address,
                                    item.ackDetails!.city,
                                  ]
                                      .where((e) => e != null && e.isNotEmpty)
                                      .join(', '),
                                  style: const TextStyle(fontSize: 11),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                  trailing: IconButton(
                    tooltip: 'Open in Google Maps',
                    icon: const Icon(Icons.map_outlined),
                    onPressed: () => _openMap(context, item.googleMapsUrl),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
