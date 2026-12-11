import 'package:accident_alert/models/accident_alert.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AccidentAlert.tryParse', () {
    test('parses valid alert JSON and sets local receivedAt', () {
      const raw = '''
      {
        "id": "N1-123456",
        "type": "ACCIDENT",
        "vehicle": "MH20AB1234",
        "lat": 19.876543,
        "lng": 75.343210,
        "speed": 42.5,
        "ts": 1733900000,
        "node": "N1"
      }
      ''';
      final fixedNow = DateTime.utc(2026, 12, 11, 5, 0, 0);
      final alert = AccidentAlert.tryParse(raw, now: fixedNow);
      expect(alert, isNotNull);
      expect(alert!.id, 'N1-123456');
      expect(alert.vehicle, 'MH20AB1234');
      expect(alert.lat, 19.876543);
      expect(alert.lng, 75.343210);
      expect(alert.speed, 42.5);
      expect(alert.receivedAt, fixedNow);
    });

    test('ignores invalid JSON, non-ACCIDENT type, and missing fields', () {
      expect(AccidentAlert.tryParse('not json'), isNull);
      expect(
        AccidentAlert.tryParse('{"id":"1","type":"HEARTBEAT","lat":19,"lng":75}'),
        isNull,
      );
      expect(
        AccidentAlert.tryParse('{"type":"ACCIDENT","lat":19,"lng":75}'),
        isNull,
      );
      expect(
        AccidentAlert.tryParse('{"id":"1","type":"ACCIDENT","lat":19}'),
        isNull,
      );
    });

    test('ignores out-of-range coordinates and (0,0)', () {
      expect(
        AccidentAlert.tryParse('{"id":"1","type":"ACCIDENT","lat":91,"lng":75}'),
        isNull,
      );
      expect(
        AccidentAlert.tryParse('{"id":"1","type":"ACCIDENT","lat":19,"lng":181}'),
        isNull,
      );
      expect(
        AccidentAlert.tryParse('{"id":"1","type":"ACCIDENT","lat":0,"lng":0}'),
        isNull,
      );
    });
  });

  group('AlertCancel.tryParse', () {
    test('parses valid cancel payload', () {
      final cancel = AlertCancel.tryParse('{"id":"N1-123456","type":"CANCEL"}');
      expect(cancel, isNotNull);
      expect(cancel!.id, 'N1-123456');
    });

    test('ignores non-cancel or malformed payload', () {
      expect(AlertCancel.tryParse('{"id":"N1-123456","type":"ACCIDENT"}'), isNull);
      expect(AlertCancel.tryParse('bad'), isNull);
    });
  });
}
