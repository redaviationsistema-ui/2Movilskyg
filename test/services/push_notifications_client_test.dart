import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:red_sky/screens/cliente/widgets/push_notification_settings_card.dart';
import 'package:red_sky/services/push_notification_permission_policy.dart';
import 'package:red_sky/services/push_notifications_client.dart';

void main() {
  group('notification permission policy', () {
    test('APNs retries are finite and use bounded increasing delays', () {
      expect(apnsTokenRetryDelays, hasLength(5));
      expect(apnsTokenRetryDelays.first, const Duration(milliseconds: 250));
      expect(apnsTokenRetryDelays.last, const Duration(seconds: 4));
      for (var index = 1; index < apnsTokenRetryDelays.length; index++) {
        expect(
          apnsTokenRetryDelays[index],
          greaterThan(apnsTokenRetryDelays[index - 1]),
        );
      }
    });

    test('asks only before a decision and never repeats after a response', () {
      expect(
        shouldRequestNotificationPermission(
          status: AuthorizationStatus.notDetermined,
          requestWasMade: false,
        ),
        isTrue,
      );
      expect(
        shouldRequestNotificationPermission(
          status: AuthorizationStatus.denied,
          requestWasMade: true,
        ),
        isFalse,
      );
      expect(
        shouldRequestNotificationPermission(
          status: AuthorizationStatus.authorized,
          requestWasMade: false,
        ),
        isFalse,
      );
    });
  });

  testWidgets(
    'push permission can be enabled from the general client profile control',
    (tester) async {
      final client = _FakePushClient();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PushNotificationSettingsCard(client: client)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Recibe avisos de tus vuelos'), findsOneWidget);
      expect(find.text('Activar'), findsOneWidget);
      await tester.tap(find.text('Activar'));
      await tester.pumpAndSettle();

      expect(client.permissionRequests, 1);
      expect(client.syncCalls, 1);
      expect(find.text('Notificaciones activadas'), findsOneWidget);
    },
  );

  testWidgets('a denied permission exposes settings without prompting again', (
    tester,
  ) async {
    final client = _FakePushClient(status: AuthorizationStatus.denied);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PushNotificationSettingsCard(client: client)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ajustes'), findsOneWidget);
    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();

    expect(client.permissionRequests, 0);
    expect(client.settingsOpens, 1);
  });

  testWidgets(
    'debug push controls keep local, validation, and remote distinct',
    (tester) async {
      final client = _FakePushClient(status: AuthorizationStatus.authorized);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PushNotificationSettingsCard(client: client)),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Local'), findsOneWidget);
      expect(find.text('Validar payload'), findsOneWidget);
      expect(find.text('Remoto de prueba'), findsOneWidget);
      await tester.tap(find.text('Validar payload'));
      await tester.pumpAndSettle();

      expect(client.validationCalls, 1);
      expect(client.localDebugCalls, 0);
      expect(client.remoteDebugCalls, 0);
      expect(find.text('Payload válido; no se envió.'), findsOneWidget);
    },
  );
}

class _FakePushClient implements PushNotificationsClient {
  _FakePushClient({this.status = AuthorizationStatus.notDetermined});

  AuthorizationStatus status;
  int permissionRequests = 0;
  int settingsOpens = 0;
  int syncCalls = 0;
  int localDebugCalls = 0;
  int validationCalls = 0;
  int remoteDebugCalls = 0;

  @override
  Future<AuthorizationStatus> authorizationStatus() async => status;

  @override
  Future<bool> requestPermissionContextually() async {
    if (status == AuthorizationStatus.denied) {
      settingsOpens++;
      return false;
    }
    permissionRequests++;
    status = AuthorizationStatus.authorized;
    syncCalls++;
    return true;
  }

  @override
  Future<void> syncAuthenticatedDevice() async {
    syncCalls++;
  }

  @override
  Future<bool> revokeAuthenticatedDevice() async => true;

  @override
  Future<void> clearLocalToken() async {}

  @override
  Future<String> deviceUuid() async => 'test-device';

  @override
  Future<void> showLocalDebugNotification() async {
    localDebugCalls++;
  }

  @override
  Future<Map<String, dynamic>> validateDebugRemotePayload() async {
    validationCalls++;
    return {
      'result': {'valid': true},
    };
  }

  @override
  Future<Map<String, dynamic>> sendDebugRemoteTest() async {
    remoteDebugCalls++;
    return {'result': 'accepted_by_fcm'};
  }
}
