import 'dart:convert';
import '../utils/logger.dart';

enum AlertStatus {
  alarmed,
  outOfRange,
  cancelled,
  acknowledged;

  String get displayLabel => switch (this) {
        AlertStatus.alarmed => 'Alarmed',
        AlertStatus.outOfRange => 'Out of range',
        AlertStatus.cancelled => 'Cancelled by vehicle',
        AlertStatus.acknowledged => 'Acknowledged',
      };

  static AlertStatus fromName(String? name) {
    return AlertStatus.values.firstWhere(
      (e) => e.name == name,
      orElse: () => AlertStatus.alarmed,
    );
  }
}

class AccidentAlert {
  final String id;
  final String type;
  final String vehicle;
  final double lat;
  final double lng;
  final double speed;
  final int? nodeTimestampEpoch;
  final String node;
  final DateTime receivedAt;

  const AccidentAlert({
    required this.id,
    required this.type,
    required this.vehicle,
    required this.lat,
    required this.lng,
    required this.speed,
    required this.nodeTimestampEpoch,
    required this.node,
    required this.receivedAt,
  });

  /// Defensively parses an incoming UTF-8 JSON alert payload.
  /// Returns null on invalid JSON, non-ACCIDENT type, missing id/lat/lng,
  /// out-of-range coordinates, or (0.0, 0.0) null-island coordinates.
  static AccidentAlert? tryParse(String rawJson, {DateTime? now}) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) {
        AppLogger.warn('AlertParser', 'Ignored non-object JSON payload');
        return null;
      }

      final type = decoded['type'];
      if (type != 'ACCIDENT') {
        AppLogger.warn('AlertParser', 'Ignored non-ACCIDENT type: $type');
        return null;
      }

      final rawId = decoded['id'];
      if (rawId is! String || rawId.trim().isEmpty) {
        AppLogger.warn('AlertParser', 'Ignored alert with missing id');
        return null;
      }

      final rawLat = decoded['lat'];
      final rawLng = decoded['lng'];
      if (rawLat is! num || rawLng is! num) {
        AppLogger.warn('AlertParser', 'Ignored alert with missing/invalid lat/lng');
        return null;
      }

      final lat = rawLat.toDouble();
      final lng = rawLng.toDouble();
      if (lat.isNaN ||
          lng.isNaN ||
          lat < -90.0 ||
          lat > 90.0 ||
          lng < -180.0 ||
          lng > 180.0 ||
          (lat == 0.0 && lng == 0.0)) {
        AppLogger.warn(
          'AlertParser',
          'Ignored alert with invalid coordinates: ($lat, $lng)',
        );
        return null;
      }

      final vehicle = (decoded['vehicle'] is String &&
              (decoded['vehicle'] as String).trim().isNotEmpty)
          ? (decoded['vehicle'] as String).trim()
          : 'Unknown';

      final speed = (decoded['speed'] is num)
          ? (decoded['speed'] as num).toDouble()
          : 0.0;

      final nodeTs =
          (decoded['ts'] is num) ? (decoded['ts'] as num).toInt() : null;

      final node = (decoded['node'] is String &&
              (decoded['node'] as String).trim().isNotEmpty)
          ? (decoded['node'] as String).trim()
          : 'N1';

      return AccidentAlert(
        id: rawId.trim(),
        type: 'ACCIDENT',
        vehicle: vehicle,
        lat: lat,
        lng: lng,
        speed: speed,
        nodeTimestampEpoch: nodeTs,
        node: node,
        receivedAt: now ?? DateTime.now(),
      );
    } catch (e) {
      AppLogger.warn('AlertParser', 'Ignored malformed JSON alert: $e');
      return null;
    }
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'vehicle': vehicle,
        'lat': lat,
        'lng': lng,
        'speed': speed,
        'ts': nodeTimestampEpoch,
        'node': node,
        'receivedAt': receivedAt.toIso8601String(),
      };

  factory AccidentAlert.fromJson(Map<String, dynamic> json) {
    return AccidentAlert(
      id: json['id'] as String,
      type: (json['type'] as String?) ?? 'ACCIDENT',
      vehicle: (json['vehicle'] as String?) ?? 'Unknown',
      lat: (json['lat'] as num).toDouble(),
      lng: (json['lng'] as num).toDouble(),
      speed: (json['speed'] as num?)?.toDouble() ?? 0.0,
      nodeTimestampEpoch: (json['ts'] as num?)?.toInt(),
      node: (json['node'] as String?) ?? 'N1',
      receivedAt: json['receivedAt'] != null
          ? DateTime.parse(json['receivedAt'] as String)
          : DateTime.now(),
    );
  }

  String toJsonString() => jsonEncode(toJson());
}

