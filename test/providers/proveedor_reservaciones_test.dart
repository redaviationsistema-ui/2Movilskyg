import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:red_sky/core/cliente_api.dart';
import 'package:red_sky/core/client_workflow_status.dart';
import 'package:red_sky/models/aeronave.dart';
import 'package:red_sky/models/aeropuerto.dart';
import 'package:red_sky/providers/proveedor_reservaciones.dart';
import 'package:red_sky/services/servicio_memoria_local.dart';

void main() {
  test(
    'loads lowercase airport coordinates and writes them to local cache',
    () async {
      final cache = _AirportCaptureCache();
      final api = _api((request) async {
        if (request.url.path.endsWith('/public/airports')) {
          return _json(200, {
            'airports': [
              {
                'id': 101,
                'name': 'Cancun International Airport',
                'city': 'Cancun',
                'iata': 'CUN',
                'icao': 'MMUN',
                'latitude': '21.0365',
                'longitude': '-86.8771',
              },
            ],
          });
        }
        if (request.url.path.endsWith('/public/aircraft-preview')) {
          return _json(200, {'aircraft': []});
        }
        return _json(404, {'message': 'not found'});
      });
      final provider = _OnlineAirportReservationProvider(
        apiClient: api,
        cacheService: cache,
      );
      addTearDown(provider.dispose);

      await provider.loadInitialData();

      expect(provider.airports, hasLength(1));
      expect(provider.airports.single.lat, 21.0365);
      expect(provider.airports.single.lng, -86.8771);
      expect(cache.cachedAirports.single['lat'], 21.0365);
      expect(cache.cachedAirports.single['lng'], -86.8771);
      final reloaded = Airport.fromJson(cache.cachedAirports.single);
      expect(reloaded.hasCoordinateValues, isTrue);
      expect(reloaded.lat, 21.0365);
      expect(reloaded.lng, -86.8771);
    },
  );

  group('ReservationProvider rememberCreatedFlightRequest', () {
    test(
      'defaults new request to provider pending when it was sent to provider',
      () {
        final provider = ReservationProvider();

        provider.rememberCreatedFlightRequest({
          'id': 'req_001',
          'provider_id': 'prov_001',
          'match_id': 'match_001',
        });

        expect(provider.flightRequests, isNotEmpty);
        final request = provider.flightRequests.first;

        expect(request['status'], 'reserved');
        expect(request['workflow_status'], 'reserva solicitada');
        expect(request['booking_status'], 'reserved');
        expect(request['next_action'], 'sent_to_provider');
        expect(resolveClientWorkflowStage(request), 'provider_pending');
      },
    );

    test('preserves backend workflow when it is explicitly provided', () {
      final provider = ReservationProvider();

      provider.rememberCreatedFlightRequest({
        'id': 'req_002',
        'provider_id': 'prov_002',
        'match_id': 'match_002',
        'status': 'provider_pending',
        'workflow_status': 'provider_pending',
      });

      expect(provider.flightRequests, isNotEmpty);
      final request = provider.flightRequests.first;

      expect(request['status'], 'provider_pending');
      expect(request['workflow_status'], 'provider_pending');
      expect(resolveClientWorkflowStage(request), 'provider_pending');
    });

    test('keeps a created request only once for the same id', () {
      final provider = ReservationProvider();
      const response = {
        'flight_request': {
          'id': 'req_once',
          'origin': 'MMTO',
          'destination': 'MMVA',
          'passengers': 2,
        },
      };

      provider.rememberCreatedFlightRequest(response);
      provider.rememberCreatedFlightRequest(response);

      expect(
        provider.flightRequests.where((item) => item['id'] == 'req_once'),
        hasLength(1),
      );
    });

    test('resetForm clears a successful draft for the next search', () {
      final provider =
          ReservationProvider()
            ..passengers = 2
            ..quoteMatches = [
              {'id': 'match-1'},
            ]
            ..selectedQuoteMatch = {'id': 'match-1'};

      provider.resetForm();

      expect(provider.passengers, 1);
      expect(provider.routes, hasLength(1));
      expect(provider.quoteMatches, isEmpty);
      expect(provider.selectedQuoteMatch, isNull);
      expect(provider.quotePreviewState, QuotePreviewState.idle);
    });

    test(
      'failed flight request creation preserves the draft for retry',
      () async {
        final idempotencyKeys = <String?>[];
        final provider = ReservationProvider(
          apiClient: _api((request) async {
            expect(request.url.path, '/api/v1/client/flight-requests');
            idempotencyKeys.add(request.headers['idempotency-key']);
            return _json(422, {'message': 'La fecha ya no es valida.'});
          }),
        );
        addTearDown(provider.dispose);
        _seedValidFlightRequest(provider);

        await expectLater(
          provider.createFlightRequestForMatch({
            'id': 'match-1',
            'match_id': 'match-1',
            'aircraft_id': 'aircraft-1',
          }),
          throwsA(isA<ApiException>()),
        );

        expect(provider.passengers, 2);
        expect(provider.routes.single.fromAirport?.icao, 'MMTO');
        expect(provider.routes.single.toAirport?.icao, 'MMVA');
        expect(provider.routes.single.startDate, DateTime.utc(2027, 1, 2, 10));

        await expectLater(
          provider.createFlightRequestForMatch({
            'id': 'match-1',
            'match_id': 'match-1',
            'aircraft_id': 'aircraft-1',
          }),
          throwsA(isA<ApiException>()),
        );
        expect(idempotencyKeys, hasLength(2));
        expect(idempotencyKeys.first, isNotEmpty);
        expect(idempotencyKeys[1], idempotencyKeys.first);
      },
    );
  });

  test(
    'restoring a search keeps aircraft results and restores named airports',
    () {
      final provider = ReservationProvider();
      final aircraft = Aircraft.fromJson({
        'id': 'aircraft_550',
        'name': 'Cessna Citation II (550)',
        'aircraft_type': 'Light Jet',
        'capacity_passengers': 7,
      });
      final origin = Airport.fromJson({
        'name': 'Aeropuerto Internacional de Los Cabos',
        'iata': 'SJD',
        'icao': 'MMSD',
        'city': 'San José del Cabo',
      });
      final destination = Airport.fromJson({
        'name': 'Aeropuerto Internacional de Toluca',
        'iata': 'TLC',
        'icao': 'MMTO',
        'city': 'Toluca',
      });
      provider.aircraftFleet = [aircraft];
      provider.airports = [origin, destination];

      provider.restoreSearchDraft({
        'passengers': 1,
        'selected_aircraft_id': 'aircraft_550',
        'routes': [
          {
            'origin': 'MMSD',
            'destination': 'MMTO',
            'departure_datetime': '2026-07-27T15:30:00',
            'passengers': 1,
          },
        ],
      });

      expect(provider.aircraftFleet, contains(same(aircraft)));
      expect(provider.selectedAircraft, same(aircraft));
      expect(
        provider.routes.single.fromAirport?.name,
        'Aeropuerto Internacional de Los Cabos',
      );
      expect(
        provider.routes.single.toAirport?.name,
        'Aeropuerto Internacional de Toluca',
      );
    },
  );

  group('ReservationProvider flight history deduplication', () {
    test('TEST 1: same reservation_id merges into one record', () async {
      final provider = await _loadWorkspaceWithRows(
        requests: [
          _flightHistoryRow(
            reservationId: '39',
            flightRequestId: '201',
            requestNumber: 'REQ-201',
          ),
        ],
        reservations: [
          _flightHistoryRow(
            reservationId: '39',
            flightRequestId: '201',
            requestNumber: 'REQ-201',
          ),
        ],
      );

      expect(provider.flightRequests, hasLength(1));
    });

    test('TEST 2: same flight_request_id merges into one record', () async {
      final provider = await _loadWorkspaceWithRows(
        requests: [
          _flightHistoryRow(
            flightRequestId: '206',
            requestNumber: 'REQ-206',
            reservationId: null,
          ),
        ],
        reservations: [
          _flightHistoryRow(
            flightRequestId: '206',
            requestNumber: 'REQ-206',
            reservationId: null,
          ),
        ],
      );

      expect(provider.flightRequests, hasLength(1));
    });

    test(
      'TEST 3: different strong ids with same business key stay as two records',
      () async {
        final provider = await _loadWorkspaceWithRows(
          requests: [
            _flightHistoryRow(
              reservationId: '100',
              flightRequestId: '200',
              requestNumber: 'REQ-200',
            ),
          ],
          reservations: [
            _flightHistoryRow(
              reservationId: '101',
              flightRequestId: '201',
              requestNumber: 'REQ-201',
            ),
          ],
        );

        expect(provider.flightRequests, hasLength(2));
      },
    );

    test(
      'TEST 4: one row with ids and one without ids merges when business key matches',
      () async {
        final provider = await _loadWorkspaceWithRows(
          requests: [
            _flightHistoryRow(
              reservationId: null,
              flightRequestId: null,
              requestNumber: null,
            ),
          ],
          reservations: [
            _flightHistoryRow(
              reservationId: '39',
              flightRequestId: '201',
              requestNumber: 'REQ-201',
            ),
          ],
        );

        expect(provider.flightRequests, hasLength(1));
      },
    );

    test(
      'TEST 5: both rows without ids merge when business key matches',
      () async {
        final provider = await _loadWorkspaceWithRows(
          requests: [
            _flightHistoryRow(
              reservationId: null,
              flightRequestId: null,
              requestNumber: null,
            ),
          ],
          reservations: [
            _flightHistoryRow(
              reservationId: null,
              flightRequestId: null,
              requestNumber: null,
            ),
          ],
        );

        expect(provider.flightRequests, hasLength(1));
      },
    );

    test(
      'TEST 6: different business key without ids keeps separate records',
      () async {
        final provider = await _loadWorkspaceWithRows(
          requests: [
            _flightHistoryRow(
              reservationId: null,
              flightRequestId: null,
              requestNumber: null,
              destination: 'MMGL',
            ),
          ],
          reservations: [
            _flightHistoryRow(
              reservationId: null,
              flightRequestId: null,
              requestNumber: null,
              destination: 'MMAN',
            ),
          ],
        );

        expect(provider.flightRequests, hasLength(2));
      },
    );

    test(
      'workspace 401 does not invoke global session expiration handler',
      () async {
        var unauthorizedCalled = false;
        final api = _api((request) async {
          if (request.url.path.endsWith('/cliente/dashboard')) {
            return _json(401, {'message': 'Unauthenticated.'});
          }
          return _json(200, {'data': []});
        });
        api
          ..setToken('still-valid-locally')
          ..setUnauthorizedHandler(() async {
            unauthorizedCalled = true;
          });

        final provider = _WorkspaceTestReservationProvider(apiClient: api);
        addTearDown(provider.dispose);

        await provider.loadClientWorkspaceData(force: true);

        expect(api.hasToken, isTrue);
        expect(unauthorizedCalled, isFalse);
        expect(provider.workspaceMessage, contains('Reintenta'));
      },
    );

    test(
      'workspace timeout preserves session and reports retryable error',
      () async {
        final api = _api((request) async {
          if (request.url.path.endsWith('/dashboard')) {
            throw http.ClientException('simulated timeout');
          }
          return _json(200, {'data': []});
        })..setToken('still-valid-locally');

        final provider = _WorkspaceTestReservationProvider(apiClient: api);
        addTearDown(provider.dispose);

        await provider.loadClientWorkspaceData(force: true);

        expect(api.hasToken, isTrue);
        expect(provider.workspaceMessage, contains('Conservamos'));
      },
    );
  });
}

