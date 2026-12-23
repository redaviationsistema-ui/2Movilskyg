import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:red_sky/core/auth/secure_session_storage.dart';
import 'package:red_sky/core/cliente_api.dart';
import 'package:red_sky/models/aeropuerto.dart';
import 'package:red_sky/models/empty_legs/empty_leg.dart';
import 'package:red_sky/models/empty_legs/empty_leg_booking.dart';
import 'package:red_sky/providers/proveedor_autenticacion.dart';
import 'package:red_sky/providers/proveedor_empty_legs.dart';
import 'package:red_sky/providers/proveedor_reservas_empty_legs.dart';
import 'package:red_sky/screens/cliente/empty_legs/empty_leg_format.dart';
import 'package:red_sky/screens/cliente/empty_legs/pantalla_empty_legs.dart';
import 'package:red_sky/services/servicio_empty_legs.dart';

Map<String, dynamic> flight(int id) => {
  'id': id,
  'aircraft': {'model': 'Citation'},
  'origin_airport': {
    'id': 7,
    'city': 'México',
    'iata': 'MEX',
    'timezone': 'America/Mexico_City',
  },
  'destination_airport': {
    'id': 8,
    'city': 'Cancún',
    'iata': 'CUN',
    'timezone': 'America/Cancun',
  },
  'departure_at': '2035-06-10T16:00:00.000000Z',
  'arrival_at': '2035-06-10T17:30:00.000000Z',
  'publication': {
    'status': 'published',
    'offered_seats': 3,
    'price_per_seat_minor': 245000,
    'currency': 'MXN',
    'deposit_percent': 50,
    'booking_deadline_at': '2035-06-10T14:00:00Z',
    'held_seats': 0,
    'confirmed_seats': 0,
    'available_seats': 3,
    'can_book': false,
    'availability_status': 'bookings_disabled',
  },
};

