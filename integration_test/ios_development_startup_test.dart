import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:red_sky/main.dart' as app;
import 'package:red_sky/screens/auth/pantalla_inicio_sesion.dart';
import 'package:red_sky/services/servicio_notificaciones.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'iOS development opens login and recovery with Firebase push initialized',
    (tester) async {
      await app.main();
      await tester.pumpAndSettle();

      expect(PushNotificationsService.isAvailable, isTrue);
      expect(PushNotificationsService.initializationError, isNull);
      expect(find.byType(LoginScreen), findsOneWidget);

      final recoveryLink = find.text('¿Olvidaste tu contraseña?');
      await tester.ensureVisible(recoveryLink);
      await tester.tap(recoveryLink);
      await tester.pumpAndSettle();
      expect(find.text('Recuperar acceso'), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);

      final signInButton = find.text('Entrar');
      await tester.ensureVisible(signInButton);
      await tester.tap(signInButton);
      await tester.pumpAndSettle();
      expect(find.text('Ingresa tu correo.'), findsOneWidget);
      expect(find.text('Ingresa tu contraseña.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    skip:
        !Platform.isIOS || !const bool.fromEnvironment('IOS_DEVELOPMENT_SMOKE'),
  );
}
