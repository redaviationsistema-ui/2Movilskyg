import 'package:flutter_test/flutter_test.dart';
import 'package:red_sky/services/notification_payload_router.dart';

void main() {
  group('parseClientNotificationIntent', () {
    test('routes a valid Charter acceptance using flight_request_id', () {
      final intent = parseClientNotificationIntent({
        'domain': 'charter',
        'event': 'charter.provider_accepted',
        'event_uuid': 'event-123',
        'flight_request_id': '109',
        'booking_id': '8',
      });

      expect(intent?.target, ClientNotificationTarget.charterFlightRequest);
      expect(intent?.recordId, 109);
      expect(intent?.eventUuid, 'event-123');
    });

    test('preserves Empty Legs routing with booking_id', () {
      final intent = parseClientNotificationIntent({
        'domain': 'empty_legs',
        'booking_id': '8',
        'flight_request_id': '109',
      });

      expect(intent?.target, ClientNotificationTarget.emptyLegBooking);
      expect(intent?.recordId, 8);
    });

    test('rejects a Charter payload with the wrong event or invalid id', () {
      expect(
        parseClientNotificationIntent({
          'domain': 'charter',
          'event': 'charter.provider_accepted',
          'flight_request_id': '0',
        }),
        isNull,
      );
      expect(
        parseClientNotificationIntent({
          'domain': 'charter',
          'event': 'flight.confirmed',
          'flight_request_id': '109',
        }),
        isNull,
      );
      expect(
        parseClientNotificationIntent({
          'domain': 'charter',
          'event': 'charter.provider_accepted',
          'flight_request_id': '8/../9',
        }),
        isNull,
      );
    });
  });
}
