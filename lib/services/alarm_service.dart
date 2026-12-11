import 'package:audioplayers/audioplayers.dart';
import '../utils/logger.dart';

class AlarmService {
  final AudioPlayer _player = AudioPlayer();
  bool _isRinging = false;
  String? _activeAlertId;

  bool get isRinging => _isRinging;
  String? get activeAlertId => _activeAlertId;

  Future<void> startAlarm(String alertId) async {
    try {
      if (_isRinging && _activeAlertId == alertId) return;
      await stopAlarm();

      await _player.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            isSpeakerphoneOn: true,
            stayAwake: true,
            contentType: AndroidContentType.sonification,
            usageType: AndroidUsageType.alarm,
            audioFocus: AndroidAudioFocus.gainTransient,
          ),
        ),
      );
      await _player.setReleaseMode(ReleaseMode.loop);
      await _player.setVolume(1.0);
      await _player.play(AssetSource('sounds/alarm.wav'));

      _isRinging = true;
      _activeAlertId = alertId;
      AppLogger.info('AlarmService', 'Alarm started for alert $alertId');
    } catch (e, st) {
      AppLogger.error('AlarmService', 'Failed to start alarm audio', e, st);
    }
  }

  Future<void> stopAlarm() async {
    try {
      if (_isRinging) {
        await _player.stop();
        AppLogger.info('AlarmService', 'Alarm stopped for $_activeAlertId');
      }
    } catch (e, st) {
      AppLogger.error('AlarmService', 'Failed to stop alarm audio', e, st);
    } finally {
      _isRinging = false;
      _activeAlertId = null;
    }
  }

  Future<void> dispose() async {
    await stopAlarm();
    await _player.dispose();
  }
}
