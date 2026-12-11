import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'models/accident_alert.dart';
import 'models/user_role.dart';
import 'providers/app_providers.dart';
import 'services/background_service.dart';
import 'services/notification_service.dart';
import 'ui/screens/alarm_screen.dart';
import 'ui/screens/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final prefs = await SharedPreferences.getInstance();
  await BackgroundServiceController.initializeService();

  ActiveAlarmPayload? initialAlarm;
  final notificationService = NotificationService();
  final launchDetails = await notificationService.getLaunchDetails();
  if (launchDetails?.didNotificationLaunchApp == true &&
      launchDetails?.notificationResponse?.payload != null) {
    initialAlarm = _parseNotificationPayload(
      launchDetails!.notificationResponse!.payload!,
    );
  }

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        if (initialAlarm != null)
          activeAlarmProvider.overrideWith((ref) => initialAlarm),
      ],
      child: AccidentAlertApp(notificationService: notificationService),
    ),
  );
}

ActiveAlarmPayload? _parseNotificationPayload(String raw) {
  try {
    final map = jsonDecode(raw) as Map<String, dynamic>;
    final alert = AccidentAlert.fromJson(map['alert'] as Map<String, dynamic>);
    final dist = (map['distanceKm'] as num).toDouble();
    final role = AppRole.fromString(map['role'] as String?) ?? AppRole.user;
    return ActiveAlarmPayload(alert: alert, distanceKm: dist, role: role);
  } catch (_) {
    return null;
  }
}

class AccidentAlertApp extends ConsumerStatefulWidget {
  final NotificationService notificationService;

  const AccidentAlertApp({super.key, required this.notificationService});

  @override
  ConsumerState<AccidentAlertApp> createState() => _AccidentAlertAppState();
}

class _AccidentAlertAppState extends ConsumerState<AccidentAlertApp> {
  static const _hardwareKeyChannel = MethodChannel(
    'com.accidentalert/hardware_keys',
  );
  StreamSubscription<Map<String, dynamic>?>? _alarmSub;
  StreamSubscription<Map<String, dynamic>?>? _cancelSub;
  StreamSubscription<Map<String, dynamic>?>? _ackSub;

  @override
  void initState() {
    super.initState();

    widget.notificationService.initialize(
      onNotificationTap: (payload) {
        if (payload == null) return;
        if (payload == '__STOP_ALARM__') {
          BackgroundServiceController.silenceAlarm();
          ref.read(alarmSilencedProvider.notifier).state = true;
          return;
        }
        final parsed = _parseNotificationPayload(payload);
        if (parsed != null) {
          ref.read(activeAlarmProvider.notifier).state = parsed;
        }
      },
    );

    _hardwareKeyChannel.setMethodCallHandler((call) async {
      if (call.method == 'volume_pressed' &&
          ref.read(activeAlarmProvider) != null) {
        BackgroundServiceController.silenceAlarm();
        ref.read(alarmSilencedProvider.notifier).state = true;
      }
    });

    _alarmSub = BackgroundServiceController.onAlarmTriggered.listen((event) {
      if (event == null) return;
      try {
        final alert = AccidentAlert.fromJson(
          Map<String, dynamic>.from(event['alert'] as Map),
        );
        final dist = (event['distanceKm'] as num).toDouble();
        final role =
            AppRole.fromString(event['role'] as String?) ?? AppRole.user;

        ref.read(alarmSilencedProvider.notifier).state = false;
        ref.read(activeAlarmProvider.notifier).state = ActiveAlarmPayload(
          alert: alert,
          distanceKm: dist,
          role: role,
        );
      } catch (_) {}
    });

    _cancelSub = BackgroundServiceController.onAlarmCancelled.listen((event) {
      final cancelledId = event?['id'] as String?;
      final current = ref.read(activeAlarmProvider);
      if (current != null && current.alert.id == cancelledId) {
        ref.read(alarmSilencedProvider.notifier).state = false;
        ref.read(activeAlarmProvider.notifier).state = null;
      }
    });

    _ackSub = BackgroundServiceController.onAlarmAcknowledged.listen((event) {
      if (event == null || event['ack'] == null) return;
      try {
        final ack = AlertAck.fromJson(
          Map<String, dynamic>.from(event['ack'] as Map),
        );
        final current = ref.read(activeAlarmProvider);
        if (current != null && current.alert.id == ack.id) {
          ref.read(alarmSilencedProvider.notifier).state = false;
          ref.read(activeAlarmProvider.notifier).state = null;
        }
        ref.read(lastAcknowledgedAlertProvider.notifier).state = ack;
      } catch (_) {}
    });
  }

  @override
  void dispose() {
    _alarmSub?.cancel();
    _cancelSub?.cancel();
    _ackSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeAlarm = ref.watch(activeAlarmProvider);

    return MaterialApp(
      title: 'Accident Alert',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.red,
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      home: activeAlarm != null
          ? AlarmScreen(payload: activeAlarm)
          : const HomeScreen(),
    );
  }
}