http.Response response(Object payload, [int status = 200]) => http.Response(
  jsonEncode(payload),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

ApiClient client(Future<http.Response> Function(http.Request) handle) =>
    ApiClient.forTesting(
      baseUrl: 'https://localhost/api/v1',
      httpClient: MockClient((request) {
        expect(request.method, 'GET');
        expect(request.url.host, 'localhost');
        return handle(request);
      }),
    )..setToken('fixture');

class _Session implements SessionStorage {
  String? token = 'fixture';
  @override
  Future<String?> readToken() async => token;
  @override
  Future<void> writeToken(String token) async => this.token = token;
  @override
  Future<void> deleteToken() async => token = null;
}

Map<String, dynamic> account(String role) => {
  'success': true,
  'login_context': {'effective_role': role},
  'user': {
    'id': 1,
    'name': 'Pruebas',
    'email': 'test@example.test',
    'role': role,
  },
};

class _NotifyingBookingProvider extends EmptyLegBookingProvider {
  @override
  bool get historyFullyLoaded => true;

  @override
  Future<void> loadAllHistory() async => notifyListeners();
}

void main() {
  test(
    'horarios usan IANA local, cambios estacionales y días de aeropuerto',
    () {
      final departure = emptyLegLocalDateTime(
        DateTime.parse('2024-03-10T06:30:00Z'),
        'America/New_York',
      );
      final arrival = emptyLegLocalDateTime(
        DateTime.parse('2024-03-10T07:30:00Z'),
        'America/New_York',
      );
      expect(departure?.timeLabel, '01:30');
      expect(arrival?.timeLabel, '03:30');
      expect(departure?.zoneLabel, 'GMT−5');
      expect(arrival?.zoneLabel, 'GMT−4');
      expect(departure?.isSameLocalDay(arrival!), isTrue);
      final losAngeles = emptyLegLocalDateTime(
        DateTime.parse('2024-01-02T01:30:00Z'),
        'America/Los_Angeles',
      );
      expect(losAngeles?.dateLabel, 'Lunes, 1 de enero de 2024');
      expect(losAngeles?.timeLabel, '17:30');
      expect(
        emptyLegDuration(const Duration(hours: 27, minutes: 5)),
        '1 d 3 h 05 min',
      );
      expect(emptyLegDate(null, 'America/Los_Angeles'), '—');
    },
  );

  test('tipos, campos opcionales, UTC, duración, moneda y redondeo', () {
    final leg = EmptyLeg.fromJson(flight(1))!;
    expect(leg.departure!.isUtc, isTrue);
    expect(leg.duration, const Duration(minutes: 90));
    expect(leg.publication!.estimatedDeposit, 122500);
    expect(
      leg.publication!.availabilityLabel(availableSeats: 3),
      'Apartados no habilitados',
    );
    expect(
      EmptyLegPublication.fromJson({
        'offered_seats': 5,
        'held_seats': 2,
        'confirmed_seats': 1,
        'available_seats': 2,
        'can_book': false,
        'availability_status': 'bookings_disabled',
        'booking_deadline_at': '2035-06-10T14:00:00Z',
      })!.availabilityLabel(availableSeats: 2),
      'Apartados no habilitados',
    );
    expect(
      EmptyLegPublication.fromJson({
        'available_seats': 2,
        'availability_status': 'closed',
        'booking_deadline_at': '2020-01-01T00:00:00Z',
      })!.availabilityLabel(availableSeats: 2),
      'Reservaciones cerradas',
    );
    expect(
      EmptyLegPublication.fromJson({
        'available_seats': null,
      })!.availabilityLabel(),
      'Disponibilidad no confirmada',
    );
    expect(
      EmptyLegPublication.fromJson({
        'available_seats': 0,
        'can_book': false,
      })!.availabilityLabel(availableSeats: 0),
      'Disponibilidad no confirmada',
    );
    expect(
      EmptyLegPublication.fromJson({
        'available_seats': 0,
        'can_book': false,
        'availability_status': 'sold_out',
        'booking_deadline_at': '2035-06-10T14:00:00Z',
      })!.availabilityLabel(availableSeats: 0),
      'Agotado',
    );
    final closing =
        EmptyLegPublication.fromJson({
          'available_seats': 2,
          'can_book': true,
          'availability_status': 'available',
          'booking_deadline_at': '2035-06-10T14:00:00Z',
        })!;
    expect(closing.canBookAt(DateTime.utc(2035, 6, 10, 13, 59)), isTrue);
    expect(closing.canBookAt(DateTime.utc(2035, 6, 10, 14)), isFalse);
    expect(
      closing.availabilityLabel(
        availableSeats: 2,
        now: DateTime.utc(2035, 6, 10, 14),
      ),
      'Reservaciones cerradas',
    );
    expect(emptyLegMoney(85000, 'USD'), '850.00 USD');
    expect(emptyLegMoney(245000, 'MXN'), '2,450.00 MXN');
    expect(emptyLegMoney(123, 'XYZ'), contains('unidades menores'));
    expect(
      emptyLegDate(leg.departure, leg.origin!.timezone),
      contains('10:00 h · GMT−6'),
    );
    expect(
      emptyLegDate(leg.arrival, leg.destination!.timezone),
      contains('12:30 h · GMT−5'),
    );
    expect(emptyLegDate(leg.arrival, 'inválida'), contains('17:30 h · UTC'));
    final selectedZoneLeg =
        EmptyLeg.fromJson({
          ...flight(9),
          'origin_timezone': 'Europe/Madrid',
          'destination_timezone': 'Europe/London',
          'origin_airport': {
            ...flight(9)['origin_airport'] as Map<String, dynamic>,
            'timezone': 'Europe/Madrid',
          },
          'destination_airport': {
            ...flight(9)['destination_airport'] as Map<String, dynamic>,
            'timezone': 'Europe/London',
          },
        })!;
    expect(selectedZoneLeg.origin?.timezone, 'Europe/Madrid');
    expect(selectedZoneLeg.destination?.timezone, 'Europe/London');
    final partial =
        EmptyLeg.fromJson({
          'id': '2',
          'departure_at': '2035-02-30T16:00:00Z',
          'aircraft': 9,
          'publication': {'status': 'future_status'},
        })!;
    expect(partial.departure, isNull);
    expect(partial.aircraft, isNull);
    expect(partial.publication!.status, 'future_status');
    expect(EmptyLeg.fromJson({'id': -1}), isNull);
    expect(() => EmptyLegPage.fromJson({}), throwsFormatException);
  });

  test(
    'cursor real, filtros, reintento, duplicados y fin de paginación',
    () async {
      final requests = <Map<String, String>>[];
      var failMore = true;
      final api = client((request) async {
        expect(request.headers['authorization'], 'Bearer fixture');
        final query = request.url.queryParameters;
        requests.add(query);
        if (query['after_id'] == '2') {
          if (failMore) {
            failMore = false;
            return response({'success': false}, 500);
          }
          return response({
            'empty_legs': [flight(2), flight(3)],
            'next_after_id': 2,
          });
        }
        return response({
          'empty_legs': [flight(1), flight(2)],
          'next_after_id': 2,
        });
      });
      final state = EmptyLegProvider(service: EmptyLegService(api: api));
      addTearDown(state.dispose);
      state.bindAccount('1');
      await Future<void>.delayed(Duration.zero);
      expect(requests.single, {'limit': '20'});
      await Future.wait([state.loadMore(), state.loadMore()]);
      expect(state.legs.map((leg) => leg.id), [1, 2]);
      expect(state.pageError, isNotNull);
      await state.loadMore();
      expect(state.legs.map((leg) => leg.id), [1, 2, 3]);
      expect(state.hasMore, isFalse);
      await state.loadMore();
      expect(requests, hasLength(3));
      await state.setFilters(
        origin: Airport(id: 7, name: 'MEX', city: '', lat: 1, lng: 1),
        destination: Airport(id: 8, name: 'CUN', city: '', lat: 1, lng: 1),
      );
      expect(requests.last, {
        'limit': '20',
        'origin_airport_id': '7',
        'destination_airport_id': '8',
      });
      await state.setFilters();
      expect(requests.last, {'limit': '20'});
      await state.refresh();
      expect(requests.last, {'limit': '20'});
    },
  );

  test(
    'ignora páginas antiguas al cambiar filtros y limpia al cerrar sesión',
    () async {
      final old = Completer<http.Response>();
      final api = client(
        (request) =>
            request.url.queryParameters.containsKey('origin_airport_id')
                ? Future.value(
                  response({
                    'empty_legs': [flight(2)],
                    'next_after_id': null,
                  }),
                )
                : old.future,
      );
      final state = EmptyLegProvider(service: EmptyLegService(api: api));
      addTearDown(state.dispose);
      state.bindAccount('1');
      expect(state.loading, isTrue);
      await state.setFilters(
        origin: Airport(id: 7, name: 'MEX', city: '', lat: 1, lng: 1),
      );
      old.complete(
        response({
          'empty_legs': [flight(1)],
          'next_after_id': 2,
        }),
      );
      await Future<void>.delayed(Duration.zero);
      expect(state.legs.single.id, 2);
      state.bindAccount(null);
      expect(state.legs, isEmpty);
      expect(state.origin, isNull);
      expect(state.detail, isNull);
    },
  );

  testWidgets('acceso desde Inicio y protección de rol', (tester) async {
    for (final role in ['provider', 'client']) {
      final auth = AuthProvider(
        api: client((_) async => response(account(role))),
        sessionStorage: _Session(),
      );
      await tester.runAsync(auth.bootstrapSession);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: auth,
          child: const MaterialApp(home: Scaffold(body: EmptyLegHomeCard())),
        ),
      );
      await tester.pump();
      if (role == 'client') {
        expect(find.text('Explorar vuelos'), findsOneWidget);
      } else {
        expect(find.text('Explorar vuelos'), findsNothing);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      auth.dispose();
    }
  });

  testWidgets('catálogo pequeño, detalle fresco, 404 y regreso actualizado', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var unavailable = false;
    var listCalls = 0;
    var detailCalls = 0;
    final longRouteFlight =
        flight(1)
          ..['origin_airport'] = {
            'id': 7,
            'city': 'San Miguel de Allende',
            'iata': 'SMA',
            'timezone': 'America/Mexico_City',
          }
          ..['destination_airport'] = {
            'id': 8,
            'city': 'Puerto Escondido, Oaxaca',
            'iata': 'PXM',
            'timezone': 'America/Mexico_City',
          }
          ..['publication'] = {
            ...(flight(1)['publication'] as Map<String, dynamic>),
            'currency': 'EUR',
            'can_book': true,
          };
    final api = client((request) async {
      final path = request.url.path;
      if (path.endsWith('/auth/me')) return response(account('client'));
      if (path.endsWith('/empty-legs/1')) {
        detailCalls++;
        unavailable = true;
        return response({'success': false}, 404);
      }
      expect(path, endsWith('/empty-legs'));
      listCalls++;
      return response({
        'empty_legs': unavailable ? [] : [longRouteFlight],
        'next_after_id': null,
      });
    });
    final auth = AuthProvider(api: api, sessionStorage: _Session());
    final bookings = _NotifyingBookingProvider();
    addTearDown(auth.dispose);
    addTearDown(bookings.dispose);
    await tester.runAsync(auth.bootstrapSession);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: auth,
        child: ChangeNotifierProvider<EmptyLegBookingProvider>.value(
          value: bookings,
          child: MaterialApp(
            home: EmptyLegCatalogScreen(
              createProvider:
                  () => EmptyLegProvider(service: EmptyLegService(api: api)),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Asientos ofrecidos · 3'), findsNothing);
    expect(find.text('Consultando tus viajes'), findsNothing);
    expect(find.text('Agotado'), findsNothing);
    expect(find.text('3 asientos'), findsOneWidget);
    expect(find.text('Vuelos disponibles'), findsOneWidget);
    expect(find.text('San Miguel de Allende'), findsOneWidget);
    expect(find.text('Puerto Escondido, Oaxaca'), findsOneWidget);
    expect(find.textContaining('EUR'), findsOneWidget);
    expect(find.text('Filtros'), findsNothing);
    final search = find.byType(TextField).first;
    await tester.enterText(search, 'pxm');
    await tester.pumpAndSettle();
    expect(find.text('Puerto Escondido, Oaxaca'), findsOneWidget);
    await tester.enterText(search, 'ciudad inexistente');
    await tester.pumpAndSettle();
    expect(
      find.text('No encontramos vuelos disponibles en este momento'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Limpiar búsqueda'));
    await tester.pumpAndSettle();
    expect(find.text('San Miguel de Allende'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('Ver vuelo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver vuelo'));
    await tester.pumpAndSettle();
    expect(find.text('Este vuelo ya no está disponible.'), findsOneWidget);
    expect(detailCalls, 1);
    await tester.tap(find.text('Volver al catálogo'));
    await tester.pumpAndSettle();
    expect(
      find.text('No encontramos vuelos disponibles en este momento'),
      findsOneWidget,
    );
    expect(listCalls, greaterThan(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'reservación propia no ofrece opciones ni abre detalle del vuelo',
    (tester) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = client((request) async {
        if (request.url.path.endsWith('/auth/me')) {
          return response(account('client'));
        }
        expect(request.url.path, endsWith('/empty-legs'));
        return response({
          'empty_legs': [flight(1)],
          'next_after_id': null,
        });
      });
      final auth = AuthProvider(api: api, sessionStorage: _Session());
      final bookings =
          _NotifyingBookingProvider()
            ..history = [
              EmptyLegBooking.fromJson({
                'id': 42,
                'folio': 'EL-42-OWN',
                'quantity': 1,
                'status': 'confirmed',
                'expires_at': '2035-06-10T15:00:00Z',
                'currency': 'MXN',
                'unit_price_minor': 245000,
                'total_minor': 245000,
                'deposit_percent': 50,
                'deposit_minor': 122500,
                'balance_minor': 122500,
                'actions': [],
                'financial': {
                  'status': 'partially_paid',
                  'paid_minor': 122500,
                  'net_paid_minor': 122500,
                  'outstanding_minor': 122500,
                },
                'empty_leg': flight(1),
                'passengers': [
                  {'position': 1, 'full_name': 'Pasajera Prueba'},
                ],
              }),
            ];
      addTearDown(auth.dispose);
      addTearDown(bookings.dispose);
      await tester.runAsync(auth.bootstrapSession);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: auth,
          child: ChangeNotifierProvider<EmptyLegBookingProvider>.value(
            value: bookings,
            child: MaterialApp(
              home: EmptyLegCatalogScreen(
                createProvider:
                    () => EmptyLegProvider(service: EmptyLegService(api: api)),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Mis reservaciones'), findsOneWidget);
      expect(find.text('Vuelos disponibles'), findsOneWidget);
      expect(
        find.text('No encontramos vuelos disponibles en este momento'),
        findsOneWidget,
      );
      await tester.tap(find.text('Mis reservaciones'));
      await tester.pumpAndSettle();
      expect(find.text('Ver opciones del vuelo'), findsNothing);
      expect(find.text('Ver vuelo'), findsNothing);
      expect(find.text('10:00'), findsOneWidget);
      expect(find.text('12:30'), findsOneWidget);
      expect(find.text('50% pagado'), findsOneWidget);
      expect(find.text('Importe total'), findsNothing);
      expect(find.text('10 jun'), findsOneWidget);
      expect(find.text('Ver resumen'), findsOneWidget);
      expect(find.text('Gestionar mi viaje'), findsNothing);
      expect(find.text('MEX'), findsNothing);
      expect(find.text('Citation'), findsNothing);
      expect(find.textContaining('Pasajeros'), findsNothing);
      await tester.tap(find.text('Ver resumen'));
      await tester.pumpAndSettle();
      expect(find.text('Gestionar mi viaje'), findsOneWidget);
      expect(find.text('Importe total'), findsNothing);
      expect(find.textContaining('Pasajeros'), findsNothing);
      expect(find.text('Agotado'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'un 401 real del cliente HTTP elimina catálogo, cursor y sesión',
    () async {
      var expired = false;
      final api = client((request) async {
        if (request.url.path.endsWith('/auth/me')) {
          return response(account('client'));
        }
        if (expired) return response({'success': false}, 401);
        return response({
          'empty_legs': [flight(1)],
          'next_after_id': 1,
        });
      });
      final session = _Session();
      final auth = AuthProvider(api: api, sessionStorage: session);
      final provider = EmptyLegProvider(service: EmptyLegService(api: api));
      void sync() =>
          provider.bindAccount(auth.isAuthenticated ? auth.user!.id : null);
      auth.addListener(sync);
      addTearDown(() {
        auth.removeListener(sync);
        auth.dispose();
        provider.dispose();
      });

      await auth.bootstrapSession();
      await Future<void>.delayed(Duration.zero);
      expect(provider.legs, hasLength(1));
      expect(provider.hasMore, isTrue);
      expired = true;
      await provider.refresh();
      await Future<void>.delayed(Duration.zero);
      expect(auth.isAuthenticated, isFalse);
      expect(api.hasToken, isFalse);
      expect(session.token, isNull);
      expect(provider.legs, isEmpty);
      expect(provider.hasMore, isFalse);
    },
  );

  test('mensajes seguros para sesión, acceso, conexión y espera', () {
    expect(
      emptyLegError(const ApiException('raw', statusCode: 401)),
      contains('sesión venció'),
    );
    expect(
      emptyLegError(const ApiException('raw', statusCode: 403)),
      contains('no tiene acceso'),
    );
    expect(
      emptyLegError(ApiException('raw', cause: TimeoutException('timeout'))),
      contains('tardó'),
    );
    expect(
      emptyLegError(
        ApiException('raw', cause: http.ClientException('network')),
      ),
      contains('conexión'),
    );
  });
}
