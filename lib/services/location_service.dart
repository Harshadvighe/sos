import 'dart:async';
import 'package:geolocator/geolocator.dart';
import '../config/app_config.dart';
import '../utils/logger.dart';

class LocationService {
  StreamSubscription<Position>? _subscription;

  Future<({double lat, double lng})?> getCurrentBalancedLocation() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        AppLogger.warn('LocationService', 'Location services are disabled');
        return null;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        AppLogger.warn('LocationService', 'Location permission denied');
        return null;
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 12),
        ),
      );
      return (lat: pos.latitude, lng: pos.longitude);
    } catch (e, st) {
      AppLogger.error('LocationService', 'Failed to get current location', e, st);
      return null;
    }
  }

  Future<({double lat, double lng})?> getLastKnownOrCurrent() async {
    try {
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) {
        return (lat: last.latitude, lng: last.longitude);
      }
      return await getCurrentBalancedLocation();
    } catch (e) {
      AppLogger.warn('LocationService', 'getLastKnownOrCurrent error: $e');
      return null;
    }
  }

  void startPeriodicUpdates({
    required void Function(double lat, double lng) onLocation,
  }) {
    stopPeriodicUpdates();
    try {
      const settings = LocationSettings(
        accuracy: LocationAccuracy.medium,
        distanceFilter: 15,
      );
      _subscription = Geolocator.getPositionStream(
        locationSettings: settings,
      ).listen(
        (pos) {
          onLocation(pos.latitude, pos.longitude);
        },
        onError: (Object err) {
          AppLogger.warn('LocationService', 'Position stream error: $err');
        },
      );
      AppLogger.info(
        'LocationService',
        'Started balanced GPS stream (~${AppConfig.gpsIntervalSeconds}s)',
      );
    } catch (e, st) {
      AppLogger.error('LocationService', 'Failed to start GPS stream', e, st);
    }
  }

  Future<void> stopPeriodicUpdates() async {
    await _subscription?.cancel();
    _subscription = null;
  }
}