class AlertCancel {
  final String id;
  final String type;

  const AlertCancel({required this.id, required this.type});

  static AlertCancel? tryParse(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['type'] != 'CANCEL') return null;
      final id = decoded['id'];
      if (id is! String || id.trim().isEmpty) return null;
      return AlertCancel(id: id.trim(), type: 'CANCEL');
    } catch (e) {
      AppLogger.warn('AlertCancel', 'Ignored malformed cancel payload: $e');
      return null;
    }
  }
}

class AlertAck {
  final String id;
  final String hospital;
  final String? phone;
  final String? registrationId;
  final String? address;
  final String? city;
  final String? emergencyType;
  final int? ambulanceCount;
  final int ts;

  const AlertAck({
    required this.id,
    required this.hospital,
    this.phone,
    this.registrationId,
    this.address,
    this.city,
    this.emergencyType,
    this.ambulanceCount,
    required this.ts,
  });

  static AlertAck? tryParse(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) return null;
      final id = decoded['id'];
      if (id is! String || id.trim().isEmpty) return null;
      final hospital = (decoded['hospital'] as String?) ?? 'Hospital';
      final ts = (decoded['ts'] as num?)?.toInt() ??
          (DateTime.now().millisecondsSinceEpoch ~/ 1000);
      return AlertAck(
        id: id.trim(),
        hospital: hospital,
        phone: decoded['phone'] as String?,
        registrationId: decoded['registrationId'] as String?,
        address: decoded['address'] as String?,
        city: decoded['city'] as String?,
        emergencyType: decoded['emergencyType'] as String?,
        ambulanceCount: (decoded['ambulanceCount'] as num?)?.toInt(),
        ts: ts,
      );
    } catch (e) {
      AppLogger.warn('AlertAck', 'Ignored malformed ack payload: $e');
      return null;
    }
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'hospital': hospital,
        if (phone != null) 'phone': phone,
        if (registrationId != null) 'registrationId': registrationId,
        if (address != null) 'address': address,
        if (city != null) 'city': city,
        if (emergencyType != null) 'emergencyType': emergencyType,
        if (ambulanceCount != null) 'ambulanceCount': ambulanceCount,
        'ts': ts,
      };

  factory AlertAck.fromJson(Map<String, dynamic> json) {
    return AlertAck(
      id: (json['id'] as String?) ?? '',
      hospital: (json['hospital'] as String?) ?? 'Hospital',
      phone: json['phone'] as String?,
      registrationId: json['registrationId'] as String?,
      address: json['address'] as String?,
      city: json['city'] as String?,
      emergencyType: json['emergencyType'] as String?,
      ambulanceCount: (json['ambulanceCount'] as num?)?.toInt(),
      ts: (json['ts'] as num?)?.toInt() ?? 0,
    );
  }
}

class AlertHistoryItem {
  final AccidentAlert alert;
  final double? distanceKm;
  final AlertStatus status;
  final String? acknowledgedBy;
  final AlertAck? ackDetails;

  const AlertHistoryItem({
    required this.alert,
    required this.distanceKm,
    required this.status,
    this.acknowledgedBy,
    this.ackDetails,
  });

  AlertHistoryItem copyWith({
    AlertStatus? status,
    String? acknowledgedBy,
    AlertAck? ackDetails,
  }) {
    return AlertHistoryItem(
      alert: alert,
      distanceKm: distanceKm,
      status: status ?? this.status,
      acknowledgedBy: acknowledgedBy ?? this.acknowledgedBy,
      ackDetails: ackDetails ?? this.ackDetails,
    );
  }

  String get googleMapsUrl =>
      'https://www.google.com/maps?q=${alert.lat},${alert.lng}';

  Map<String, dynamic> toJson() => {
        'alert': alert.toJson(),
        'distanceKm': distanceKm,
        'status': status.name,
        'acknowledgedBy': acknowledgedBy,
        if (ackDetails != null) 'ackDetails': ackDetails!.toJson(),
      };

  factory AlertHistoryItem.fromJson(Map<String, dynamic> json) {
    return AlertHistoryItem(
      alert: AccidentAlert.fromJson(json['alert'] as Map<String, dynamic>),
      distanceKm: (json['distanceKm'] as num?)?.toDouble(),
      status: AlertStatus.fromName(json['status'] as String?),
      acknowledgedBy: json['acknowledgedBy'] as String?,
      ackDetails: json['ackDetails'] != null
          ? AlertAck.fromJson(json['ackDetails'] as Map<String, dynamic>)
          : null,
    );
  }
}
