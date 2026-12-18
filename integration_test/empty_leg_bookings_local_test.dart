import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:provider/provider.dart';
import 'package:red_sky/core/cliente_api.dart';
import 'package:red_sky/main.dart' as app;
import 'package:red_sky/providers/proveedor_reservas_empty_legs.dart';
import 'package:red_sky/providers/proveedor_empty_legs.dart';
import 'package:red_sky/services/servicio_reservas_empty_legs.dart';
import 'package:red_sky/providers/proveedor_autenticacion.dart';
import 'package:red_sky/providers/proveedor_pagos_empty_legs.dart';
import 'package:red_sky/providers/proveedor_notificaciones_empty_legs.dart';
import 'package:red_sky/screens/cliente/empty_legs/pantalla_empty_legs.dart';
import 'package:red_sky/screens/cliente/empty_legs/pantalla_notificaciones_empty_legs.dart';
import 'package:red_sky/screens/cliente/views/pantalla_historial_cliente.dart';
import 'package:red_sky/screens/auth/pantalla_puerta_autenticacion.dart';
import 'package:red_sky/services/servicio_empty_legs.dart';

const _driver = String.fromEnvironment('EMPTY_LEGS_LOCAL_DRIVER');
const _driverKey = String.fromEnvironment('EMPTY_LEGS_LOCAL_DRIVER_KEY');
const _api = String.fromEnvironment('API_BASE_URL');
const _email = String.fromEnvironment('EMPTY_LEGS_LOCAL_EMAIL');
const _clientAUserId = String.fromEnvironment('EMPTY_LEGS_LOCAL_USER_ID');
const _password = String.fromEnvironment('EMPTY_LEGS_LOCAL_PASSWORD');
const _secondEmail = String.fromEnvironment('EMPTY_LEGS_LOCAL_SECOND_EMAIL');
const _targetLegId = int.fromEnvironment('EMPTY_LEGS_LOCAL_LEG_ID');
const _scenario = String.fromEnvironment('EMPTY_LEGS_LOCAL_SCENARIO');
const _captureScreenshots = bool.fromEnvironment(
  'EMPTY_LEGS_CAPTURE_SCREENSHOT',
);
const _proposalUuid = String.fromEnvironment('EMPTY_LEGS_PROPOSAL_UUID');
const _proposalDecision = String.fromEnvironment(
  'EMPTY_LEGS_PROPOSAL_DECISION',
);
const _sessionControlUrl = String.fromEnvironment(
  'EMPTY_LEGS_SESSION_CONTROL_URL',
);
const _sessionControlKey = String.fromEnvironment(
  'EMPTY_LEGS_SESSION_CONTROL_KEY',
);
const _sessionEmailA = String.fromEnvironment('EMPTY_LEGS_SESSION_EMAIL_A');
const _sessionEmailB = String.fromEnvironment('EMPTY_LEGS_SESSION_EMAIL_B');
const _sessionUserA = String.fromEnvironment('EMPTY_LEGS_SESSION_USER_A');
const _sessionUserB = String.fromEnvironment('EMPTY_LEGS_SESSION_USER_B');
const _sessionEmailC = String.fromEnvironment('EMPTY_LEG_SESSION_EMAIL_C');
const _sessionUserC = String.fromEnvironment('EMPTY_LEG_SESSION_USER_C');
const _sessionPassword = String.fromEnvironment('EMPTY_LEGS_SESSION_PASSWORD');
const _sessionBookingLeg = int.fromEnvironment(
  'EMPTY_LEGS_SESSION_BOOKING_LEG',
);
const _sessionConfirmedBooking = int.fromEnvironment(
  'EMPTY_LEGS_SESSION_CONFIRMED_BOOKING',
);

class _TestIntentStore extends EmptyLegIntentStore {
  EmptyLegIntent? intent;

  @override
  Future<EmptyLegIntent?> read() async => intent;

  @override
  Future<void> write(EmptyLegIntent? value) async => intent = value;
}

