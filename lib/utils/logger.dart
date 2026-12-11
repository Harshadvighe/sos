import 'dart:developer' as developer;

class AppLogger {
  AppLogger._();

  static void info(String tag, String message) {
    developer.log(message, name: 'AccidentAlert/$tag', level: 800);
  }

  static void warn(String tag, String message) {
    developer.log('WARN: $message', name: 'AccidentAlert/$tag', level: 900);
  }

  static void error(
    String tag,
    String message, [
    Object? err,
    StackTrace? stack,
  ]) {
    developer.log(
      'ERROR: $message',
      name: 'AccidentAlert/$tag',
      level: 1000,
      error: err,
      stackTrace: stack,
    );
  }
}
