import 'dart:async';
import 'dart:ui';
import 'package:flutter/widgets.dart';
import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/app_config.dart';
import '../models/accident_alert.dart';
import '../models/user_role.dart';
import '../repositories/alert_history_repository.dart';
import '../repositories/profile_repository.dart';
import '../repositories/settings_repository.dart';
import '../utils/logger.dart';
import 'alarm_service.dart';
import 'alert_processor.dart';
import 'location_service.dart';
import 'mqtt_service.dart';
import 'notification_service.dart';

class BackgroundServiceController {
  static final FlutterBackgroundService _service = FlutterBackgroundService();

  static Future<void> initializeService() async {
    final notificationService = NotificationService();
    await notificationService.initialize();

    await _service.configure(
      androidConfiguration: AndroidConfiguration(
        onStart: onStart,
        autoStart: false,
        autoStartOnBoot: false,
        isForegroundMode: true,
        notificationChannelId: NotificationService.monitoringChannelId,
        initialNotificationTitle: 'Accident Alert',
        initialNotificationContent: 'Monitoring for accidents',
        foregroundServiceNotificationId:
            NotificationService.monitoringNotificationId,
        foregroundServiceTypes: [
          AndroidForegroundType.location,
          AndroidForegroundType.dataSync,
        ],
      ),
      iosConfiguration: IosConfiguration(
        autoStart: false,
        onForeground: onStart,
      ),
    );
  }

  static Future<bool> isRunning() => _service.isRunning();

  static Future<void> start() async {
    final running = await _service.isRunning();
    if (!running) {
      await _service.startService();
    }
  }

  static void stop() {
    _service.invoke('stop_service');
  }

  static void reconnectMqtt() {
    _service.invoke('reconnect_mqtt');
  }

  static void requestStatus() {
    _service.invoke('request_status');
  }

  static void acknowledgeAlarm(String alertId, {String? hospitalName}) {
    _service.invoke('ack_alarm', {
      'alertId': alertId,
      'hospitalName': hospitalName,
    });
  }

  static void silenceAlarm() {
    _service.invoke('silence_alarm');
  }

  static void injectTestAlert(String rawJson) {
    _service.invoke('inject_test_alert', {'rawJson': rawJson});
  }

  static Stream<Map<String, dynamic>?> get onStatusUpdate =>
      _service.on('status_update');

  static Stream<Map<String, dynamic>?> get onAlarmTriggered =>
      _service.on('alarm_triggered');

  static Stream<Map<String, dynamic>?> get onAlarmCancelled =>
      _service.on('alarm_cancelled');

  static Stream<Map<String, dynamic>?> get onAlarmAcknowledged =>
      _service.on('alarm_acknowledged');

  static Stream<Map<String, dynamic>?> get onHistoryUpdated =>
      _service.on('history_updated');
}

