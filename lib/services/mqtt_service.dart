import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart' show rootBundle;
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import '../config/app_config.dart';
import '../models/accident_alert.dart';
import '../models/broker_settings.dart';
import '../utils/logger.dart';

enum MqttConnectionPhase {
  disconnected,
  connecting,
  connected,
}

class MqttIncomingMessage {
  final String topic;
  final String payload;
  final DateTime receivedAt;

  const MqttIncomingMessage({
    required this.topic,
    required this.payload,
    required this.receivedAt,
  });
}

class MqttService {
  MqttServerClient? _client;
  StreamSubscription<List<MqttReceivedMessage<MqttMessage?>>>? _updatesSub;

  BrokerSettings? _activeSettings;
  bool _manualDisconnect = false;

  final _statusController = StreamController<MqttConnectionPhase>.broadcast();
  final _messageController = StreamController<MqttIncomingMessage>.broadcast();

  MqttConnectionPhase _currentPhase = MqttConnectionPhase.disconnected;
  DateTime? _lastMessageAt;

  Stream<MqttConnectionPhase> get statusStream => _statusController.stream;
  Stream<MqttIncomingMessage> get messageStream => _messageController.stream;
  MqttConnectionPhase get currentPhase => _currentPhase;
  DateTime? get lastMessageAt => _lastMessageAt;

  void _setPhase(MqttConnectionPhase phase) {
    _currentPhase = phase;
    if (!_statusController.isClosed) {
      _statusController.add(phase);
    }
  }

  Future<void> connect({
    required BrokerSettings settings,
    required String clientId,
  }) async {
    await disconnect();
    _manualDisconnect = false;
    _activeSettings = settings;

    _setPhase(MqttConnectionPhase.connecting);
    AppLogger.info(
      'MqttService',
      'Connecting to ${settings.host}:${settings.effectivePort} '
          '(TLS=${settings.useTls}, clientId=$clientId)',
    );

    final client = MqttServerClient.withPort(
      settings.host,
      clientId,
      settings.effectivePort,
    );

    client.logging(on: false);
    client.keepAlivePeriod = AppConfig.keepAliveSeconds;
    client.autoReconnect = true;
    client.resubscribeOnAutoReconnect = true;
    client.connectTimeoutPeriod = 10000;

    if (settings.useTls) {
      try {
        final certBytes = await rootBundle.load(AppConfig.caCertAsset);
        final ctx = SecurityContext.defaultContext;
        ctx.setTrustedCertificatesBytes(certBytes.buffer.asUint8List());
        client.secure = true;
        client.securityContext = ctx;
      } catch (e, st) {
        AppLogger.error(
          'MqttService',
          'Failed to load CA cert ${AppConfig.caCertAsset}; using system CAs',
          e,
          st,
        );
        client.secure = true;
      }
    }

    client.onConnected = () {
      AppLogger.info('MqttService', 'Connected to ${settings.host}');
      _setPhase(MqttConnectionPhase.connected);
      _subscribeTopics();
    };

    client.onDisconnected = () {
      AppLogger.warn('MqttService', 'Disconnected from ${settings.host}');
      if (!_manualDisconnect) {
        _setPhase(MqttConnectionPhase.disconnected);
      }
    };

    client.onAutoReconnect = () {
      AppLogger.info('MqttService', 'Auto-reconnecting...');
      _setPhase(MqttConnectionPhase.connecting);
    };

    client.onAutoReconnected = () {
      AppLogger.info('MqttService', 'Auto-reconnected; resubscribing');
      _setPhase(MqttConnectionPhase.connected);
      _subscribeTopics();
    };

    final connMsg = MqttConnectMessage().withClientIdentifier(clientId);

    // Omitting startClean() keeps cleanStart = false so the broker preserves
    // queued QoS 1 messages across brief drops when supported.

    if (settings.username.isNotEmpty) {
      connMsg.authenticateAs(
        settings.username,
        settings.password.isEmpty ? null : settings.password,
      );
    }

    client.connectionMessage = connMsg;
    _client = client;

    try {
      await client.connect(
        settings.username.isEmpty ? null : settings.username,
        settings.password.isEmpty ? null : settings.password,
      );

      if (client.connectionStatus?.state == MqttConnectionState.connected) {
        _setPhase(MqttConnectionPhase.connected);
        _attachUpdatesListener(client);
        _subscribeTopics();
      } else {
        AppLogger.warn(
          'MqttService',
          'Connection failed: ${client.connectionStatus}',
        );
        _setPhase(MqttConnectionPhase.disconnected);
      }
    } catch (e, st) {
      AppLogger.error('MqttService', 'MQTT connect exception', e, st);
      _setPhase(MqttConnectionPhase.disconnected);
    }
  }

