import 'package:firebase_messaging/firebase_messaging.dart';

const apnsTokenRetryDelays = <Duration>[
  Duration(milliseconds: 250),
  Duration(milliseconds: 500),
  Duration(seconds: 1),
  Duration(seconds: 2),
  Duration(seconds: 4),
];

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
