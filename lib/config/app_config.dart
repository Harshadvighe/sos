class AppConfig {
  AppConfig._();

  // Edit only these fields to switch from the public prototype broker
  // to a private production MQTT broker.
  static const String brokerHost = 'broker.emqx.io';
  static const int brokerPort = 1883;
  static const bool useTls = false;
  static const int tlsPort = 8883;
  static const String caCertAsset = 'assets/certs/broker.emqx.io-ca.crt';
  static const String username = '';
  static const String password = '';

  static const String rootTopic = 'acc_k7x2m9qp4v';
  static const int keepAliveSeconds = 30;

  // Alert distance thresholds in kilometers.
  static const double userAlertRadiusKm = 5.0;
  static const double hospitalAlertRadiusKm = 10.0;

  // Deduplication and history limits.
  static const int maxDedupeIds = 100;
  static const int maxHistoryItems = 200;

  // GPS polling interval for User mode.
  static const int gpsIntervalSeconds = 15;

  static String alertTopic(String root) => '$root/v1/alert';
  static String alertAckTopic(String root) => '$root/v1/alert_ack';
  static String cancelTopic(String root) => '$root/v1/cancel';
}
