import 'package:flutter_test/flutter_test.dart';
import 'package:red_sky/core/auth/notification_open_policy.dart';

void main() {
  group('private notification navigation', () {
    test('keeps the notification while the session is bootstrapping', () {
      expect(
        shouldWaitForNotificationAuthentication(
          isBootstrapping: true,
          isAuthenticated: false,
        ),
        isTrue,
      );
    });

    test('keeps the notification until a client signs in', () {
      expect(
        shouldWaitForNotificationAuthentication(
          isBootstrapping: false,
          isAuthenticated: false,
        ),
        isTrue,
      );
      expect(
        canOpenClientNotification(isAuthenticated: false, isClient: true),
        isFalse,
      );
    });

    test('opens private client resources only for an authenticated client', () {
      expect(
        canOpenClientNotification(isAuthenticated: true, isClient: true),
        isTrue,
      );
      expect(
        canOpenClientNotification(isAuthenticated: true, isClient: false),
        isFalse,
      );
    });
  });
}
