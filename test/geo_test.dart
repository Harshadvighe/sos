import 'package:accident_alert/utils/geo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('haversineDistanceKm', () {
    test('returns 0.0 for identical coordinates', () {
      expect(
        haversineDistanceKm(19.876543, 75.343210, 19.876543, 75.343210),
        0.0,
      );
    });

    test('computes known city pair distance (Mumbai to Pune ~118-120 km)', () {
      // Mumbai (19.0760, 72.8777) -> Pune (18.5204, 73.8567)
      final dist = haversineDistanceKm(19.0760, 72.8777, 18.5204, 73.8567);
      expect(dist, greaterThan(115.0));
      expect(dist, lessThan(122.0));
    });

    test('computes known city pair distance (London to Paris ~343.5 km)', () {
      final dist = haversineDistanceKm(51.5074, -0.1278, 48.8566, 2.3522);
      expect(dist, closeTo(343.5, 1.5));
    });

    test('exact 5.0 km boundary case for User threshold', () {
      const originLat = 19.876543;
      const originLng = 75.343210;

      final atExact5 = offsetCoordinate(originLat, originLng, 5.0);
      final dist5 = haversineDistanceKm(
        originLat,
        originLng,
        atExact5.lat,
        atExact5.lng,
      );
      expect(dist5, closeTo(5.0, 1e-6));

      final justOver5 = offsetCoordinate(originLat, originLng, 5.01);
      final distOver5 = haversineDistanceKm(
        originLat,
        originLng,
        justOver5.lat,
        justOver5.lng,
      );
      expect(distOver5, greaterThan(5.0));
    });

    test('exact 10.0 km boundary case for Hospital threshold', () {
      const originLat = 19.876543;
      const originLng = 75.343210;

      final atExact10 = offsetCoordinate(originLat, originLng, 10.0);
      final dist10 = haversineDistanceKm(
        originLat,
        originLng,
        atExact10.lat,
        atExact10.lng,
      );
      expect(dist10, closeTo(10.0, 1e-6));

      final justOver10 = offsetCoordinate(originLat, originLng, 10.01);
      final distOver10 = haversineDistanceKm(
        originLat,
        originLng,
        justOver10.lat,
        justOver10.lng,
      );
      expect(distOver10, greaterThan(10.0));
    });
  });
}
