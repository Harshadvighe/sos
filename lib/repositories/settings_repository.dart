import 'dart:math';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/broker_settings.dart';

abstract class SettingsRepository {
  Future<BrokerSettings> getBrokerSettings();
  Future<void> saveBrokerSettings(BrokerSettings settings);
  Future<void> resetBrokerSettings();

  Future<String> getOrCreateClientId();
  Future<bool> isPublicBrokerNoticeDismissed();
  Future<void> dismissPublicBrokerNotice();
}

class SharedPreferencesSettingsRepository implements SettingsRepository {
  static const _keyBrokerSettings = 'broker_settings_override';
  static const _keyClientId = 'mqtt_unique_client_id';
  static const _keyPublicNoticeDismissed = 'public_broker_notice_dismissed';

  final SharedPreferences _prefs;

  SharedPreferencesSettingsRepository(this._prefs);

  @override
  Future<BrokerSettings> getBrokerSettings() async {
    await _prefs.reload();
    final raw = _prefs.getString(_keyBrokerSettings);
    if (raw == null || raw.isEmpty) {
      return BrokerSettings.fromConfig();
    }
    try {
      return BrokerSettings.fromJsonString(raw);
    } catch (_) {
      return BrokerSettings.fromConfig();
    }
  }

  @override
  Future<void> saveBrokerSettings(BrokerSettings settings) async {
    await _prefs.setString(_keyBrokerSettings, settings.toJsonString());
  }

  @override
  Future<void> resetBrokerSettings() async {
    await _prefs.remove(_keyBrokerSettings);
  }

  @override
  Future<String> getOrCreateClientId() async {
    await _prefs.reload();
    final existing = _prefs.getString(_keyClientId);
    if (existing != null && existing.isNotEmpty) {
      return existing;
    }
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final rng = Random.secure();
    final suffix = List.generate(
      8,
      (_) => chars[rng.nextInt(chars.length)],
    ).join();
    final clientId = 'acc_app_$suffix';
    await _prefs.setString(_keyClientId, clientId);
    return clientId;
  }

  @override
  Future<bool> isPublicBrokerNoticeDismissed() async {
    return _prefs.getBool(_keyPublicNoticeDismissed) ?? false;
  }

  @override
  Future<void> dismissPublicBrokerNotice() async {
    await _prefs.setBool(_keyPublicNoticeDismissed, true);
  }
}
