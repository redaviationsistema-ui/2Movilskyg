import 'package:firebase_messaging/firebase_messaging.dart';

import 'servicio_notificaciones.dart';

abstract interface class PushNotificationsClient {
  Future<AuthorizationStatus> authorizationStatus();
  Future<bool> requestPermissionContextually();
  Future<void> syncAuthenticatedDevice();
  Future<bool> revokeAuthenticatedDevice();
  Future<void> clearLocalToken();
  Future<String> deviceUuid();
  Future<void> showLocalDebugNotification();
  Future<Map<String, dynamic>> validateDebugRemotePayload();
  Future<Map<String, dynamic>> sendDebugRemoteTest();
}

class FirebasePushNotificationsClient implements PushNotificationsClient {
  const FirebasePushNotificationsClient();

  @override
  Future<AuthorizationStatus> authorizationStatus() =>
      PushNotificationsService.authorizationStatus();

  @override
  Future<bool> requestPermissionContextually() =>
      PushNotificationsService.requestPermissionContextually();

  @override
  Future<void> syncAuthenticatedDevice() =>
      PushNotificationsService.syncAuthenticatedDevice();

  @override
  Future<bool> revokeAuthenticatedDevice() =>
      PushNotificationsService.revokeAuthenticatedDevice();

  @override
  Future<void> clearLocalToken() => PushNotificationsService.clearLocalToken();

  @override
  Future<String> deviceUuid() =>
      PushNotificationsService.deviceUuidForCurrentInstallation();

  @override
  Future<void> showLocalDebugNotification() =>
      PushNotificationsService.showLocalDebugNotification();

  @override
  Future<Map<String, dynamic>> validateDebugRemotePayload() =>
      PushNotificationsService.validateDebugRemotePayload();

  @override
  Future<Map<String, dynamic>> sendDebugRemoteTest() =>
      PushNotificationsService.sendDebugRemoteTest();
}
