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
    expect(tester.widget<OutlinedButton>(addRouteButton).onPressed, isNotNull);
    await tester.ensureVisible(addRouteButton);
    await tester.pumpAndSettle();
    await tester.tap(addRouteButton);
    await tester.pumpAndSettle();
    expect(reservation.routes, hasLength(2));
    expect(find.text('TRAMO 2'), findsOneWidget);
    expect(_searchTapHandler(tester), isNull);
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
