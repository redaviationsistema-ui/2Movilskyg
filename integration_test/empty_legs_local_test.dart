import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:provider/provider.dart';
import 'package:red_sky/main.dart' as app;
import 'package:red_sky/providers/proveedor_autenticacion.dart';
import 'package:red_sky/screens/auth/pantalla_inicio_sesion.dart';
import 'package:red_sky/screens/auth/pantalla_puerta_autenticacion.dart';
import 'package:red_sky/screens/cliente/empty_legs/pantalla_empty_legs.dart';

const _control = String.fromEnvironment('EMPTY_LEGS_LOCAL_DRIVER');
const _api = String.fromEnvironment('API_BASE_URL');
const _email = String.fromEnvironment('EMPTY_LEGS_LOCAL_EMAIL');
const _password = String.fromEnvironment('EMPTY_LEGS_LOCAL_PASSWORD');

bool _isLoopback(String value) {
  final uri = Uri.tryParse(value);
  return uri?.scheme == 'http' && uri?.host == '127.0.0.1';
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Vue publica y Flutter refleja todo el ciclo contra Laravel local',
    skip:
        !_isLoopback(_control) ||
        !_isLoopback(_api) ||
        _email.isEmpty ||
        _password.isEmpty,
    timeout: const Timeout(Duration(minutes: 4)),
    (tester) async {
      Future<void> dismissTour() async {
        final skip = find.text('Omitir').hitTestable();
        if (skip.evaluate().isNotEmpty) {
          await tester.tap(skip.first);
          await tester.pumpAndSettle();
        }
      }

      Future<void> waitFor(Finder finder) async {
        for (var attempt = 0; attempt < 100; attempt++) {
          await tester.pump(const Duration(milliseconds: 100));
          await dismissTour();
          if (finder.evaluate().isNotEmpty) return;
        }
        expect(finder, findsWidgets);
      }

      Future<void> stage(String action) async {
        await tester.pumpAndSettle();
        await dismissTour();
        final result = await http.get(Uri.parse('$_control/$action'));
        expect(result.statusCode, 200, reason: action);
      }

      await app.main();
      await waitFor(
        find.byWidgetPredicate(
          (widget) => widget is LoginScreen || widget is EmptyLegHomeCard,
        ),
      );
      final auth =
          tester.element(find.byType(AuthGateScreen)).read<AuthProvider>();
      await auth.signIn(email: _email, password: _password);
      await waitFor(find.text('Explorar vuelos'));
      expect(auth.role, AppUserRole.client);
      await tester.ensureVisible(find.text('Explorar vuelos'));
      await tester.tap(find.text('Explorar vuelos'));
      await waitFor(find.text('2,450.00 MXN por asiento'));
      expect(find.text('Asientos ofrecidos · 3'), findsOneWidget);
      expect(find.textContaining('MEX → Cancún · CUN'), findsOneWidget);
      await stage('catalogo');
      await tester.tap(find.text('Ver vuelo'));
      await waitFor(find.text('Anticipo estimado por asiento'));
      expect(find.text('2,450.00 MXN'), findsOneWidget);
      expect(find.text('1,225.00 MXN'), findsOneWidget);
      expect(find.textContaining('12:30 · America/Cancun'), findsOneWidget);
      await stage('detalle');
      Navigator.of(
        tester.element(find.text('Anticipo estimado por asiento')),
      ).pop();
      await tester.pumpAndSettle();

      await stage('pause');
      await tester.tap(find.byTooltip('Actualizar catálogo'));
      await waitFor(find.text('No hay Empty Legs para esta búsqueda.'));
      await stage('pausado');

      await stage('resume');
      await tester.tap(find.byTooltip('Actualizar catálogo'));
      await waitFor(find.text('Ver vuelo'));

      await stage('cancel');
      await tester.tap(find.text('Ver vuelo'));
      await waitFor(find.text('Este vuelo ya no está disponible.'));
      await stage('cancelado');
      await tester.tap(find.text('Volver al catálogo'));
      await waitFor(find.text('No hay Empty Legs para esta búsqueda.'));
    },
  );
}
