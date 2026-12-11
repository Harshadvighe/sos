import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/accident_alert.dart';
import '../models/broker_settings.dart';
import '../models/user_role.dart';
import '../repositories/alert_history_repository.dart';
import '../repositories/profile_repository.dart';
import '../repositories/settings_repository.dart';
import '../services/background_service.dart';
import '../services/location_service.dart';
import '../services/mqtt_service.dart';

final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('sharedPreferencesProvider must be overridden');
});

final profileRepositoryProvider = Provider<ProfileRepository>((ref) {
  return SharedPreferencesProfileRepository(ref.watch(sharedPreferencesProvider));
});

final historyRepositoryProvider = Provider<AlertHistoryRepository>((ref) {
  return SharedPreferencesAlertHistoryRepository(
    ref.watch(sharedPreferencesProvider),
  );
});

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return SharedPreferencesSettingsRepository(
    ref.watch(sharedPreferencesProvider),
  );
});

final locationServiceProvider = Provider<LocationService>((ref) {
  return LocationService();
});

class ActiveProfileNotifier extends AsyncNotifier<ActiveProfile?> {
  @override
  Future<ActiveProfile?> build() async {
    return ref.read(profileRepositoryProvider).getActiveProfile();
  }

  Future<void> saveUserProfile(UserProfile profile) async {
    final repo = ref.read(profileRepositoryProvider);
    await repo.saveUserProfile(profile);
    state = AsyncData(await repo.getActiveProfile());
    BackgroundServiceController.reconnectMqtt();
  }

  Future<void> saveHospitalProfile(HospitalProfile profile) async {
    final repo = ref.read(profileRepositoryProvider);
    await repo.saveHospitalProfile(profile);
    state = AsyncData(await repo.getActiveProfile());
    BackgroundServiceController.reconnectMqtt();
  }

  Future<void> switchRole(AppRole role) async {
    final repo = ref.read(profileRepositoryProvider);
    await repo.switchRole(role);
    state = AsyncData(await repo.getActiveProfile());
    BackgroundServiceController.reconnectMqtt();
  }

  Future<bool> login({
    required AppRole role,
    required String phone,
    required String password,
  }) async {
    final repo = ref.read(profileRepositoryProvider);
    final ok = await repo.login(role: role, phone: phone, password: password);
    if (ok) {
      state = AsyncData(await repo.getActiveProfile());
      BackgroundServiceController.reconnectMqtt();
    }
    return ok;
  }

  Future<void> logout() async {
    await ref.read(mqttStatusProvider.notifier).stopMonitoring();
    ref.read(activeAlarmProvider.notifier).state = null;
    await ref.read(profileRepositoryProvider).logout();
    state = const AsyncData(null);
  }

  Future<void> refresh() async {
    state = AsyncData(await ref.read(profileRepositoryProvider).getActiveProfile());
  }
}

final activeProfileProvider =
    AsyncNotifierProvider<ActiveProfileNotifier, ActiveProfile?>(
  ActiveProfileNotifier.new,
);

class BrokerSettingsNotifier extends AsyncNotifier<BrokerSettings> {
  @override
  Future<BrokerSettings> build() async {
    return ref.read(settingsRepositoryProvider).getBrokerSettings();
  }

  Future<void> save(BrokerSettings settings) async {
    await ref.read(settingsRepositoryProvider).saveBrokerSettings(settings);
    state = AsyncData(settings);
    BackgroundServiceController.reconnectMqtt();
  }

  Future<void> reset() async {
    await ref.read(settingsRepositoryProvider).resetBrokerSettings();
    final defaults = BrokerSettings.fromConfig();
    state = AsyncData(defaults);
    BackgroundServiceController.reconnectMqtt();
  }
}

final brokerSettingsProvider =
    AsyncNotifierProvider<BrokerSettingsNotifier, BrokerSettings>(
  BrokerSettingsNotifier.new,
);

class AlertHistoryNotifier extends AsyncNotifier<List<AlertHistoryItem>> {
  StreamSubscription<Map<String, dynamic>?>? _sub;

