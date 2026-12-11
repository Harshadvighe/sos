import 'dart:math' as math;

const double earthRadiusKm = 6371.0;

/// Computes the great-circle distance in kilometers between two WGS-84
/// coordinates using the Haversine formula (Earth radius = 6371.0 km).
double haversineDistanceKm(
  double lat1,
  double lng1,
  double lat2,
  double lng2,
) {
  if (lat1 == lat2 && lng1 == lng2) {
    return 0.0;
  }

  final dLat = _degToRad(lat2 - lat1);
  final dLng = _degToRad(lng2 - lng1);
  final rLat1 = _degToRad(lat1);
  final rLat2 = _degToRad(lat2);

  final sinHalfLat = math.sin(dLat / 2);
  final sinHalfLng = math.sin(dLng / 2);

  final a = sinHalfLat * sinHalfLat +
      math.cos(rLat1) * math.cos(rLat2) * sinHalfLng * sinHalfLng;
  final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1.0 - a));
  return earthRadiusKm * c;
}

/// Computes a destination coordinate at [distanceKm] along [bearingDeg]
/// (0 = North, 90 = East). Used by the local "Test alert" simulator.
({double lat, double lng}) offsetCoordinate(
  double lat,
  double lng,
  double distanceKm, {
  double bearingDeg = 45.0,
}) {
  final angularDist = distanceKm / earthRadiusKm;
  final bearing = _degToRad(bearingDeg);
  final lat1 = _degToRad(lat);
  final lng1 = _degToRad(lng);

  final lat2 = math.asin(
    math.sin(lat1) * math.cos(angularDist) +
        math.cos(lat1) * math.sin(angularDist) * math.cos(bearing),
  );
  final lng2 = lng1 +
      math.atan2(
        math.sin(bearing) * math.sin(angularDist) * math.cos(lat1),
        math.cos(angularDist) - math.sin(lat1) * math.sin(lat2),
      );

  return (lat: _radToDeg(lat2), lng: _radToDeg(lng2));
}

double _degToRad(double deg) => deg * (math.pi / 180.0);
double _radToDeg(double rad) => rad * (180.0 / math.pi);
