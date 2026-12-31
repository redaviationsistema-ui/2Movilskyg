import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:red_sky/core/auth/secure_session_storage.dart';
import 'package:red_sky/core/cliente_api.dart';
import 'package:red_sky/providers/proveedor_autenticacion.dart';
import 'package:red_sky/providers/proveedor_reservaciones.dart';
import 'package:red_sky/screens/cliente/views/pantalla_contrato_cliente.dart';

class _MemorySession implements SessionStorage {
  @override
  Future<String?> readToken() async => null;

  @override
  Future<void> writeToken(String token) async {}

  @override
  Future<void> deleteToken() async {}
}

void main() {
  late ApiClient api;
  late AuthProvider auth;
  late ReservationProvider reservations;

  setUpAll(() async => initializeDateFormatting('es'));

  setUp(() {
    api = ApiClient.forTesting(
      baseUrl: 'https://127.0.0.1:8080',
      httpClient: MockClient((http.Request request) async {
        return http.Response('{}', 404);
      }),
    );
    auth = AuthProvider(api: api, sessionStorage: _MemorySession());
    reservations = ReservationProvider(apiClient: api);
  });

  tearDown(() {
    auth.dispose();
    reservations.dispose();
  });

  Widget screen(Map<String, dynamic> request, {VoidCallback? onContinue}) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ChangeNotifierProvider<ReservationProvider>.value(value: reservations),
      ],
      child: MaterialApp(
        home: ClientContractScreen(
          request: request,
          onConfirm: () {},
          onContinueToPayment: onContinue,
          showBackButton: false,
        ),
      ),
    );
  }

  testWidgets(
    'does not invent Charter legs from root endpoints or return date',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        screen({
          'workflow_status': 'contract_pending',
          'contract': {
            'terms_snapshot': {'itinerary_segments': []},
          },
          'legs': [
            {'leg_order': 1, 'origin': 'MMTO', 'destination': 'MMPR'},
          ],
          'origin_icao_code': 'MMTO',
          'origin_city': 'Toluca',
          'destination_icao_code': 'MMPR',
          'destination_city': 'Puerto Vallarta',
          'departure_datetime': '2026-12-30T09:30:00',
          'return_datetime': '2027-01-02T17:15:00',
          'aircraft_name': 'Learjet 45',
          'passengers': 6,
          'currency': 'MXN',
          'final_price': 125000,
          'deposit_amount': 50000,
          'balance_amount': 75000,
        }),
      );
      await tester.pumpAndSettle();

      expect(find.text('Contrato de vuelo'), findsOneWidget);
      expect(find.text('MMTO'), findsNothing);
      expect(find.text('MMPR'), findsNothing);
      expect(find.text('Vuelo de ida'), findsNothing);
      expect(find.text('Vuelo de regreso'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('RESUMEN COMERCIAL'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text(r'$125,000.00 MXN'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('He leído el resumen del contrato y acepto los términos.'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('He leído el resumen del contrato y acepto los términos.'),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tu firma es el siguiente paso'), findsOneWidget);
      expect(find.text('Revisar y firmar contrato →'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('stale payment_pending workflow cannot bypass DocuSign', (
    tester,
  ) async {
    var continued = false;
    await tester.pumpWidget(
      screen({
        'workflow_status': 'payment_pending',
      }, onContinue: () => continued = true),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('He leído el resumen del contrato y acepto los términos.'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(
      find.text('He leído el resumen del contrato y acepto los términos.'),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tu firma es el siguiente paso'), findsOneWidget);
    expect(find.text('Revisar y firmar contrato →'), findsOneWidget);
    expect(find.text('Continuar al pago →'), findsNothing);
    expect(continued, isFalse);
    expect(tester.takeException(), isNull);
  });

  Map<String, dynamic> leg(String origin, String destination, String date) => {
    'origin_icao': origin,
    'origin_city': 'Ciudad $origin',
    'destination_icao': destination,
    'destination_city': 'Ciudad $destination',
    'departure_datetime': date,
  };

  testWidgets('renders a one way segment and preserves a cross year date', (
    tester,
  ) async {
    await tester.pumpWidget(
      screen({
        'trip_type': 'one_way',
        'legs': [leg('MMTO', 'MMPR', '2026-12-31T23:40:00')],
      }),
    );
    await tester.pumpAndSettle();

    expect(find.text('Vuelo sencillo'), findsAtLeastNWidgets(1));
    expect(find.text('MMTO'), findsOneWidget);
    expect(find.text('MMPR'), findsOneWidget);
    expect(find.text('31 dic 2026'), findsOneWidget);
    expect(find.text('23:40'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders three ordered multi city segments', (tester) async {
    await tester.pumpWidget(
      screen({
        'trip_type': 'multi_leg',
        'legs': [
          leg('MMTO', 'MMPR', '2026-12-31T09:00:00'),
          leg('MMPR', 'MMUN', '2027-01-02T12:30:00'),
          leg('MMUN', 'MMTO', '2027-01-04T18:15:00'),
        ],
      }),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tramo 1'), findsOneWidget);
    expect(find.text('Tramo 2'), findsOneWidget);
    expect(find.text('Tramo 3'), findsOneWidget);
    expect(find.text('Ver itinerario completo'), findsNothing);
    expect(find.text('2 ene 2027'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows separate outbound and return data for round trips', (
    tester,
  ) async {
    await tester.pumpWidget(
      screen({
        'trip_type': 'round_trip',
        'legs': [
          {
            ...leg('MMTO', 'MMPR', '2026-12-30T09:30:00'),
            'arrival_datetime': '2026-12-30T11:00:00',
            'estimated_duration': '1 h 30 min',
            'aircraft_name': 'Learjet 45',
          },
          {
            ...leg('MMPR', 'MMTO', '2027-01-02T17:15:00'),
            'arrival_datetime': '2027-01-02T18:45:00',
            'estimated_duration': '1 h 30 min',
            'aircraft_name': 'Citation CJ3',
          },
        ],
      }),
    );
    await tester.pumpAndSettle();

    expect(find.text('Vuelo de ida'), findsOneWidget);
    expect(find.text('Vuelo de regreso'), findsOneWidget);
    expect(find.text('Learjet 45'), findsOneWidget);
    expect(find.text('Citation CJ3'), findsOneWidget);
    expect(find.text('30 dic 2026'), findsAtLeastNWidgets(1));
    expect(find.text('2 ene 2027'), findsAtLeastNWidgets(1));
    expect(find.text('11:00'), findsOneWidget);
    expect(find.text('18:45'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('expands an itinerary with five segments without a segment cap', (
    tester,
  ) async {
    final legs = List.generate(
      5,
      (index) => leg(
        'M${index}TO',
        'M${index + 1}PR',
        '2027-01-${(index + 1).toString().padLeft(2, '0')}T10:00:00',
      ),
    );
    await tester.pumpWidget(screen({'trip_type': 'multi_leg', 'legs': legs}));
    await tester.pumpAndSettle();

    expect(find.text('Tramo 1'), findsOneWidget);
    expect(find.text('Tramo 2'), findsOneWidget);
    expect(find.text('Tramo 3'), findsNothing);
    final expand = find.text('Ver itinerario completo');
    await tester.ensureVisible(expand);
    await tester.tap(expand);
    await tester.pumpAndSettle();

    for (var number = 1; number <= 5; number++) {
      expect(find.text('Tramo $number'), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('omits unavailable optional segment details on a small screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      screen({
        'trip_type': 'multi_leg',
        'legs': [
          {
            'origin_icao': 'MMTO',
            'destination_icao': 'MMPR',
            'departure_datetime': '2026-12-31T08:15:00',
          },
          {
            'origin_icao': 'MMPR',
            'destination_icao': 'MMUN',
            'departure_datetime': '2027-01-01T11:45:00',
          },
          {
            'origin_icao': 'MMUN',
            'destination_icao': 'MMTO',
            'departure_datetime': '2027-01-02T19:20:00',
          },
        ],
      }),
    );
    await tester.pumpAndSettle();

    expect(find.text('MMTO'), findsAtLeastNWidgets(1));
    expect(find.text('Hora de llegada'), findsNothing);
    expect(find.text('Duración estimada'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
