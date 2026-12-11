import '../config/app_config.dart';
import '../models/accident_alert.dart';
import '../models/user_role.dart';
import '../repositories/alert_history_repository.dart';
import '../repositories/profile_repository.dart';
import '../utils/geo.dart';
import '../utils/logger.dart';
import 'alarm_service.dart';
import 'location_service.dart';
import 'notification_service.dart';

class AlertProcessResult {
  final bool triggeredAlarm;
  final AccidentAlert? alert;
  final double? distanceKm;
  final AppRole? role;

  const AlertProcessResult({
    required this.triggeredAlarm,
    this.alert,
    this.distanceKm,
    this.role,
  });
}

class AlertProcessor {
  final ProfileRepository profileRepo;
  final AlertHistoryRepository historyRepo;
  final AlarmService alarmService;
  final NotificationService notificationService;
  final LocationService locationService;

  AlertProcessor({
    required this.profileRepo,
    required this.historyRepo,
    required this.alarmService,
    required this.notificationService,
    required this.locationService,
  });

  Future<AlertProcessResult> processAlertPayload(
    String rawJson, {
    bool bypassDedupe = false,
  }) async {
    final alert = AccidentAlert.tryParse(rawJson);
    if (alert == null) {
      return const AlertProcessResult(triggeredAlarm: false);
    }

    if (!bypassDedupe && await historyRepo.hasProcessedId(alert.id)) {
      AppLogger.info('AlertProcessor', 'Duplicate alert ignored: ${alert.id}');
      return const AlertProcessResult(triggeredAlarm: false);
    }
    await historyRepo.recordProcessedId(alert.id);

    final profile = await profileRepo.getActiveProfile();
    if (profile == null) {
      AppLogger.warn('AlertProcessor', 'No active profile; saving as outOfRange');
      await historyRepo.addOrUpdateItem(
        AlertHistoryItem(
          alert: alert,
          distanceKm: null,
          status: AlertStatus.outOfRange,
        ),
      );
      return const AlertProcessResult(triggeredAlarm: false);
    }

    double? refLat;
    double? refLng;
    final double thresholdKm;

    if (profile.role == AppRole.hospital && profile.hospitalProfile != null) {
      refLat = profile.hospitalProfile!.latitude;
      refLng = profile.hospitalProfile!.longitude;
      thresholdKm = AppConfig.hospitalAlertRadiusKm;
    } else {
      thresholdKm = AppConfig.userAlertRadiusKm;
      final cached = await profileRepo.getLastKnownLocation();
      if (cached != null) {
        refLat = cached.lat;
        refLng = cached.lng;
      } else {
        final fresh = await locationService.getLastKnownOrCurrent();
        if (fresh != null) {
          refLat = fresh.lat;
          refLng = fresh.lng;
          await profileRepo.saveLastKnownLocation(fresh.lat, fresh.lng);
        }
      }
    }

    if (refLat == null || refLng == null) {
      AppLogger.warn(
        'AlertProcessor',
        'No coordinates available for ${profile.role.name}; saving outOfRange',
      );
      await historyRepo.addOrUpdateItem(
        AlertHistoryItem(
          alert: alert,
          distanceKm: null,
          status: AlertStatus.outOfRange,
        ),
      );
      return const AlertProcessResult(triggeredAlarm: false);
    }

    final distanceKm = haversineDistanceKm(refLat, refLng, alert.lat, alert.lng);
    final withinRange = distanceKm <= thresholdKm;

    final item = AlertHistoryItem(
      alert: alert,
      distanceKm: distanceKm,
      status: withinRange ? AlertStatus.alarmed : AlertStatus.outOfRange,
    );
    await historyRepo.addOrUpdateItem(item);

    if (withinRange) {
      AppLogger.info(
        'AlertProcessor',
        'ALARM TRIGGERED (${profile.role.name}): ${alert.id} at ${distanceKm.toStringAsFixed(2)} km',
      );
      await alarmService.startAlarm(alert.id);
      await notificationService.showFullScreenAlarmNotification(
        alert: alert,
        distanceKm: distanceKm,
        role: profile.role,
      );
      return AlertProcessResult(
        triggeredAlarm: true,
        alert: alert,
        distanceKm: distanceKm,
        role: profile.role,
      );
    }

    AppLogger.info(
      'AlertProcessor',
      'Out of range (${distanceKm.toStringAsFixed(2)} km > $thresholdKm km): ${alert.id}',
    );
    return AlertProcessResult(
      triggeredAlarm: false,
      alert: alert,
      distanceKm: distanceKm,
      role: profile.role,
    );
  }

  Future<String?> processCancelPayload(String rawJson) async {
    final cancel = AlertCancel.tryParse(rawJson);
    if (cancel == null) return null;

    if (alarmService.isRinging && alarmService.activeAlertId == cancel.id) {
      await alarmService.stopAlarm();
      await notificationService.cancelAlarmNotification();
      AppLogger.info('AlertProcessor', 'Stopped ringing alarm via cancel: ${cancel.id}');
    }

    await historyRepo.updateStatus(cancel.id, AlertStatus.cancelled);
    AppLogger.info('AlertProcessor', 'Marked ${cancel.id} as Cancelled by vehicle');
    return cancel.id;
  }

  Future<AlertAck?> processAckPayload(String rawJson) async {
    final ack = AlertAck.tryParse(rawJson);
    if (ack == null) return null;

    if (alarmService.isRinging && alarmService.activeAlertId == ack.id) {
      await alarmService.stopAlarm();
      await notificationService.cancelAlarmNotification();
      AppLogger.info(
        'AlertProcessor',
        'Stopped ringing alarm via hospital ack: ${ack.id}',
      );
    }

    await historyRepo.updateStatus(
      ack.id,
      AlertStatus.acknowledged,
      acknowledgedBy: ack.hospital,
      ackDetails: ack,
    );
    AppLogger.info(
      'AlertProcessor',
      'Marked ${ack.id} as Acknowledged by ${ack.hospital}',
    );
    return ack;
  }
}
