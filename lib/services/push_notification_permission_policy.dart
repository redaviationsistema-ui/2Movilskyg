import 'package:firebase_messaging/firebase_messaging.dart';

bool shouldRequestNotificationPermission({
  required AuthorizationStatus status,
  required bool requestWasMade,
}) {
  if (status == AuthorizationStatus.authorized ||
      status == AuthorizationStatus.provisional) {
    return false;
  }
  return !requestWasMade &&
      (status == AuthorizationStatus.notDetermined ||
          status == AuthorizationStatus.denied);
}
