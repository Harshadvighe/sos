import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/app_config.dart';
import '../models/accident_alert.dart';
import '../utils/logger.dart';

abstract class AlertHistoryRepository {
  Future<List<AlertHistoryItem>> getHistory();
  Future<void> addOrUpdateItem(AlertHistoryItem item);
  Future<void> updateStatus(
    String alertId,
    AlertStatus status, {
    String? acknowledgedBy,
    AlertAck? ackDetails,
  });
  Future<void> clearHistory();

  Future<bool> hasProcessedId(String id);
  Future<void> recordProcessedId(String id);
}

class SharedPreferencesAlertHistoryRepository
    implements AlertHistoryRepository {
  static const _keyHistory = 'alert_history_list';
  static const _keyDedupeIds = 'alert_dedupe_ids';

  final SharedPreferences _prefs;

  SharedPreferencesAlertHistoryRepository(this._prefs);

  @override
  Future<List<AlertHistoryItem>> getHistory() async {
    await _prefs.reload();
    final raw = _prefs.getString(_keyHistory);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((e) => AlertHistoryItem.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (e) {
      AppLogger.error('HistoryRepo', 'Failed to decode alert history', e);
      return [];
    }
  }

  @override
  Future<void> addOrUpdateItem(AlertHistoryItem item) async {
    final items = await getHistory();
    final idx = items.indexWhere((e) => e.alert.id == item.alert.id);
    if (idx >= 0) {
      items[idx] = item;
    } else {
      items.insert(0, item);
    }
    if (items.length > AppConfig.maxHistoryItems) {
      items.removeRange(AppConfig.maxHistoryItems, items.length);
    }
    await _prefs.setString(
      _keyHistory,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
  }

  @override
  Future<void> updateStatus(
    String alertId,
    AlertStatus status, {
    String? acknowledgedBy,
    AlertAck? ackDetails,
  }) async {
    final items = await getHistory();
    final idx = items.indexWhere((e) => e.alert.id == alertId);
    if (idx < 0) return;
    items[idx] = items[idx].copyWith(
      status: status,
      acknowledgedBy: acknowledgedBy,
      ackDetails: ackDetails,
    );
    await _prefs.setString(
      _keyHistory,
      jsonEncode(items.map((e) => e.toJson()).toList()),
    );
  }

  @override
  Future<void> clearHistory() async {
    await _prefs.remove(_keyHistory);
  }

  @override
  Future<bool> hasProcessedId(String id) async {
    await _prefs.reload();
    final ids = _prefs.getStringList(_keyDedupeIds) ?? const [];
    return ids.contains(id);
  }

  @override
  Future<void> recordProcessedId(String id) async {
    await _prefs.reload();
    final ids = List<String>.from(_prefs.getStringList(_keyDedupeIds) ?? []);
    ids.remove(id);
    ids.add(id);
    if (ids.length > AppConfig.maxDedupeIds) {
      ids.removeRange(0, ids.length - AppConfig.maxDedupeIds);
    }
    await _prefs.setStringList(_keyDedupeIds, ids);
  }
}
