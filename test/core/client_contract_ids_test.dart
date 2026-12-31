import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:red_sky/core/cliente_api.dart';

void main() {
  test(
    'ensures Charter reservation through idempotent API and reads nested Laravel response',
    () async {
      final client = ApiClient.forTesting(
        baseUrl: 'https://example.test',
        httpClient: MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/cliente/reservas');
          expect(jsonDecode(request.body), {'flight_request_id': '327'});
          expect(request.headers['X-Correlation-ID'], 'corr-327');
          expect(request.headers['Idempotency-Key'], isNotEmpty);
          return http.Response(
            '{"success":true,"reservation":{"id":900121}}',
            201,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      expect(
        await client.ensureClientReservation(
          flightRequestId: '327',
          correlationId: 'corr-327',
        ),
        '900121',
      );
    },
  );

  test(
    'contract fallback always uses reservation ID, never flight request ID',
    () async {
      final paths = <String>[];
      final client = ApiClient.forTesting(
        baseUrl: 'https://example.test',
        httpClient: MockClient((r) async {
          paths.add(r.url.path);
          return http.Response(
            '{}',
            r.url.path.startsWith('/cliente/') ? 404 : 200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      await client.getClientContract(
        reservationId: '900001',
        flightRequestId: '41',
      );
      expect(paths, [
        '/cliente/reservas/900001/contrato',
        '/client/reservations/900001/contract',
      ]);
    },
  );
  test(
    'resolves reservation relation through canonical flight request GET',
    () async {
      final paths = <String>[];
      final client = ApiClient.forTesting(
        baseUrl: 'https://example.test',
        httpClient: MockClient((r) async {
          paths.add(r.url.path);
          expect(r.method, 'GET');
          return http.Response(
            jsonEncode(
              r.url.path.endsWith('/41')
                  ? {
                    'flight_request': {
                      'id': 41,
                      'reservation': {'id': 900001},
                    },
                  }
                  : {
                    'contract': {'id': 73},
                  },
            ),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      await client.getClientContract(flightRequestId: '41');
      expect(paths, [
        '/client/flight-requests/41',
        '/cliente/reservas/900001/contrato',
      ]);
    },
  );
  test(
    'missing reservation relation does not guess or create a reservation',
    () async {
      final paths = <String>[];
      final client = ApiClient.forTesting(
        baseUrl: 'https://example.test',
        httpClient: MockClient((r) async {
          paths.add(r.url.path);
          return http.Response(
            '{"flight_request":{"id":41,"reservation":null}}',
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      await expectLater(
        client.getClientContract(flightRequestId: '41'),
        throwsA(isA<ApiException>()),
      );
      expect(paths, ['/client/flight-requests/41']);
    },
  );
  test(
    'signature uses the canonical Charter POST and reservation ID',
    () async {
      var requestCount = 0;
      final client = ApiClient.forTesting(
        baseUrl: 'https://example.test',
        httpClient: MockClient((r) async {
          requestCount++;
          expect(r.method, 'POST');
          expect(r.url.path, '/cliente/reservas/900001/contrato/docusign');
          expect(jsonDecode(r.body)['reservation_id'], '900001');
          return http.Response(
            '{"envelope_id":"env-1"}',
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      await client.sendClientContractForSignature(
        reservationId: '900001',
        flightRequestId: '41',
        contractPayload: {'reservation_id': '41'},
      );
      expect(requestCount, 1);
    },
  );
  test(
    'signature preserves the original HTTP error without probing other methods',
    () async {
      var requestCount = 0;
      final client = ApiClient.forTesting(
        baseUrl: 'https://example.test',
        httpClient: MockClient((r) async {
          requestCount++;
          expect(r.method, 'POST');
          expect(r.url.path, '/cliente/reservas/111/contrato/docusign');
          return http.Response(
            '{"success":false,"message":"No se encontró la reservación."}',
            404,
            headers: {'content-type': 'application/json'},
          );
        }),
      );

      try {
        await client.sendClientContractForSignature(
          reservationId: '111',
          contractPayload: const {},
        );
        fail('Expected a 404 ApiException.');
      } on ApiException catch (error) {
        expect(error.statusCode, 404);
        expect(error.message, 'No se encontró la información solicitada.');
        expect(error.payload?['message'], 'No se encontró la reservación.');
      }
      expect(requestCount, 1);
    },
  );
}
