import 'dart:convert';
import '../config/app_config.dart';

class BrokerSettings {
  final String host;
  final int port;
  final bool useTls;
  final int tlsPort;
  final String username;
  final String password;
  final String rootTopic;

  const BrokerSettings({
    required this.host,
    required this.port,
    required this.useTls,
    required this.tlsPort,
    required this.username,
    required this.password,
    required this.rootTopic,
  });

  factory BrokerSettings.fromConfig() {
    return const BrokerSettings(
      host: AppConfig.brokerHost,
      port: AppConfig.brokerPort,
      useTls: AppConfig.useTls,
      tlsPort: AppConfig.tlsPort,
      username: AppConfig.username,
      password: AppConfig.password,
      rootTopic: AppConfig.rootTopic,
    );
  }

  int get effectivePort => useTls ? tlsPort : port;

  bool get isPublicBroker =>
      host.trim().toLowerCase() == AppConfig.brokerHost.toLowerCase();

  BrokerSettings copyWith({
    String? host,
    int? port,
    bool? useTls,
    int? tlsPort,
    String? username,
    String? password,
    String? rootTopic,
  }) {
    return BrokerSettings(
      host: host ?? this.host,
      port: port ?? this.port,
      useTls: useTls ?? this.useTls,
      tlsPort: tlsPort ?? this.tlsPort,
      username: username ?? this.username,
      password: password ?? this.password,
      rootTopic: rootTopic ?? this.rootTopic,
    );
  }

  Map<String, dynamic> toJson() => {
        'host': host,
        'port': port,
        'useTls': useTls,
        'tlsPort': tlsPort,
        'username': username,
        'password': password,
        'rootTopic': rootTopic,
      };

  factory BrokerSettings.fromJson(Map<String, dynamic> json) {
    return BrokerSettings(
      host: (json['host'] as String?)?.trim().isNotEmpty == true
          ? (json['host'] as String).trim()
          : AppConfig.brokerHost,
      port: (json['port'] as num?)?.toInt() ?? AppConfig.brokerPort,
      useTls: (json['useTls'] as bool?) ?? AppConfig.useTls,
      tlsPort: (json['tlsPort'] as num?)?.toInt() ?? AppConfig.tlsPort,
      username: (json['username'] as String?) ?? AppConfig.username,
      password: (json['password'] as String?) ?? AppConfig.password,
      rootTopic: (json['rootTopic'] as String?)?.trim().isNotEmpty == true
          ? (json['rootTopic'] as String).trim()
          : AppConfig.rootTopic,
    );
  }

  String toJsonString() => jsonEncode(toJson());

  factory BrokerSettings.fromJsonString(String raw) =>
      BrokerSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
}