@pragma('vm:entry-point')
void onStart(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();
  WidgetsFlutterBinding.ensureInitialized();

  AppLogger.info('BackgroundService', 'Foreground service started');

  final prefs = await SharedPreferences.getInstance();
  final profileRepo = SharedPreferencesProfileRepository(prefs);
  final historyRepo = SharedPreferencesAlertHistoryRepository(prefs);
  final settingsRepo = SharedPreferencesSettingsRepository(prefs);

  final alarmService = AlarmService();
  final notificationService = NotificationService();
  await notificationService.initialize();
  final locationService = LocationService();
  final mqttService = MqttService();

  final processor = AlertProcessor(
    profileRepo: profileRepo,
    historyRepo: historyRepo,
    alarmService: alarmService,
    notificationService: notificationService,
    locationService: locationService,
  );

  void emitStatus() {
    service.invoke('status_update', {
      'phase': mqttService.currentPhase.name,
      'lastMessageAt': mqttService.lastMessageAt?.toIso8601String(),
    });
  }

  Future<void> connectWithCurrentSettings() async {
    final settings = await settingsRepo.getBrokerSettings();
    final clientId = await settingsRepo.getOrCreateClientId();
    await mqttService.connect(settings: settings, clientId: clientId);
    emitStatus();
  }

  Future<void> syncGpsLoop() async {
    final profile = await profileRepo.getActiveProfile();
    if (profile?.role == AppRole.user) {
      final pos = await locationService.getCurrentBalancedLocation();
      if (pos != null) {
        await profileRepo.saveLastKnownLocation(pos.lat, pos.lng);
      }
      locationService.startPeriodicUpdates(
        onLocation: (lat, lng) {
          profileRepo.saveLastKnownLocation(lat, lng);
        },
      );
    } else {
      await locationService.stopPeriodicUpdates();
    }
  }

  mqttService.statusStream.listen((phase) {
    emitStatus();
    if (service is AndroidServiceInstance) {
      final statusLabel = switch (phase) {
        MqttConnectionPhase.connected => 'Connected • Monitoring for accidents',
        MqttConnectionPhase.connecting => 'Connecting to broker...',
        MqttConnectionPhase.disconnected => 'Disconnected • Reconnecting...',
      };
      service.setForegroundNotificationInfo(
        title: 'Accident Alert',
        content: statusLabel,
      );
    }
  });

  mqttService.messageStream.listen((msg) async {
    emitStatus();
    final settings = await settingsRepo.getBrokerSettings();
    final root = settings.rootTopic;

    if (msg.topic == AppConfig.alertTopic(root)) {
      final res = await processor.processAlertPayload(msg.payload);
      service.invoke('history_updated');
      if (res.triggeredAlarm && res.alert != null) {
        service.invoke('alarm_triggered', {
          'alert': res.alert!.toJson(),
          'distanceKm': res.distanceKm,
          'role': res.role?.name ?? 'user',
        });
      }
    } else if (msg.topic == AppConfig.cancelTopic(root)) {
      final cancelledId = await processor.processCancelPayload(msg.payload);
      if (cancelledId != null) {
        service.invoke('alarm_cancelled', {'id': cancelledId});
        service.invoke('history_updated');
      }
    } else if (msg.topic == AppConfig.alertAckTopic(root)) {
      final ack = await processor.processAckPayload(msg.payload);
      if (ack != null) {
        service.invoke('alarm_acknowledged', {'ack': ack.toJson()});
        service.invoke('history_updated');
      }
    }
  });

  // Periodic GPS fallback timer (~15s) in case the device is stationary and
  // distanceFilter doesn't fire, keeping User coordinates fresh.
  final gpsTimer = Timer.periodic(
    const Duration(seconds: AppConfig.gpsIntervalSeconds),
    (_) async {
      final profile = await profileRepo.getActiveProfile();
      if (profile?.role == AppRole.user) {
        final pos = await locationService.getCurrentBalancedLocation();
        if (pos != null) {
          await profileRepo.saveLastKnownLocation(pos.lat, pos.lng);
        }
      }
    },
  );

  service.on('request_status').listen((_) {
    emitStatus();
  });

  service.on('reconnect_mqtt').listen((_) async {
    await syncGpsLoop();
    await connectWithCurrentSettings();
  });

  service.on('silence_alarm').listen((_) async {
    await alarmService.stopAlarm();
    await notificationService.cancelAlarmNotification();
    AppLogger.info('BackgroundService', 'Alarm silenced by user');
  });

  service.on('ack_alarm').listen((event) async {
    final alertId = event?['alertId'] as String?;
    final hospitalName = event?['hospitalName'] as String?;
    await alarmService.stopAlarm();
    await notificationService.cancelAlarmNotification();
    if (alertId != null &&
        alertId.isNotEmpty &&
        hospitalName != null &&
        hospitalName.isNotEmpty) {
      final profile = await profileRepo.getActiveProfile();
      final hp = profile?.hospitalProfile;
      final ack = AlertAck(
        id: alertId,
        hospital: hp?.hospitalName ?? hospitalName,
        phone: hp?.phone,
        registrationId: hp?.registrationId,
        address: hp?.address,
        city: hp?.city,
        emergencyType: hp?.emergencyType,
        ambulanceCount: hp?.ambulanceCount,
        ts: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      );
      await historyRepo.updateStatus(
        alertId,
        AlertStatus.acknowledged,
        acknowledgedBy: ack.hospital,
        ackDetails: ack,
      );
      await mqttService.publishHospitalAck(ack);
      service.invoke('alarm_acknowledged', {'ack': ack.toJson()});
      service.invoke('history_updated');
    }
  });

  service.on('inject_test_alert').listen((event) async {
    final rawJson = event?['rawJson'] as String?;
    if (rawJson == null) return;
    final res = await processor.processAlertPayload(
      rawJson,
      bypassDedupe: true,
    );
    service.invoke('history_updated');
    if (res.triggeredAlarm && res.alert != null) {
      service.invoke('alarm_triggered', {
        'alert': res.alert!.toJson(),
        'distanceKm': res.distanceKm,
        'role': res.role?.name ?? 'user',
      });
    }
  });

  // Watchdog: if initial connect failed (e.g. offline at boot), retry every 10s.
  final mqttWatchdog = Timer.periodic(
    const Duration(seconds: 10),
    (_) async {
      if (mqttService.currentPhase == MqttConnectionPhase.disconnected) {
        await connectWithCurrentSettings();
      }
    },
  );

  service.on('stop_service').listen((_) async {
    gpsTimer.cancel();
    mqttWatchdog.cancel();
    await locationService.stopPeriodicUpdates();
    await mqttService.dispose();
    await alarmService.dispose();
    await service.stopSelf();
    AppLogger.info('BackgroundService', 'Foreground service stopped');
  });

  await connectWithCurrentSettings();
  await syncGpsLoop();
}
