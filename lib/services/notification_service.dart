import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import '../models/accident_alert.dart';
import '../models/user_role.dart';
import '../utils/logger.dart';

class NotificationService {
  static const String monitoringChannelId = 'accident_monitoring_channel';
  static const String alarmChannelId = 'accident_alarm_channel';
  static const int monitoringNotificationId = 888;
  static const int alarmNotificationId = 999;

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  Future<void> initialize({
    void Function(String? payload)? onNotificationTap,
  }) async {
    if (_initialized) return;

    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const initSettings = InitializationSettings(android: androidInit);

      await _plugin.initialize(
        initSettings,
        onDidReceiveNotificationResponse: (details) {
          if (details.actionId == 'stop_alarm') {
            cancelAlarmNotification();
            onNotificationTap?.call('__STOP_ALARM__');
            return;
          }
          onNotificationTap?.call(details.payload);
        },
      );

      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

      if (androidPlugin != null) {
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            monitoringChannelId,
            'Accident Monitoring Service',
            description: 'Keeps MQTT accident monitoring active in background.',
            importance: Importance.low,
            playSound: false,
            enableVibration: false,
          ),
        );

        await androidPlugin.createNotificationChannel(
          AndroidNotificationChannel(
            alarmChannelId,
            'Accident Emergency Alarms',
            description: 'High-priority full-screen alerts for nearby accidents.',
            importance: Importance.max,
            playSound: true,
            enableVibration: true,
            vibrationPattern: Int64List.fromList([0, 800, 300, 800, 300, 800]),
            audioAttributesUsage: AudioAttributesUsage.alarm,
          ),
        );
      }

      _initialized = true;
      AppLogger.info('NotificationService', 'Initialized notification channels');
    } catch (e, st) {
      AppLogger.error('NotificationService', 'Init failed', e, st);
    }
  }

  Future<void> showFullScreenAlarmNotification({
    required AccidentAlert alert,
    required double distanceKm,
    required AppRole role,
  }) async {
    try {
      await initialize();
      final distText = distanceKm.toStringAsFixed(1);
      final title = role == AppRole.hospital
          ? 'Accident within your area ($distText km). Prepare emergency team.'
          : 'Accident near you ($distText km)';

      final body =
          'Vehicle: ${alert.vehicle} • Speed: ${alert.speed.toStringAsFixed(0)} km/h';

      final payload = jsonEncode({
        'alert': alert.toJson(),
        'distanceKm': distanceKm,
        'role': role.name,
      });

      final androidDetails = AndroidNotificationDetails(
        alarmChannelId,
        'Accident Emergency Alarms',
        channelDescription:
            'High-priority full-screen alerts for nearby accidents.',
        importance: Importance.max,
        priority: Priority.max,
        fullScreenIntent: true,
        category: AndroidNotificationCategory.alarm,
        visibility: NotificationVisibility.public,
        ongoing: true,
        autoCancel: false,
        playSound: true,
        enableVibration: true,
        vibrationPattern: Int64List.fromList([0, 800, 300, 800, 300, 800]),
        audioAttributesUsage: AudioAttributesUsage.alarm,
        ticker: title,
        actions: const [
          AndroidNotificationAction(
            'stop_alarm',
            'Stop Alarm',
            showsUserInterface: true,
            cancelNotification: true,
          ),
        ],
      );

      await _plugin.show(
        alarmNotificationId,
        title,
        body,
        NotificationDetails(android: androidDetails),
        payload: payload,
      );
      AppLogger.info(
        'NotificationService',
        'Full-screen alarm notification shown for ${alert.id}',
      );
    } catch (e, st) {
      AppLogger.error(
        'NotificationService',
        'Failed to show alarm notification',
        e,
        st,
      );
    }
  }

  Future<void> cancelAlarmNotification() async {
    try {
      await _plugin.cancel(alarmNotificationId);
    } catch (e) {
      AppLogger.warn('NotificationService', 'Failed to cancel alarm notification: $e');
    }
  }

  Future<NotificationAppLaunchDetails?> getLaunchDetails() async {
    return _plugin.getNotificationAppLaunchDetails();
  }
}
