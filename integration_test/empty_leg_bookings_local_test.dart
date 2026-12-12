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
import 'package:red_sky/services/servicio_reservas_empty_legs.dart';
import 'package:red_sky/providers/proveedor_autenticacion.dart';
import 'package:red_sky/screens/auth/pantalla_puerta_autenticacion.dart';

const _driver = String.fromEnvironment('EMPTY_LEGS_LOCAL_DRIVER');
const _api = String.fromEnvironment('API_BASE_URL');
const _email = String.fromEnvironment('EMPTY_LEGS_LOCAL_EMAIL');
const _password = String.fromEnvironment('EMPTY_LEGS_LOCAL_PASSWORD');
const _secondEmail = String.fromEnvironment('EMPTY_LEGS_LOCAL_SECOND_EMAIL');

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

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Vue, Flutter y PostgreSQL conservan el inventario, pasajeros y estados',
    skip:
        !_local(_driver) ||
        !_local(_api) ||
        _email.isEmpty ||
        _password.isEmpty,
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
            .get(Uri.parse('$_driver/$path'))
            .timeout(const Duration(seconds: 100));
        expect(response.statusCode, 200, reason: path);
        return response.body;
      }

      Future<void> back(Finder anchor) async {
        Navigator.of(tester.element(anchor.first)).pop();
        await tester.pumpAndSettle();
      }

      Future<void> create({required bool two}) async {
        await tap(find.text('Ver vuelo'));
        final add = find.byTooltip('Agregar lugar');
        await tester.scrollUntilVisible(add, 280);
        if (two) await tap(add);
        await tap(find.widgetWithText(FilledButton, 'Apartar lugares'));
        await wait(find.text('Pasajeros del apartado'));
      }

      await app.main();
      await wait(find.byType(AuthGateScreen));
      final auth =
          tester.element(find.byType(AuthGateScreen)).read<AuthProvider>();
      await auth.signIn(email: _email, password: _password);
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
      await tester.scrollUntilVisible(find.text('Total pactado'), 220);
      expect(find.text('4,900.00 MXN'), findsOneWidget);
      await stage('cliente-b');
      final cancel = find.widgetWithText(OutlinedButton, 'Cancelar apartado');
      await tester.scrollUntilVisible(cancel, 260);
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
}