Future<void> _recoverLostResponse(int legId) async {
  final real = http.Client();
  final keys = <String?>[];
  int? firstId;
  final transport = MockClient((request) async {
    final forwarded =
        http.Request(request.method, request.url)
          ..headers.addAll(request.headers)
          ..bodyBytes = request.bodyBytes;
    final result = await http.Response.fromStream(await real.send(forwarded));
    if (request.url.path.endsWith('/empty-legs/$legId/bookings')) {
      expect(result.statusCode, 201);
      final response = jsonDecode(result.body) as Map<String, dynamic>;
      expect(jsonDecode(request.body), {'quantity': 1});
      keys.add(request.headers['idempotency-key']);
      if (keys.length == 1) {
        firstId = response['booking']['id'] as int;
        throw http.ClientException('Respuesta descartada tras el 201 local');
      }
    }
    return result;
  });
  final api = ApiClient.forTesting(baseUrl: _api, httpClient: transport);
  final journal = _TestIntentStore();
  final service = EmptyLegBookingService(api: api);
  final provider = EmptyLegBookingProvider(service: service, store: journal);
  final restarted = EmptyLegBookingProvider(service: service, store: journal);
  try {
    final login = await api.login(email: _secondEmail, password: _password);
    final fields = (login['data'] as Map?) ?? login;
    api.setToken(
      (login['token'] ?? fields['token'] ?? fields['access_token']) as String,
    );
    await provider.bindAccount('local-b');
    expect(
      await provider.submit(legId: legId, quantity: 1, available: 3),
      isNull,
    );
    expect(firstId, isNotNull);
    await restarted.bindAccount('local-b');
    final booking = await restarted.submit();
    expect(booking?.id, firstId);
    expect(booking?.status.name, 'held');
    expect(keys, hasLength(2));
    expect(keys.first, isNotNull);
    expect(keys.last, keys.first);
    expect(
      (await service.list(1)).bookings.where((entry) => entry.id == firstId),
      hasLength(1),
    );
    expect(await restarted.cancel(firstId!), true);
  } finally {
    provider.dispose();
    restarted.dispose();
    transport.close();
    real.close();
  }
}

bool _local(String value) {
  final uri = Uri.tryParse(value);
  return uri?.scheme == 'http' && uri?.host == '127.0.0.1';
}

