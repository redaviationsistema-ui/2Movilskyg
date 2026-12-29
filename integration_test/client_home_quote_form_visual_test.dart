import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:provider/provider.dart';
import 'package:red_sky/core/cliente_api.dart';
import 'package:red_sky/models/aeropuerto.dart';
import 'package:red_sky/providers/proveedor_autenticacion.dart';
import 'package:red_sky/providers/proveedor_reservaciones.dart';
import 'package:red_sky/screens/cliente/pantalla_espacio_movil_cliente.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('renders the client home Charter form modes on iPhone', (
    tester,
  ) async {
    final api = ApiClient.forTesting(
      baseUrl: 'https://api.example.test/api/v1',
      httpClient: MockClient(
        (_) async => throw StateError('Unexpected request'),
      ),
    );
    final auth = AuthProvider(api: api);
    final reservation = _HomeReservationProvider(api);
    final captureKey = GlobalKey();
    addTearDown(auth.dispose);
    addTearDown(reservation.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
          ChangeNotifierProvider<ReservationProvider>.value(value: reservation),
        ],
        child: MaterialApp(
          home: RepaintBoundary(
            key: captureKey,
            child: const ClientMobileWorkspaceScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    reservation.setFromAirport(0, _airport('Toluca', 'MMTO', 'TLC'));
    reservation.setToAirport(0, _airport('Guaymas', 'MMGM', 'GYM'));
    reservation.setStartDate(0, DateTime(2027, 8, 3, 9));
    await tester.pumpAndSettle();

    expect(find.text('Cotiza tu vuelo'), findsOneWidget);
    expect(find.text('Vuelo de regreso'), findsNothing);
    expect(_searchTapHandler(tester), isNotNull);
    await _capture(captureKey, 'skygroup_home_solo_ida');

    _selectTripMode(tester, 'Redondo');
    await tester.pumpAndSettle();
    expect(find.text('Vuelo de regreso'), findsOneWidget);
    expect(find.text('Regreso'), findsOneWidget);
    expect(find.text('Hora'), findsNWidgets(2));
    expect(_searchTapHandler(tester), isNull);
    await tester.ensureVisible(find.text('Regreso'));
    await tester.pumpAndSettle();
    await _capture(captureKey, 'skygroup_home_redondo');

    _selectTripMode(tester, 'Multidestino');
    await tester.pumpAndSettle();
    expect(find.text('TRAMO 1'), findsOneWidget);
    expect(find.text('+ Agregar otro destino'), findsOneWidget);
    expect(_searchTapHandler(tester), isNull);
    final addButton = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, '+ Agregar otro destino'),
    );
    expect(
      addButton.onPressed,
      isNotNull,
      reason: 'route 1 should be complete',
    );
    await tester.ensureVisible(find.text('+ Agregar otro destino'));
    await tester.pumpAndSettle();
    tester
        .widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, '+ Agregar otro destino'),
        )
        .onPressed!
        .call();
    await tester.pumpAndSettle();
    expect(find.text('Tramo 2'), findsOneWidget);
    await tester.ensureVisible(find.text('Tramo 2'));
    await tester.pumpAndSettle();
    await _capture(captureKey, 'skygroup_home_multidestino');
    expect(tester.takeException(), isNull);
  });
}

void _selectTripMode(WidgetTester tester, String label) {
  final gestureFinder =
      find
          .ancestor(
            of: find.text(label),
            matching: find.byType(GestureDetector),
          )
          .first;
  tester.widget<GestureDetector>(gestureFinder).onTap!.call();
}

Future<void> _capture(GlobalKey key, String name) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: 2);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  await File('/tmp/$name.png').writeAsBytes(data!.buffer.asUint8List());
  image.dispose();
  debugPrint('CLIENT_HOME_CHARTER_SCREENSHOT:$name');
}

VoidCallback? _searchTapHandler(WidgetTester tester) {
  final button =
      find
          .ancestor(
            of: find.text('Buscar vuelos'),
            matching: find.byType(GestureDetector),
          )
          .first;
  return tester.widget<GestureDetector>(button).onTap;
}

Airport _airport(String city, String icao, String iata) =>
    Airport(name: city, city: city, icao: icao, iata: iata, lat: 19, lng: -99);

class _HomeReservationProvider extends ReservationProvider {
  _HomeReservationProvider(ApiClient api) : super(apiClient: api);

  @override
  Future<void> loadInitialData() async {}

  @override
  Future<void> loadClientWorkspaceData({bool force = false}) async {}
}
