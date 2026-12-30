import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:red_sky/core/auth/secure_session_storage.dart';
import 'package:red_sky/core/cliente_api.dart';
import 'package:red_sky/providers/proveedor_autenticacion.dart';
import 'package:red_sky/providers/proveedor_reservaciones.dart';
import 'package:red_sky/screens/cliente/views/pantalla_contrato_cliente.dart';
import 'package:red_sky/screens/cliente/views/pantalla_historial_cliente.dart';
import 'package:red_sky/screens/cliente/views/pantalla_pago_cliente.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _email = String.fromEnvironment('PHASE_G_CLIENT_EMAIL');
const _password = String.fromEnvironment('PHASE_G_CLIENT_PASSWORD');
const _reservationId = String.fromEnvironment('PHASE_G_RESERVATION_ID');

class _MemorySession implements SessionStorage {
  String? value;
  @override
  Future<String?> readToken() async => value;
  @override
  Future<void> writeToken(String token) async => value = token;
  @override
  Future<void> deleteToken() async => value = null;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('same synthetic Charter contract, refund and history render', (tester) async {
    await initializeDateFormatting('es_MX');
    expect(_email, isNotEmpty);
    expect(_password, isNotEmpty);
    expect(_reservationId, isNotEmpty);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    final captureKey = GlobalKey();
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final auth = AuthProvider(sessionStorage: _MemorySession());
    await auth.signIn(email: _email, password: _password);
    expect(auth.isAuthenticated, isTrue, reason: auth.errorMessage);
    expect(auth.role, AppUserRole.client);
    final reservationResponse = await ApiClient.instance.getAuthorizedClientReservation(_reservationId);
    final reservation = Map<String, dynamic>.from(reservationResponse['reservation'] as Map);
    final flight = reservation['flight_request'] is Map
        ? Map<String, dynamic>.from(reservation['flight_request'] as Map)
        : <String, dynamic>{};
    final request = <String, dynamic>{
      ...flight,
      'id': flight['id'] ?? reservation['flight_request_id'],
      'flight_request_id': reservation['flight_request_id'],
      'reservation_id': reservation['id'],
      'contract_id': (reservation['contract'] as Map?)?['id'],
      'reservation': reservation,
    };
    final provider = ReservationProvider();
    await provider.loadClientWorkspaceData(force: true);
    debugPrint('PHASE_G_UI_FIXTURE:${jsonEncode({'reservation_id':reservation['id'],'contract_id':request['contract_id'],'flight_request_id':request['flight_request_id'],'status':reservation['status'],'payment_status':reservation['payment_status'],'financial_summary':(await ApiClient.instance.getClientCharterFinancialSummary(reservationId:_reservationId))['financial_summary']})}');

    Future<void> capture(String name, Finder expected) async {
      for (var i = 0; i < 80 && expected.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      expect(expected, findsWidgets);
      await tester.pump(const Duration(milliseconds: 700));
      final boundary = captureKey.currentContext!.findRenderObject()!
          as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('/tmp/phaseg_flutter_$name.png')
          .writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
      debugPrint('PHASE_G_SCREEN_READY:$name');
      await Future<void>.delayed(const Duration(seconds: 3));
    }

    Widget shell(Widget child) => MultiProvider(
      providers: [
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ChangeNotifierProvider<ReservationProvider>.value(value: provider),
      ],
      child: MaterialApp(
        home: RepaintBoundary(key: captureKey, child: child),
      ),
    );

    await tester.pumpWidget(shell(ClientContractScreen(
      request: request,
      onConfirm: () {},
      showBackButton: false,
    )));
    await capture('phase-g-charter-contract', find.text('Contrato de vuelo'));

    await tester.pumpWidget(shell(ClientPaymentScreen(
      request: request,
      onPaymentComplete: () async {},
      onOpenTrips: () {},
      showBackButton: false,
    )));
    await capture('phase-g-charter-financial-authorization-blocked', find.text('Pago reembolsado'));
    expect(find.text('Pago verificado'), findsNothing);
    expect(find.text('Pago con Stripe'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Resumen financiero oficial'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Resumen financiero oficial'), findsOneWidget);
    final summaryBoundary = captureKey.currentContext!.findRenderObject()!
        as RenderRepaintBoundary;
    final summaryImage = await summaryBoundary.toImage(pixelRatio: 2);
    final summaryBytes = await summaryImage.toByteData(
      format: ui.ImageByteFormat.png,
    );
    await File(
      '/tmp/phaseg_flutter_phase-g-charter-refund-financial-summary.png',
    ).writeAsBytes(summaryBytes!.buffer.asUint8List());
    summaryImage.dispose();
    debugPrint('PHASE_G_SCREEN_READY:phase-g-charter-refund-financial-summary');
    await Future<void>.delayed(const Duration(seconds: 3));

    SharedPreferences.setMockInitialValues({
      'client_flights_guide_completed_v1': true,
    });
    await tester.pumpWidget(shell(const ClientHistoryScreen(showBackButton: false)));
    await tester.pump(const Duration(seconds: 2));
    await capture('phase-g-charter-history', find.text('Tus vuelos'));
    final refundedHistoryRow = provider.flightRequests.firstWhere(
      (row) => '${row['reservation_id'] ?? ''}' == _reservationId,
    );
    expect(refundedHistoryRow['financial_status'], 'refunded');
    expect(find.text('PAGO REEMBOLSADO'), findsWidgets);
    expect(find.text('PAGO CONFIRMADO'), findsNothing);
    expect(tester.takeException(), isNull);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