class _OnlineAirportReservationProvider extends ReservationProvider {
  _OnlineAirportReservationProvider({
    required super.apiClient,
    required super.cacheService,
  });

  @override
  Future<bool> checkInternetConnection() async => true;
}

class _AirportCaptureCache extends LocalCacheService {
  List<Map<String, dynamic>> cachedAirports = [];

  @override
  Future<void> cacheAirports(List<Map<String, dynamic>> airports) async {
    cachedAirports =
        airports.map((airport) => Map<String, dynamic>.from(airport)).toList();
  }

  @override
  Future<void> cacheAircraft(List<Map<String, dynamic>> aircraft) async {}

  @override
  Future<void> cacheReservations(
    List<Map<String, dynamic>> reservations,
  ) async {}

  @override
  Future<void> setMetadata(String key, String value) async {}
}

class _WorkspaceTestReservationProvider extends ReservationProvider {
  _WorkspaceTestReservationProvider({required super.apiClient});

  @override
  Future<void> loadInitialData() async {
    isLoadingData = false;
    notifyListeners();
  }
}

Future<ReservationProvider> _loadWorkspaceWithRows({
  required List<Map<String, dynamic>> requests,
  required List<Map<String, dynamic>> reservations,
}) async {
  final api = ApiClient.forTesting(
    baseUrl: 'https://api.example.test',
    httpClient: MockClient((request) async {
      final payload = switch (request.url.path) {
        '/cliente/dashboard' => <String, dynamic>{},
        '/client/flight-requests' => <String, dynamic>{
          'flight_requests': requests,
        },
        '/cliente/reservas' => <String, dynamic>{'reservations': reservations},
        '/client/aircraft' => <String, dynamic>{'data': []},
        _ => <String, dynamic>{'message': 'not found'},
      };
      final statusCode =
          request.url.path == '/cliente/dashboard' ||
                  request.url.path == '/client/flight-requests' ||
                  request.url.path == '/cliente/reservas' ||
                  request.url.path == '/client/aircraft'
              ? 200
              : 404;

      return http.Response(
        jsonEncode(payload),
        statusCode,
        headers: {'content-type': 'application/json'},
      );
    }),
  );
  api.setToken('test-token');

  final provider = _WorkspaceTestReservationProvider(apiClient: api);
  addTearDown(provider.dispose);
  await provider.loadClientWorkspaceData(force: true);
  return provider;
}