  void _attachUpdatesListener(MqttServerClient client) {
    _updatesSub?.cancel();
    _updatesSub = client.updates?.listen((events) {
      final settings = _activeSettings;
      if (settings == null) return;

      final allowedTopics = {
        AppConfig.alertTopic(settings.rootTopic),
        AppConfig.alertAckTopic(settings.rootTopic),
        AppConfig.cancelTopic(settings.rootTopic),
      };

      for (final msg in events) {
        final topic = msg.topic;
        if (!allowedTopics.contains(topic)) {
          AppLogger.warn('MqttService', 'Ignored unexpected topic: $topic');
          continue;
        }

        final pubMsg = msg.payload as MqttPublishMessage?;
        if (pubMsg == null) continue;

        final payloadStr = utf8.decode(
          pubMsg.payload.message,
          allowMalformed: true,
        );
        _lastMessageAt = DateTime.now();

        if (!_messageController.isClosed) {
          _messageController.add(
            MqttIncomingMessage(
              topic: topic,
              payload: payloadStr,
              receivedAt: _lastMessageAt!,
            ),
          );
        }
      }
    });
  }

  void _subscribeTopics() {
    final client = _client;
    final settings = _activeSettings;
    if (client == null ||
        settings == null ||
        client.connectionStatus?.state != MqttConnectionState.connected) {
      return;
    }

    final root = settings.rootTopic;
    final topics = [
      AppConfig.alertTopic(root),
      AppConfig.alertAckTopic(root),
      AppConfig.cancelTopic(root),
    ];

    for (final topic in topics) {
      client.subscribe(topic, MqttQos.atLeastOnce);
      AppLogger.info('MqttService', 'Subscribed to $topic (QoS 1)');
    }
  }

  Future<bool> publishHospitalAck(AlertAck ack) async {
    final client = _client;
    final settings = _activeSettings;
    if (client == null ||
        settings == null ||
        client.connectionStatus?.state != MqttConnectionState.connected) {
      AppLogger.warn('MqttService', 'Cannot publish ack: MQTT not connected');
      return false;
    }

    try {
      final builder = MqttClientPayloadBuilder();
      builder.addUTF8String(jsonEncode(ack.toJson()));

      client.publishMessage(
        AppConfig.alertAckTopic(settings.rootTopic),
        MqttQos.atLeastOnce,
        builder.payload!,
        retain: false,
      );
      AppLogger.info('MqttService', 'Published alert_ack for ${ack.id}');
      return true;
    } catch (e, st) {
      AppLogger.error('MqttService', 'Failed to publish alert_ack', e, st);
      return false;
    }
  }

  static Future<({bool ok, String message})> testConnection({
    required BrokerSettings settings,
    required String clientId,
  }) async {
    final testId = '${clientId}_test';
    final client = MqttServerClient.withPort(
      settings.host,
      testId,
      settings.effectivePort,
    );
    client.logging(on: false);
    client.keepAlivePeriod = 15;
    client.connectTimeoutPeriod = 8000;

    if (settings.useTls) {
      try {
        final certBytes = await rootBundle.load(AppConfig.caCertAsset);
        final ctx = SecurityContext.defaultContext;
        ctx.setTrustedCertificatesBytes(certBytes.buffer.asUint8List());
        client.secure = true;
        client.securityContext = ctx;
      } catch (_) {
        client.secure = true;
      }
    }

    final connMsg = MqttConnectMessage()
        .withClientIdentifier(testId)
        .startClean();
    if (settings.username.isNotEmpty) {
      connMsg.authenticateAs(
        settings.username,
        settings.password.isEmpty ? null : settings.password,
      );
    }
    client.connectionMessage = connMsg;

    try {
      await client.connect(
        settings.username.isEmpty ? null : settings.username,
        settings.password.isEmpty ? null : settings.password,
      );
      final connected =
          client.connectionStatus?.state == MqttConnectionState.connected;
      final returnCode = client.connectionStatus?.returnCode;
      client.disconnect();
      if (connected) {
        return (
          ok: true,
          message:
              'Connected to ${settings.host}:${settings.effectivePort} (TLS=${settings.useTls})',
        );
      }
      return (
        ok: false,
        message: 'Connection rejected ($returnCode)',
      );
    } catch (e) {
      try {
        client.disconnect();
      } catch (_) {}
      return (ok: false, message: 'Connection error: $e');
    }
  }

  Future<void> disconnect() async {
    _manualDisconnect = true;
    await _updatesSub?.cancel();
    _updatesSub = null;
    try {
      _client?.disconnect();
    } catch (_) {}
    _client = null;
    _setPhase(MqttConnectionPhase.disconnected);
  }

  Future<void> dispose() async {
    await disconnect();
    await _statusController.close();
    await _messageController.close();
  }
}
