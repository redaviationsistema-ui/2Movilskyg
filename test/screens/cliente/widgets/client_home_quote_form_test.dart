import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:red_sky/core/cliente_api.dart';
import 'package:red_sky/core/flight_itinerary_validation.dart';
import 'package:red_sky/models/aeropuerto.dart';
import 'package:red_sky/providers/proveedor_autenticacion.dart';
import 'package:red_sky/providers/proveedor_reservaciones.dart';
import 'package:red_sky/screens/reservation/pantalla_reservacion.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'home quote form shows return fields for Redondo and blocks incomplete return',
    (tester) async {
      final api = _api();
      final auth = AuthProvider(api: api);
      final reservation = _HomeReservationProvider(api);
      addTearDown(auth.dispose);
      addTearDown(reservation.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<ReservationProvider>.value(
              value: reservation,
            ),
          ],
          child: const MaterialApp(home: ReservationScreen()),
        ),
      );
      await tester.pumpAndSettle();

      reservation.routes.first
        ..fromAirport = _airport('Toluca', 'MMTO', 'TLC')
        ..toAirport = _airport('Guaymas', 'MMGM', 'GYM')
        ..startDate = DateTime(2026, 8, 3, 9);
      await tester.pump();

      expect(find.text('Solo ida'), findsOneWidget);
      expect(find.text('Vuelo de regreso'), findsNothing);

      await tester.tap(find.text('Redondo'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 240));

      expect(find.text('Vuelo de regreso'), findsOneWidget);
      expect(find.text('Regreso'), findsOneWidget);
      expect(find.text('Hora'), findsNWidgets(2));
      expect(
        tester.getTopLeft(find.text('Regreso')).dy,
        lessThan(tester.getTopLeft(find.text('Pasajeros')).dy),
      );
      expect(_searchTapHandler(tester), isNull);
    },
  );

  testWidgets('home quote form keeps the dynamic Multidestino state', (
    tester,
  ) async {
    final api = _api();
    final auth = AuthProvider(api: api);
    final reservation = _HomeReservationProvider(api);
    addTearDown(auth.dispose);
    addTearDown(reservation.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<ReservationProvider>.value(value: reservation),
        ],
        child: const MaterialApp(home: ReservationScreen()),
      ),
    );
    await tester.pumpAndSettle();
    reservation.routes.first
      ..fromAirport = _airport('Toluca', 'MMTO', 'TLC')
      ..toAirport = _airport('Guaymas', 'MMGM', 'GYM')
      ..startDate = DateTime(2026, 8, 3, 9);
    await tester.pump();

    await tester.tap(find.text('Multidestino'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));

    expect(find.text('TRAMO 1'), findsOneWidget);
    final addRouteButton = find.widgetWithText(
      OutlinedButton,
      '+ Agregar otro destino',
    );
    expect(addRouteButton, findsOneWidget);
    final addRoute = tester.widget<OutlinedButton>(addRouteButton).onPressed;
    expect(addRoute, isNotNull);
    addRoute!();
    await tester.pumpAndSettle();
    expect(reservation.routes, hasLength(2));
    expect(find.text('Tramo 2'), findsOneWidget);
    expect(_searchTapHandler(tester), isNull);
  });

  testWidgets('home Redondo transfers the selected return into the itinerary', (
    tester,
  ) async {
    final api = _api();
    final auth = AuthProvider(api: api);
    final reservation = _HomeReservationProvider(api);
    addTearDown(auth.dispose);
    addTearDown(reservation.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<ReservationProvider>.value(value: reservation),
        ],
        child: const MaterialApp(home: ReservationScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final departure = DateTime.now().add(const Duration(days: 2));
    reservation.setFromAirport(0, _airport('Toluca', 'MMTO', 'TLC'));
    reservation.setToAirport(0, _airport('Guaymas', 'MMGM', 'GYM'));
    reservation.setStartDate(
      0,
      DateTime(departure.year, departure.month, departure.day, 9),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Redondo'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Regreso'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Regreso'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Seleccionar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    final search = find.text('Buscar vuelos');
    await tester.ensureVisible(search);
    await tester.pumpAndSettle();
    expect(_searchTapHandler(tester), isNotNull);
    await tester.tap(search);
    await tester.pump(const Duration(milliseconds: 350));

    expect(reservation.routes, hasLength(2));
    expect(reservation.routes[1].fromAirport?.icao, 'MMGM');
    expect(reservation.routes[1].toAirport?.icao, 'MMTO');
    expect(
      reservation.routes[1].startDate,
      DateTime(departure.year, departure.month, departure.day, 17),
    );
  });

  test(
    'same-day return is valid only when its local time follows departure',
    () {
      final date = DateTime(2026, 8, 3);
      expect(
        isCompatibleReturnFlightTime(
          departureDate: date,
          departureTime: const TimeOfDay(hour: 9, minute: 0),
          returnDate: date,
          returnTime: const TimeOfDay(hour: 17, minute: 0),
        ),
        isTrue,
      );
      expect(
        isCompatibleReturnFlightTime(
          departureDate: date,
          departureTime: const TimeOfDay(hour: 9, minute: 0),
          returnDate: date,
          returnTime: const TimeOfDay(hour: 9, minute: 0),
        ),
        isFalse,
      );
    },
  );
}

VoidCallback? _searchTapHandler(WidgetTester tester) {
  final searchLabel = find.text('Buscar vuelos');
  final button =
      find
          .ancestor(of: searchLabel, matching: find.byType(GestureDetector))
          .first;
  return tester.widget<GestureDetector>(button).onTap;
}

ApiClient _api() => ApiClient.forTesting(
  baseUrl: 'https://api.example.test/api/v1',
  httpClient: MockClient((_) async => throw StateError('Unexpected request')),
);

Airport _airport(String city, String icao, String iata) =>
    Airport(name: city, city: city, icao: icao, iata: iata, lat: 19, lng: -99);

class _HomeReservationProvider extends ReservationProvider {
  _HomeReservationProvider(ApiClient api) : super(apiClient: api);

  @override
  Future<void> loadInitialData() async {}

  @override
  Future<void> loadClientWorkspaceData({bool force = false}) async {}
}
