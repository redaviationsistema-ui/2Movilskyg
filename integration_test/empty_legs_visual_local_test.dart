import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:provider/provider.dart';
import 'package:red_sky/main.dart' as app;
import 'package:red_sky/providers/proveedor_autenticacion.dart';
import 'package:red_sky/providers/proveedor_empty_legs.dart';
import 'package:red_sky/screens/auth/pantalla_puerta_autenticacion.dart';
import 'package:red_sky/screens/cliente/empty_legs/pantalla_empty_legs.dart';
import 'package:red_sky/screens/cliente/empty_legs/pantalla_notificaciones_empty_legs.dart';

const _api = String.fromEnvironment('API_BASE_URL');
const _email = String.fromEnvironment('EMPTY_LEGS_LOCAL_EMAIL');
const _password = String.fromEnvironment('EMPTY_LEGS_LOCAL_PASSWORD');
const _legId = int.fromEnvironment('EMPTY_LEGS_LOCAL_LEG_ID');
const _captureScreenshots = bool.fromEnvironment(
  'EMPTY_LEGS_CAPTURE_SCREENSHOTS',
);

bool _localApi(String value) {
  final uri = Uri.tryParse(value);
  return uri?.scheme == 'http' && uri?.host == '127.0.0.1';
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Empty Legs renders and books against isolated local Laravel',
    skip: !_localApi(_api) || _email.isEmpty || _password.isEmpty || _legId < 1,
    timeout: const Timeout(Duration(minutes: 5)),
    (tester) async {
      Future<void> waitFor(Finder finder) async {
        for (var i = 0; i < 180; i++) {
          await tester.pump(const Duration(milliseconds: 100));
          final skipTour = find.text('Omitir').hitTestable();
          if (skipTour.evaluate().isNotEmpty) await tester.tap(skipTour.first);
          if (finder.evaluate().isNotEmpty) return;
        }
        debugPrint(
          'Timeout waiting $finder; current texts: ${tester.widgetList<Text>(find.byType(Text)).map((widget) => widget.data).whereType<String>().join(' | ')}',
        );
        expect(finder, findsWidgets);
      }

      Future<void> tapVisible(Finder finder) async {
        await waitFor(finder);
        await Scrollable.ensureVisible(tester.element(finder.first));
        await tester.pumpAndSettle();
        await tester.tap(finder.hitTestable().first);
        await tester.pump();
      }

      Future<void> capture(String name) async {
        await tester.pump(const Duration(milliseconds: 700));
        await tester.pump();
        await IntegrationTestWidgetsFlutterBinding.instance.takeScreenshot(
          name,
        );
        if (_captureScreenshots) {
          debugPrint('EMPTY_LEGS_CAPTURE_READY:$name');
          await Future<void>.delayed(const Duration(seconds: 4));
        }
      }

      await app.main();
      await waitFor(find.byType(AuthGateScreen));
      final authContext = tester.element(find.byType(AuthGateScreen));
      final auth = authContext.read<AuthProvider>();
      await auth.signIn(email: _email, password: _password);
      expect(auth.isAuthenticated, isTrue);
      expect(auth.role, AppUserRole.client);
      await waitFor(find.text('Explorar vuelos'));
      final homeContext = tester.element(find.byType(EmptyLegHomeCard).first);

      // Recover only an active local hold left by an interrupted prior run.
      unawaited(openEmptyLegBookings(homeContext));
      await waitFor(find.text('Mis reservaciones'));
      if (find.text('Apartado temporal').evaluate().isNotEmpty) {
        await tapVisible(find.text('Ver reservación').first);
        await waitFor(find.text('Detalle del apartado'));
        await tester.scrollUntilVisible(
          find.text('Cancelar apartado'),
          300,
          scrollable: find.byType(Scrollable).first,
          maxScrolls: 8,
        );
        await tapVisible(find.text('Cancelar apartado'));
        await waitFor(find.text('Confirmar cancelación'));
        await tapVisible(find.text('Confirmar cancelación'));
        await waitFor(find.text('Cancelado'));
        Navigator.of(tester.element(find.text('Detalle del apartado'))).pop();
        await tester.pumpAndSettle();
      }
      Navigator.of(homeContext).pop();
      await tester.pumpAndSettle();

      await tapVisible(find.widgetWithText(TextButton, 'Explorar vuelos'));
      await waitFor(find.byType(EmptyLegCatalogScreen));
      // The previous screen remains mounted behind the route, so scope scrolling to the catalog.
      final catalogScrollable = find.descendant(
        of: find.byType(EmptyLegCatalogScreen),
        matching: find.byType(Scrollable),
      );
      await waitFor(catalogScrollable);
      final catalogState = tester
          .element(find.descendant(
            of: find.byType(EmptyLegCatalogScreen),
            matching: find.byType(RefreshIndicator),
          ))
          .read<EmptyLegProvider>();
      for (var attempt = 0; attempt < 100 && catalogState.loading; attempt++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final card = find.byKey(ValueKey<int>(_legId));
      expect(
        catalogState.legs.any((leg) => leg.id == _legId),
        isTrue,
        reason: 'El catálogo local debe haber cargado el Empty Leg publicado.',
      );
      await capture('empty-legs-premium-catalog');
      final catalogPosition = tester
          .state<ScrollableState>(catalogScrollable.first)
          .position;
      for (var attempt = 0; attempt < 20 && card.evaluate().isEmpty; attempt++) {
        final next = catalogPosition.pixels + 500;
        catalogPosition.jumpTo(
          next > catalogPosition.maxScrollExtent
              ? catalogPosition.maxScrollExtent
              : next,
        );
        await tester.pumpAndSettle();
        if (catalogPosition.pixels >= catalogPosition.maxScrollExtent) break;
      }
      await waitFor(card);
      await tester.ensureVisible(card);
      await tester.pumpAndSettle();
      await tapVisible(
        find.descendant(of: card, matching: find.text('Ver vuelo')),
      );
      await waitFor(find.text('TU PRÓXIMO TRAYECTO'));
      await capture('empty-legs-premium-detail-route');
      await Scrollable.ensureVisible(
        tester.element(find.text('INVENTARIO')),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      await waitFor(find.text('INVENTARIO'));
      expect(find.text('Apartar lugares'), findsNWidgets(2));
      final addSeatButton = find.ancestor(
        of: find.byIcon(Icons.add_rounded),
        matching: find.byType(IconButton),
      );
      expect(tester.widget<IconButton>(addSeatButton).onPressed, isNotNull);
      await capture('empty-legs-premium-inventory');

      await tapVisible(find.text('Apartar lugares').last);
      await waitFor(find.text('Pasajeros · 1'));
      await capture('empty-legs-passengers');
      await tester.enterText(
        find.byType(TextFormField).first,
        'Pasajero Local E2E',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tapVisible(find.text('Guardar y ver resumen'));
      await waitFor(find.textContaining('Apartado #'));
      await capture('empty-legs-booking-hold-summary');

      await tester.scrollUntilVisible(
        find.text('Ver pagos o continuar'),
        300,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 8,
      );
      await tapVisible(find.text('Ver pagos o continuar'));
      await waitFor(
        find.text(
          'Los pagos móviles están deshabilitados en esta compilación.',
        ),
      );
      await capture('empty-legs-financials-disabled');
      Navigator.of(tester.element(find.text('Pagos Empty Legs'))).pop();
      await tester.pumpAndSettle();

      await tapVisible(find.text('Cancelar apartado'));
      await waitFor(find.text('Confirmar cancelación'));
      await tapVisible(find.text('Confirmar cancelación'));
      await waitFor(find.text('Cancelado'));

      unawaited(openEmptyLegBookings(homeContext));
      await waitFor(find.text('Mis reservaciones'));
      await capture('empty-legs-booking-history');
      unawaited(openEmptyLegNotifications(homeContext));
      await waitFor(find.text('Notificaciones'));
      await capture('empty-legs-notifications');

      expect(tester.takeException(), isNull);
    },
  );
}