Map<String, dynamic> _userFromResponse(Map<String, dynamic> response) {
  final data = response['data'];
  final value =
      response['user'] ??
      (data is Map ? data['user'] ?? data['account'] : null);
  return Map<String, dynamic>.from(value as Map);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'cliente aparta desde el CTA visible después de cerrar el tutorial',
    skip:
        _scenario != '8b1-cta' ||
        !_local(_api) ||
        _email.isEmpty ||
        _password.isEmpty ||
        _targetLegId <= 0,
    timeout: const Timeout(Duration(minutes: 3)),
    (tester) async {
      Future<void> wait(Finder finder) async {
        for (var i = 0; i < 180; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          final skipTour = find.text('Omitir').hitTestable();
          if (skipTour.evaluate().isNotEmpty) {
            await tester.tap(skipTour.first);
          }
          if (finder.evaluate().isNotEmpty) return;
        }
        final visibleText = find
            .byType(Text)
            .evaluate()
            .map((element) => (element.widget as Text).data)
            .whereType<String>()
            .toList(growable: false);
        // ignore: avoid_print
        print('EMPTY_LEGS_WAIT_DIAGNOSTIC finder=$finder visible=$visibleText');
        expect(finder, findsWidgets);
      }

      Future<void> tap(Finder finder) async {
        await wait(finder);
        await Scrollable.ensureVisible(
          tester.element(finder.first),
          alignment: .5,
        );
        await wait(finder.hitTestable());
        await tester.tap(finder.hitTestable().first);
        await tester.pump();
      }

      await app.main();
      await wait(find.byType(AuthGateScreen));
      final authContext = tester.element(find.byType(AuthGateScreen));
      final auth = authContext.read<AuthProvider>();
      await auth.signIn(email: _email, password: _password);
      expect(auth.isAuthenticated, isTrue);
      expect(auth.user?.id, _clientAUserId);
      expect(ApiClient.instance.baseUrl, _api);
      await ApiClient.instance.me();

      final emptyLegs = EmptyLegService(api: ApiClient.instance);
      final catalog = await emptyLegs.list();
      expect(catalog.legs.map((leg) => leg.id), contains(_targetLegId));
      final initialLeg = await emptyLegs.detail(_targetLegId);
      final initialPublication = initialLeg.publication!;
      final initialInventory = initialPublication.inventory;
      expect(initialPublication.canBookAt(DateTime.now().toUtc()), isTrue);
      expect(initialPublication.offeredSeats, greaterThan(1));
      expect(initialInventory.available, greaterThan(1));
      expect(
        initialInventory.available,
        lessThanOrEqualTo(initialPublication.offeredSeats!),
      );
      expect(
        initialPublication.deadline!.isAfter(DateTime.now().toUtc()),
        isTrue,
      );
      expect(
        initialInventory.available,
        initialPublication.offeredSeats! -
            initialInventory.held! -
            initialInventory.confirmed!,
      );
      final existingBookingIds =
          (await EmptyLegBookingService(
            api: ApiClient.instance,
          ).list(1)).bookings.map((booking) => booking.id).toSet();

      await tap(find.widgetWithText(TextButton, 'Explorar vuelos'));
      final card = find.byKey(ValueKey<int>(_targetLegId));
      await tester.scrollUntilVisible(
        card,
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(find.descendant(of: card, matching: find.text('Ver vuelo')));
      await wait(find.text('INFORMACIÓN COMERCIAL'));
      final bookingCta = find.text('Apartar lugares').last;
      await Scrollable.ensureVisible(tester.element(bookingCta), alignment: .5);
      await wait(bookingCta.hitTestable());
      expect(find.text('Asientos ofrecidos'), findsOneWidget);
      expect(find.text('Ofrecidos'), findsOneWidget);
      expect(find.text('Disponibles'), findsOneWidget);
      expect(
        find.text(initialPublication.offeredSeats!.toString()),
        findsWidgets,
      );
      expect(find.text(initialInventory.available!.toString()), findsWidgets);
      if (_captureScreenshots) {
        await IntegrationTestWidgetsFlutterBinding.instance.takeScreenshot(
          'empty-legs-8b1-cta-visible',
        );
        // Keep the real simulator on the visible CTA long enough for a local
        // screenshot capture while the test remains in the normal UI flow.
        // ignore: avoid_print
        print('EMPTY_LEGS_8B1_CTA_VISIBLE');
        await Future<void>.delayed(const Duration(seconds: 8));
      }
      await tap(find.byTooltip('Agregar lugar'));
      expect(find.text('2'), findsWidgets);
      expect(tester.widget<Text>(find.text('2').last).style?.fontSize, 18);
      expect(bookingCta.hitTestable(), findsOneWidget);
      await tap(bookingCta);
      await wait(find.text('Pasajeros del apartado'));

      final page = await EmptyLegBookingService(
        api: ApiClient.instance,
      ).list(1);
      final holds = page.bookings
          .where((booking) => booking.leg?.id == _targetLegId)
          .where((booking) => booking.status.name == 'held')
          .where((booking) => !existingBookingIds.contains(booking.id));
      expect(holds, isNotEmpty);
      final hold = holds.first;
      expect(hold.quantity, 2);
      expect(hold.amounts.total, hold.amounts.unit * hold.quantity);
      expect(
        hold.amounts.deposit,
        (hold.amounts.total * hold.amounts.depositPercent + 50) ~/ 100,
      );
      expect(hold.expiresAt.isAfter(DateTime.now().toUtc()), isTrue);
      final inventoryAfterHold =
          (await emptyLegs.detail(_targetLegId)).publication!.inventory;
      expect(inventoryAfterHold.held, initialInventory.held! + hold.quantity);
      expect(
        inventoryAfterHold.available,
        initialInventory.available! - hold.quantity,
      );
      if (_captureScreenshots) {
        await IntegrationTestWidgetsFlutterBinding.instance.takeScreenshot(
          'empty-legs-8b1-cta-booking-hold',
        );
      }

      final passengerFields = find.byType(TextFormField);
      expect(passengerFields, findsNWidgets(hold.quantity));
      for (var index = 0; index < hold.quantity; index++) {
        await tester.enterText(
          passengerFields.at(index),
          'Synthetic Passenger ${index + 1}',
        );
      }
      FocusManager.instance.primaryFocus?.unfocus();
      await tap(find.text('Guardar y ver resumen'));
      for (var i = 0; i < 180; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        if (find.text('Pasajeros del apartado').evaluate().isEmpty) break;
      }
      expect(find.text('Pasajeros del apartado'), findsNothing);
      await wait(find.text('APARTADO TEMPORAL'));
      await wait(find.text('Detalle del apartado'));
      expect(find.text('Resumen del apartado'), findsOneWidget);
      expect(find.textContaining('Anticipo requerido'), findsOneWidget);
      if (_captureScreenshots) {
        await IntegrationTestWidgetsFlutterBinding.instance.takeScreenshot(
          'empty-legs-8b1-booking-summary',
        );
      }
    },
  );

  testWidgets(
    'cliente abre la notificación de finalización desde el menú visible',
    skip:
        _scenario != '8a33-notification' ||
        !_local(_api) ||
        _sessionEmailC.isEmpty ||
        _sessionPassword.isEmpty,
    timeout: const Timeout(Duration(minutes: 3)),
    (tester) async {
      Future<void> wait(Finder finder) async {
        for (var i = 0; i < 180; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          if (finder.evaluate().isNotEmpty) return;
        }
        expect(finder, findsWidgets);
      }

      await app.main();
      await wait(find.byType(AuthGateScreen));
      final context = tester.element(find.byType(AuthGateScreen));
      final auth = context.read<AuthProvider>();
      await auth.signIn(email: _sessionEmailC, password: _sessionPassword);
      expect(auth.user?.id, _sessionUserC);
      expect(
        _userFromResponse(await ApiClient.instance.me())['id'].toString(),
        _sessionUserC,
      );
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => const ClientHistoryScreen()),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tus vuelos'), findsOneWidget);
      final notificationButtons = tester.widgetList<IconButton>(
        find.byType(IconButton),
      );
      final notificationButton = notificationButtons.firstWhere(
        (button) =>
            button.tooltip == 'Notificaciones' && button.onPressed != null,
      );
      notificationButton.onPressed!.call();
      await tester.pumpAndSettle();
      await wait(find.text('Notificaciones Empty Legs'));
      expect(
        find.textContaining('Empty Leg operation completed'),
        findsOneWidget,
      );
      await IntegrationTestWidgetsFlutterBinding.instance.takeScreenshot(
        'empty-legs-8a33-notifications-visible',
      );
      if (_captureScreenshots) {
        await Future<void>.delayed(const Duration(seconds: 15));
      }
      final notificationProvider =
          tester
              .element(find.byType(EmptyLegNotificationsScreen))
              .read<EmptyLegNotificationProvider>();
      final item = find.ancestor(
        of: find.textContaining('Empty Leg operation completed'),
        matching: find.byType(ListTile),
      );
      tester.widget<ListTile>(item.first).onTap!.call();
      await tester.pumpAndSettle();
      expect(find.text('Detalle del apartado'), findsOneWidget);
      expect(find.text('Confirmado'), findsWidgets);
      expect(
        notificationProvider.items
            .where((item) => item.type == 'empty_legs.flight.completed')
            .single
            .isRead,
        isTrue,
      );
      await IntegrationTestWidgetsFlutterBinding.instance.takeScreenshot(
        'empty-legs-8a33-booking-opened',
      );
      if (_captureScreenshots) {
        await Future<void>.delayed(const Duration(seconds: 15));
      }
    },
  );

  testWidgets(
    'respuesta HTTP real de A se descarta después de cambiar a B en reservas y finanzas',
    skip:
        _scenario != '8a33-session' ||
        !_local(_sessionControlUrl) ||
        !_local(_api) ||
        _sessionControlKey.length < 32 ||
        _sessionEmailA.isEmpty ||
        _sessionEmailB.isEmpty ||
        _sessionPassword.isEmpty ||
        _sessionBookingLeg < 1 ||
        _sessionConfirmedBooking < 1,
    timeout: const Timeout(Duration(minutes: 5)),
    (tester) async {
      Future<void> wait(Finder finder) async {
        for (var i = 0; i < 180; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          if (finder.evaluate().isNotEmpty) return;
        }
        expect(finder, findsWidgets);
      }

      Future<Map<String, dynamic>> controlStatus(String slot) async {
        final response = await http
            .get(
              Uri.parse('$_sessionControlUrl/__control/status?slot=$slot'),
              headers: {'X-Empty-Leg-Session-Control': _sessionControlKey},
            )
            .timeout(const Duration(seconds: 5));
        expect(response.statusCode, 200);
        return jsonDecode(response.body) as Map<String, dynamic>;
      }

      Future<Map<String, dynamic>> waitHeld(String slot) async {
        for (var i = 0; i < 120; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          final result = await controlStatus(slot);
          if (result['held'] == true) return result;
        }
        fail('Laravel no dejó una respuesta real en espera: $slot');
      }

      Future<void> release(String slot, {int expectedStatus = 200}) async {
        final response = await http
            .post(
              Uri.parse('$_sessionControlUrl/__control/release'),
              headers: {
                'Content-Type': 'application/json',
                'X-Empty-Leg-Session-Control': _sessionControlKey,
              },
              body: jsonEncode({'slot': slot}),
            )
            .timeout(const Duration(seconds: 5));
        expect(response.statusCode, expectedStatus);
      }

      await app.main();
      await wait(find.byType(AuthGateScreen));
      final context = tester.element(find.byType(AuthGateScreen));
      final auth = context.read<AuthProvider>();
      final bookings = context.read<EmptyLegBookingProvider>();
      final payments = context.read<EmptyLegPaymentProvider>();
      await auth.signIn(email: _sessionEmailA, password: _sessionPassword);
      expect(auth.user?.id, _sessionUserA);
      expect(
        _userFromResponse(await ApiClient.instance.me())['id'].toString(),
        _sessionUserA,
      );

      // Exercise the same authenticated Flutter booking provider used by the catalog CTA.
      await bookings.bindAccount(_sessionUserA);
      final bookingRequest = bookings.submit(
        legId: _sessionBookingLeg,
        quantity: 1,
        available: 8,
      );
      final heldBooking = await waitHeld('reservation');
      expect(heldBooking['http_status'], 201);
      expect(heldBooking['owner_user_id'], int.parse(_sessionUserA));
      expect(heldBooking['owner_is_client_a'], isTrue);
      expect(heldBooking['booking_status'], 'held');
      final bookingA = heldBooking['booking_id'] as int;
      expect(bookingA, greaterThan(0));

      await auth.signOut();
      await auth.signIn(email: _sessionEmailB, password: _sessionPassword);
      expect(auth.user?.id, _sessionUserB);
      await bookings.bindAccount(_sessionUserB);
      expect(
        _userFromResponse(await ApiClient.instance.me())['id'].toString(),
        _sessionUserB,
      );
      await bookings.loadHistory();
      expect(
        bookings.history.map((item) => item.id),
        isNot(contains(bookingA)),
      );
      await release('reservation', expectedStatus: 201);
      await bookingRequest;
      await tester.pump(const Duration(milliseconds: 100));
      expect(auth.user?.id, _sessionUserB);
      expect(find.text('Pasajeros del apartado'), findsNothing);
      await bookings.loadHistory();
      expect(
        bookings.history.map((item) => item.id),
        isNot(contains(bookingA)),
      );
      final persistedA = await controlStatus('reservation');
      expect(persistedA['released'], isTrue);
      expect(persistedA['owner_user_id'], int.parse(_sessionUserA));
      expect(persistedA['booking_status'], 'held');

      await auth.signOut();
      await auth.signIn(email: _sessionEmailA, password: _sessionPassword);
      expect(auth.user?.id, _sessionUserA);
      final pendingFinance = payments.refresh(_sessionConfirmedBooking);
      final heldFinance = await waitHeld('finance');
      expect(heldFinance['http_status'], 200);
      expect(heldFinance['booking_id'], _sessionConfirmedBooking);
      await auth.signOut();
      await auth.signIn(email: _sessionEmailB, password: _sessionPassword);
      expect(auth.user?.id, _sessionUserB);
      expect(payments.account, _sessionUserB);
      expect(payments.availability, isNull);
      expect(payments.currentPayment, isNull);
      expect(payments.history, isNull);
      try {
        await ApiClient.instance.get(
          '/client/empty-leg-bookings/$_sessionConfirmedBooking/payments',
          authenticated: true,
        );
        fail('B must not read A financial history');
      } on ApiException catch (error) {
        expect(error.statusCode, 404);
      }
      await release('finance');
      await pendingFinance;
      expect(auth.user?.id, _sessionUserB);
      expect(payments.account, _sessionUserB);
      expect(payments.availability, isNull);
      expect(payments.currentPayment, isNull);
      expect(payments.history, isNull);
      await bookings.loadHistory();
      expect(bookings.history, isEmpty);
    },
  );

  testWidgets(
    'Vue, Flutter y PostgreSQL conservan el inventario, pasajeros y estados',
    skip:
        _scenario == '8a3-ttl' ||
        _scenario == '8a32-visual' ||
        !_local(_driver) ||
        !_local(_api) ||
        _email.isEmpty ||
        _password.isEmpty ||
        _driverKey.length < 32,
    timeout: const Timeout(Duration(minutes: 6)),
    (tester) async {
      Future<void> wait(Finder finder) async {
        for (var n = 0; n < 150; n++) {
          await tester.pump(const Duration(milliseconds: 100));
          final tour = find.text('Omitir').hitTestable();
          if (tour.evaluate().isNotEmpty) await tester.tap(tour.first);
          if (finder.evaluate().isNotEmpty) return;
        }
        expect(finder, findsWidgets);
      }

      Future<void> tap(Finder finder) async {
        await wait(finder);
        await Scrollable.ensureVisible(
          tester.element(finder.first),
          alignment: .5,
        );
        await wait(finder.hitTestable());
        await tester.tap(finder.hitTestable().first);
        await tester.pump();
      }

      Future<String> stage(String path) async {
        await tester.pumpAndSettle();
        final response = await http
            .get(
              Uri.parse('$_driver/$path'),
              headers: {'X-Empty-Leg-Local-Driver-Key': _driverKey},
            )
            .timeout(const Duration(seconds: 100));
        expect(response.statusCode, 200, reason: path);
        return response.body;
      }

      Future<void> back(Finder anchor) async {
        Navigator.of(tester.element(anchor.first)).pop();
        await tester.pumpAndSettle();
      }

      Future<void> create({required bool two}) async {
        final targetCard = find.byKey(ValueKey<int>(_targetLegId));
        await tester.scrollUntilVisible(
          targetCard,
          400,
          scrollable: find.byType(Scrollable).first,
        );
        final targetButton = find.descendant(
          of: targetCard,
          matching: find.text('Ver vuelo'),
        );
        await tap(targetButton);
        final add = find.byTooltip('Agregar lugar');
        if (two) await tap(add);
        await wait(find.text('Información comercial'));
        await tap(find.text('Apartar lugares').last);
        await wait(find.text('Pasajeros del apartado'));
      }

      await app.main();
      await wait(find.byType(AuthGateScreen));
      final auth =
          tester.element(find.byType(AuthGateScreen)).read<AuthProvider>();
      await auth.signIn(email: _email, password: _password);
      expect(
        auth.user?.id,
        _clientAUserId,
        reason: 'Flutter must be authenticated as fixture client A',
      );
      await tap(find.widgetWithText(TextButton, 'Explorar vuelos'));
      await wait(find.textContaining('Lugares disponibles · 3'));
      await stage('catalogo');
      await create(two: true);
      await stage('pasajeros');
      final fields = find.byType(TextFormField);
      expect(fields, findsNWidgets(2));
      await tester.enterText(fields.at(0), 'Pasajera Local Uno');
      await tester.enterText(fields.at(1), 'Pasajero Local Dos');
      FocusManager.instance.primaryFocus?.unfocus();
      await tap(find.text('Guardar y ver resumen'));
      await wait(find.text('Tiempo restante'));
      await stage('resumen');
      await tester.ensureVisible(find.text('Total pactado'));
      expect(find.text('4,900.00 MXN'), findsOneWidget);
      await stage('cliente-b');
      final cancel = find.widgetWithText(OutlinedButton, 'Cancelar apartado');
      await tap(cancel);
      await tap(find.text('Confirmar cancelación'));
      await wait(find.text('Cancelado'));
      await stage('liberacion');
      await back(find.text('Detalle del apartado'));
      await back(find.text('Detalle del vuelo'));
      await tap(find.byTooltip('Actualizar catálogo'));
      await stage('vencimiento');
      await tap(find.byTooltip('Actualizar catálogo'));
      await wait(find.textContaining('Lugares disponibles · 3'));
      if (_secondEmail.isNotEmpty) {
        await _recoverLostResponse(int.parse(await stage('vuelo')));
      } else {
        await stage('perdida');
      }
      await create(two: false);
      await back(find.text('Pasajeros del apartado'));
      await wait(find.text('Tiempo restante'));
      await stage('pause');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      await wait(find.text('Tiempo restante'));
      await stage('cancel');
      await tap(find.byTooltip('Actualizar apartado'));
      await wait(find.text('Cancelado'));
      expect(cancel, findsNothing);
      expect(find.text('Editar pasajeros'), findsNothing);
      await stage('cancelado');
      await back(find.text('Detalle del apartado'));
      await back(find.text('Detalle del vuelo'));
      await back(find.text('Empty Legs'));
      await tap(find.text('Reservas'));
      await tap(find.text('Mis apartados Empty Legs'));
      await tap(find.text('Ver apartado'));
      await wait(find.text('Cancelado'));
      await stage('historial');
    },
  );

  testWidgets(
    'TTL real libera inventario, vence el pago y permite una nueva reserva sin sobreventa',
    skip:
        _scenario != '8a3-ttl' ||
        !_local(_driver) ||
        !_local(_api) ||
        _email.isEmpty ||
        _password.isEmpty ||
        _driverKey.length < 32,
    timeout: const Timeout(Duration(minutes: 5)),
    (tester) async {
      Future<void> wait(Finder finder) async {
        for (var n = 0; n < 180; n++) {
          await tester.pump(const Duration(milliseconds: 100));
          final tour = find.text('Omitir').hitTestable();
          if (tour.evaluate().isNotEmpty) await tester.tap(tour.first);
          if (finder.evaluate().isNotEmpty) return;
        }
        expect(finder, findsWidgets);
      }

      Future<void> tap(Finder finder) async {
        await wait(finder);
        await Scrollable.ensureVisible(
          tester.element(finder.first),
          alignment: .5,
        );
        await wait(finder.hitTestable());
        await tester.tap(finder.hitTestable().first);
        await tester.pump();
      }

      Future<void> stage(String path) async {
        final response = await http
            .get(
              Uri.parse('$_driver/$path'),
              headers: {'X-Empty-Leg-Local-Driver-Key': _driverKey},
            )
            .timeout(const Duration(seconds: 100));
        expect(response.statusCode, 200, reason: '$path ${response.body}');
      }

      await app.main();
      await wait(find.byType(AuthGateScreen));
      final auth =
          tester.element(find.byType(AuthGateScreen)).read<AuthProvider>();
      await auth.signIn(email: _email, password: _password);
      expect(
        auth.user?.id,
        _clientAUserId,
        reason: 'Flutter must be authenticated as fixture client A',
      );
      final authenticatedIdentity = await ApiClient.instance.me();
      expect(
        (authenticatedIdentity['user'] as Map?)?['id']?.toString(),
        _clientAUserId,
        reason:
            'Laravel must authenticate Flutter API requests as fixture client A',
      );
      await tap(find.widgetWithText(TextButton, 'Explorar vuelos'));
      await wait(find.textContaining('Lugares disponibles · 3'));
      await stage('catalogo');

      final card = find.byKey(ValueKey<int>(_targetLegId));
      await tester.scrollUntilVisible(
        card,
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(find.descendant(of: card, matching: find.text('Ver vuelo')));
      final addSeat = find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == 'Agregar lugar',
      );
      await wait(addSeat);
      await Scrollable.ensureVisible(
        tester.element(addSeat.first),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      for (var attempt = 0; attempt < 100; attempt++) {
        if (tester.widget<IconButton>(addSeat.first).onPressed != null) break;
        await tester.pump(const Duration(milliseconds: 100));
      }
      if (tester.widget<IconButton>(addSeat.first).onPressed == null) {
        final context = tester.element(addSeat.first);
        final bookingState = context.read<EmptyLegBookingProvider>();
        final publication =
            context.read<EmptyLegProvider>().detail?.publication;
        // Diagnostic for a blocked UI action; it never changes app state.
        // ignore: avoid_print
        print(
          'TTL add-seat disabled: restoring=${bookingState.restoring} '
          'writing=${bookingState.writing} pending=${bookingState.pending?.legId} '
          'available=${publication?.inventory.available} '
          'canBook=${publication?.inventory.canBook}',
        );
      }
      expect(tester.widget<IconButton>(addSeat.first).onPressed, isNotNull);
      await tester.tap(addSeat.first, warnIfMissed: false);
      await tester.pumpAndSettle();
      await wait(find.text('2 lugares'));
      await wait(find.text('Información comercial'));
      await tap(find.text('Apartar lugares').last);
      await wait(find.text('Pasajeros del apartado'));
      await stage('ttl-held');
      final fields = find.byType(TextFormField);
      expect(fields.evaluate().length, 2);
      await tester.enterText(fields.at(0), 'Pasajera TTL Uno');
      await tester.enterText(fields.at(1), 'Pasajero TTL Dos');
      FocusManager.instance.primaryFocus?.unfocus();
      await tap(find.text('Guardar y ver resumen'));
      await wait(find.text('Tiempo restante'));
      expect(find.textContaining('0:'), findsWidgets);

      // Wall time must pass for the real PostgreSQL-backed expires_at to become due.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 66)),
      );
      await tester.pump(const Duration(seconds: 2));
      await stage('ttl-expired');
      await tap(find.byTooltip('Actualizar apartado'));
      await wait(find.text('Vencido'));
      expect(find.text('Pagos y saldo'), findsNothing);
      expect(find.text('Ver pagos o continuar'), findsNothing);
      await stage('ttl-client-b');
      expect(find.text('Vencido'), findsOneWidget);
    },
  );

  testWidgets(
    'cliente revisa y decide una propuesta desde el centro de notificaciones Empty Legs',
    skip:
        _scenario != '8a32-visual' ||
        !_local(_api) ||
        _email.isEmpty ||
        _password.isEmpty ||
        _proposalUuid.isEmpty ||
        !{'accept', 'reject'}.contains(_proposalDecision),
    timeout: const Timeout(Duration(minutes: 3)),
    (tester) async {
      Future<void> wait(Finder finder) async {
        for (var n = 0; n < 180; n++) {
          await tester.pump(const Duration(milliseconds: 100));
          if (finder.evaluate().isNotEmpty) return;
        }
        expect(finder, findsWidgets);
      }

      Future<void> tap(Finder finder) async {
        await wait(finder);
        await tester.ensureVisible(finder.first);
        await tester.tap(finder.first);
        await tester.pumpAndSettle();
      }

      await app.main();
      await wait(find.byType(AuthGateScreen));
      final auth =
          tester.element(find.byType(AuthGateScreen)).read<AuthProvider>();
      await auth.signIn(email: _email, password: _password);
      expect(auth.isAuthenticated, isTrue);
      expect(auth.user?.id, _clientAUserId);
      await tap(find.widgetWithText(TextButton, 'Explorar vuelos'));
      await wait(find.byType(EmptyLegCatalogScreen));
      unawaited(
        openEmptyLegNotifications(
          tester.element(find.byType(EmptyLegCatalogScreen)),
        ),
      );
      await tester.pumpAndSettle();
      await wait(find.text('Notificaciones Empty Legs'));
      final proposed = find.text('Schedule change proposed');
      await wait(proposed);
      final notification = find.ancestor(
        of: proposed.first,
        matching: find.byType(ListTile),
      );
      await tap(notification.first);
      await wait(find.text('Propuestas de reprogramación'));
      await wait(find.textContaining(_proposalUuid));
      final bookingState =
          tester
              .element(find.text('Propuestas de reprogramación'))
              .read<EmptyLegBookingProvider>();
      final departure = bookingState.detail?.leg?.departure;
      final bookingStatus = bookingState.detail?.status;
      final financial = bookingState.detail?.financial;
      await IntegrationTestWidgetsFlutterBinding.instance.takeScreenshot(
        'empty-legs-8a32-proposal-before-$_proposalDecision',
      );
      final decisionButton = find.text(
        _proposalDecision == 'accept'
            ? 'Aceptar propuesta'
            : 'Rechazar propuesta',
      );
      await Scrollable.ensureVisible(
        tester.element(decisionButton.first),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      await tap(decisionButton);
      await tap(find.widgetWithText(FilledButton, 'Confirmar'));
      final expected = _proposalDecision == 'accept' ? 'accepted' : 'rejected';
      await wait(find.textContaining('Estado · $expected'));
      expect(bookingState.detail?.leg?.departure, departure);
      expect(bookingState.detail?.status, bookingStatus);
      expect(bookingState.detail?.financial?.paidMinor, financial?.paidMinor);
      expect(
        bookingState.detail?.financial?.refundedMinor,
        financial?.refundedMinor,
      );
      await IntegrationTestWidgetsFlutterBinding.instance.takeScreenshot(
        'empty-legs-8a32-proposal-after-$_proposalDecision',
      );
    },
  );
}
