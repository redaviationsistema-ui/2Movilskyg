import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:red_sky/core/cliente_api.dart';
import 'package:red_sky/models/empty_legs/empty_leg_notification.dart';
import 'package:red_sky/models/empty_legs/empty_leg_notification_labels.dart';
import 'package:red_sky/models/empty_legs/empty_leg_reschedule_proposal.dart';
import 'package:red_sky/services/servicio_notificaciones_empty_legs.dart';
import 'package:red_sky/services/servicio_reservas_empty_legs.dart';

http.Response jsonResponse(Object body) => http.Response(
  jsonEncode(body),
  200,
  headers: {'content-type': 'application/json'},
);

void main() {
  test('muestra etiquetas en español sin alterar los códigos de eventos', () {
    expect(
      emptyLegNotificationLabel('empty_legs.booking.held'),
      'Nuevo apartado',
    );
    expect(
      emptyLegNotificationLabel('empty_legs.reschedule.proposed'),
      'Cambio de horario propuesto',
    );
    expect(
      emptyLegNotificationLabel('empty_legs.future.internal_code'),
      'Actualización del vuelo',
    );
  });

  test(
    'parses only authorized Empty Legs domain and safe logical destinations',
    () {
      final model = EmptyLegNotification.fromJson({
        'id': 7,
        'type': 'empty_legs.booking.confirmed',
        'title': 'Confirmada',
        'message': 'Actualización',
        'read_at': null,
        'created_at': '2026-12-12T18:35:00.000000Z',
        'data': {
          'domain': 'empty_legs',
          'booking_id': 155,
          'destination': 'client.empty_leg_booking',
        },
      });
      expect(model.isEmptyLeg, isTrue);
      expect(model.bookingId, 155);
      expect(model.destination, EmptyLegNotificationDestination.booking);
      final unknown = EmptyLegNotification.fromJson({
        'id': 8,
        'type': 'empty_legs.future.event',
        'data': {'domain': 'empty_legs', 'destination': 'javascript:bad'},
      });
      expect(unknown.destination, isNull);
      expect(unknown.bookingId, isNull);
    },
  );

  test(
    'uses client notification endpoints, pagination and read contract',
    () async {
      final calls = <http.Request>[];
      final api = ApiClient.forTesting(
        baseUrl: 'https://local.test/api/v1',
        httpClient: MockClient((request) async {
          calls.add(request);
          if (request.url.path.endsWith('/unread-count')) {
            return jsonResponse({'success': true, 'unread_count': 3});
          }
          if (request.method == 'POST') {
            return jsonResponse({
              'success': true,
              'updated': true,
              'unread_count': 2,
            });
          }
          return jsonResponse({
            'success': true,
            'unread_count': 3,
            'notifications': {
              'current_page': 2,
              'last_page': 4,
              'data': [
                {
                  'id': 7,
                  'type': 'empty_legs.booking.confirmed',
                  'data': {
                    'domain': 'empty_legs',
                    'booking_id': 155,
                    'destination': 'client.empty_leg_booking',
                  },
                },
              ],
            },
          });
        }),
      )..setToken('fixture');
      final service = EmptyLegNotificationService(api: api);
      final page = await service.list(2);
      expect(page.page, 2);
      expect(page.lastPage, 4);
      expect(page.unreadCount, 3);
      expect(page.notifications.single.bookingId, 155);
      expect(await service.unreadCount(), 3);
      await service.markRead('7');
      await service.list(1, type: 'empty_legs.payment.verified');
      expect(calls[0].url.path, '/api/v1/client/empty-leg-notifications');
      expect(calls[0].url.queryParameters, {'page': '2', 'per_page': '20'});
      expect(
        calls[1].url.path,
        '/api/v1/client/empty-leg-notifications/unread-count',
      );
      expect(
        calls[2].url.path,
        '/api/v1/client/empty-leg-notifications/7/read',
      );
      expect(
        calls[3].url.queryParameters['types[0]'],
        'empty_legs.payment.verified',
      );
    },
  );

  test(
    'reschedule proposal dates are UTC and invalid timestamps are rejected',
    () {
      final proposal = EmptyLegRescheduleProposal.fromJson({
        'uuid': '3f61e56d-9c84-4b34-bb7c-ea1db33b4f09',
        'booking_id': 155,
        'original_departure_at': '2026-12-13T12:00:00Z',
        'original_arrival_at': '2026-12-13T13:00:00Z',
        'proposed_departure_at': '2026-12-13T14:00:00Z',
        'proposed_arrival_at': '2026-12-13T15:00:00Z',
        'reason': 'Operational change',
        'status': 'proposed',
        'created_at': '2026-12-12T12:00:00Z',
      });
      expect(proposal.canDecide, isTrue);
      expect(proposal.proposedDepartureAt.isUtc, isTrue);
      expect(
        () => EmptyLegRescheduleProposal.fromJson({
          'uuid': 'x',
          'booking_id': 155,
          'original_departure_at': 'tomorrow',
          'original_arrival_at': 'tomorrow',
          'proposed_departure_at': 'tomorrow',
          'proposed_arrival_at': 'tomorrow',
          'reason': 'x',
          'status': 'proposed',
          'created_at': 'today',
        }),
        throwsFormatException,
      );
    },
  );

  test(
    'reschedule decisions use nested booking route and no invented request body',
    () async {
      late http.Request captured;
      final api = ApiClient.forTesting(
        baseUrl: 'https://local.test/api/v1',
        httpClient: MockClient((request) async {
          captured = request;
          return jsonResponse({'success': true});
        }),
      )..setToken('fixture');
      await EmptyLegBookingService(api: api).decideProposal(
        155,
        '3f61e56d-9c84-4b34-bb7c-ea1db33b4f09',
        accept: true,
      );
      expect(captured.method, 'POST');
      expect(
        captured.url.path,
        '/api/v1/client/empty-leg-bookings/155/reschedule-proposals/3f61e56d-9c84-4b34-bb7c-ea1db33b4f09/accept',
      );
      expect(captured.body, '{}');
    },
  );
}