Map<String, dynamic> _flightHistoryRow({
  String? reservationId = '39',
  String? flightRequestId = '201',
  String? requestNumber = 'REQ-201',
  String aircraftId = '12',
  String aircraftModel = 'HAWKER 800XPI',
  String origin = 'MMTO',
  String destination = 'MMAN',
  String departureDatetime = '2026-08-21T09:00:00.000000Z',
  int passengers = 3,
}) {
  return {
    if (reservationId != null) 'reservation_id': reservationId,
    if (flightRequestId != null) 'flight_request_id': flightRequestId,
    if (requestNumber != null) 'request_number': requestNumber,
    'assigned_aircraft_id': aircraftId,
    'assigned_aircraft_model': aircraftModel,
    'origin': origin,
    'destination': destination,
    'departure_datetime': departureDatetime,
    'passengers': passengers,
    'status': 'reserved',
    'workflow_status': 'provider_pending',
  };
}

void _seedValidFlightRequest(ReservationProvider provider) {
  provider.routes.first
    ..fromAirport = _airport('Toluca', 'MMTO', 'TLC')
    ..toAirport = _airport('Monterrey', 'MMVA', 'MTY')
    ..startDate = DateTime.utc(2027, 1, 2, 10);
  provider.passengers = 2;
}

ApiClient _api(MockClientHandler handler) => ApiClient.forTesting(
  baseUrl: 'https://api.example.test/api/v1',
  httpClient: MockClient(handler),
);

http.Response _json(int status, Map<String, dynamic> payload) => http.Response(
  jsonEncode(payload),
  status,
  headers: {'content-type': 'application/json'},
);

Airport _airport(String city, String icao, String iata) =>
    Airport(name: city, city: city, icao: icao, iata: iata, lat: 0, lng: 0);