  @override
  Future<List<AlertHistoryItem>> build() async {
    _sub?.cancel();
    _sub = BackgroundServiceController.onHistoryUpdated.listen((_) {
      reload();
    });
    ref.onDispose(() => _sub?.cancel());
    return ref.read(historyRepositoryProvider).getHistory();
  }

  Future<void> reload() async {
    state = AsyncData(await ref.read(historyRepositoryProvider).getHistory());
  }

  Future<void> clear() async {
    await ref.read(historyRepositoryProvider).clearHistory();
    state = const AsyncData([]);
  }
}

final alertHistoryProvider =
    AsyncNotifierProvider<AlertHistoryNotifier, List<AlertHistoryItem>>(
  AlertHistoryNotifier.new,
);

class MqttStatusState {
  final bool isServiceRunning;
  final MqttConnectionPhase phase;
  final DateTime? lastMessageAt;

  const MqttStatusState({
    required this.isServiceRunning,
    required this.phase,
    this.lastMessageAt,
  });

  MqttStatusState copyWith({
    bool? isServiceRunning,
    MqttConnectionPhase? phase,
    DateTime? lastMessageAt,
  }) {
    return MqttStatusState(
      isServiceRunning: isServiceRunning ?? this.isServiceRunning,
      phase: phase ?? this.phase,
      lastMessageAt: lastMessageAt ?? this.lastMessageAt,
    );
  }
}

class MqttStatusNotifier extends Notifier<MqttStatusState> {
  StreamSubscription<Map<String, dynamic>?>? _sub;

  @override
  MqttStatusState build() {
    _sub?.cancel();
    _sub = BackgroundServiceController.onStatusUpdate.listen((event) {
      if (event == null) return;
      final phaseName = event['phase'] as String?;
      final phase = MqttConnectionPhase.values.firstWhere(
        (e) => e.name == phaseName,
        orElse: () => MqttConnectionPhase.disconnected,
      );
      final tsRaw = event['lastMessageAt'] as String?;
      state = state.copyWith(
        isServiceRunning: true,
        phase: phase,
        lastMessageAt: tsRaw != null ? DateTime.tryParse(tsRaw) : state.lastMessageAt,
      );
    });
    ref.onDispose(() => _sub?.cancel());
    _syncRunningState();
    return const MqttStatusState(
      isServiceRunning: false,
      phase: MqttConnectionPhase.disconnected,
    );
  }

  Future<void> _syncRunningState() async {
    final running = await BackgroundServiceController.isRunning();
    state = state.copyWith(isServiceRunning: running);
    if (running) {
      BackgroundServiceController.requestStatus();
    }
  }

  Future<void> startMonitoring() async {
    if (state.phase == MqttConnectionPhase.disconnected) {
      state = state.copyWith(
        isServiceRunning: true,
        phase: MqttConnectionPhase.connecting,
      );
    }
    await BackgroundServiceController.start();
    BackgroundServiceController.requestStatus();
  }

  Future<void> stopMonitoring() async {
    BackgroundServiceController.stop();
    state = state.copyWith(
      isServiceRunning: false,
      phase: MqttConnectionPhase.disconnected,
    );
  }
}

final mqttStatusProvider =
    NotifierProvider<MqttStatusNotifier, MqttStatusState>(
  MqttStatusNotifier.new,
);

class ActiveAlarmPayload {
  final AccidentAlert alert;
  final double distanceKm;
  final AppRole role;
  final AlertAck? ackDetails;

  const ActiveAlarmPayload({
    required this.alert,
    required this.distanceKm,
    required this.role,
    this.ackDetails,
  });

  ActiveAlarmPayload copyWith({AlertAck? ackDetails}) {
    return ActiveAlarmPayload(
      alert: alert,
      distanceKm: distanceKm,
      role: role,
      ackDetails: ackDetails ?? this.ackDetails,
    );
  }
}

final activeAlarmProvider = StateProvider<ActiveAlarmPayload?>((ref) => null);
final alarmSilencedProvider = StateProvider<bool>((ref) => false);
final lastAcknowledgedAlertProvider = StateProvider<AlertAck?>((ref) => null);
