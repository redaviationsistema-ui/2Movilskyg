import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:permission_handler/permission_handler.dart'
    show openAppSettings;
import 'package:uuid/uuid.dart';

import '../core/cliente_api.dart';
import '../core/config/app_environment.dart';
import 'push_notification_permission_policy.dart';

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {}
}

class PushNotificationsService {
  PushNotificationsService._();

  static FirebaseMessaging get _messaging => FirebaseMessaging.instance;
  static final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  static const AndroidNotificationChannel _androidChannel =
      AndroidNotificationChannel(
        'redsky_general_notifications',
        'Red Sky Notifications',
        description: 'Alertas generales y operativas de Red Sky.',
        importance: Importance.high,
      );

  static bool _initialized = false;
  static bool _firebaseReady = false;
  static Future<void>? _deviceSyncInFlight;
  static bool _deviceSyncQueued = false;
  static Object? _initializationError;
  static StackTrace? _initializationStackTrace;
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();
  static const String _deviceUuidKey = 'red_sky_device_uuid';
  static const String _permissionRequestMadeKey =
      'red_sky_push_permission_request_made';
  static final StreamController<Map<String, dynamic>> _openedMessages =
      StreamController<Map<String, dynamic>>.broadcast();
  static final StreamController<Map<String, dynamic>> _receivedMessages =
      StreamController<Map<String, dynamic>>.broadcast();
  static final List<Map<String, dynamic>> _pendingOpenedMessages = [];
  static final Set<String> _shownForegroundEventIds = {};

  static Stream<Map<String, dynamic>> get openedMessages =>
      _openedMessages.stream;
  static Stream<Map<String, dynamic>> get receivedMessages =>
      _receivedMessages.stream;
  static bool get isAvailable => _firebaseReady;
  static Object? get initializationError => _initializationError;
  static StackTrace? get initializationStackTrace => _initializationStackTrace;

  static List<Map<String, dynamic>> takePendingOpenedMessages() {
    final pending = List<Map<String, dynamic>>.from(_pendingOpenedMessages);
    _pendingOpenedMessages.clear();
    return pending;
  }

  static Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    try {
      _debugPushTrace('firebase_initialization_started', {
        'platform': _platformName,
        'environment': AppEnvironment.current.name.name,
      });
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
      _firebaseReady = true;
      _debugPushTrace('firebase_initialized', {
        'project_id': Firebase.app().options.projectId,
        'platform': _platformName,
      });
      if (kDebugMode) unawaited(_traceLocalTokenAvailability());
    } catch (error, stackTrace) {
      _firebaseReady = false;
      _initializationError = error;
      _initializationStackTrace = stackTrace;
      _debugPushTrace('firebase_initialization_failed', {
        'exception': error.runtimeType.toString(),
      });
      _diagnostic(
        'Firebase/FCM no disponible en ${AppEnvironment.current.label}. '
        'La app continuara sin notificaciones. Verifica google-services.json, '
        'GoogleService-Info.plist, APNs y las credenciales FCM.',
        error,
        stackTrace,
      );
      return;
    }

    try {
      await _initializeLocalNotifications();
      await _configureForegroundPresentation();
      _bindMessageStreams();
      final initialMessage = await _messaging.getInitialMessage();
      if (initialMessage != null) _emitOpenedMessage(initialMessage);
      final localLaunch =
          await _localNotifications.getNotificationAppLaunchDetails();
      final payload = localLaunch?.notificationResponse?.payload;
      if (localLaunch?.didNotificationLaunchApp == true && payload != null) {
        _emitLocalOpened(payload);
      }
    } catch (error, stackTrace) {
      _initializationError = error;
      _initializationStackTrace = stackTrace;
      _diagnostic(
        'FCM se inicializo, pero la configuracion de notificaciones fallo. '
        'La app continuara sin notificaciones.',
        error,
        stackTrace,
      );
    }
  }

  static Future<void> _initializeLocalNotifications() async {
    const androidSettings = AndroidInitializationSettings(
      '@mipmap/ic_launcher',
    );
    const iosSettings = DarwinInitializationSettings();
    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    await _localNotifications.initialize(
      initSettings,
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null) _emitLocalOpened(payload);
      },
    );

    final androidPlugin =
        _localNotifications
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
    await androidPlugin?.createNotificationChannel(_androidChannel);
  }

  static Future<bool> requestPermissionContextually() async {
    try {
      if (!_firebaseReady) {
        _debugPushTrace('permission_request_skipped', {
          'reason': 'firebase_not_ready',
        });
        return false;
      }
      final current = await _messaging.getNotificationSettings();
      _debugPushTrace('permission_before_request', {
        'status': current.authorizationStatus.name,
      });
      final alreadyRequested =
          await _secureStorage.read(key: _permissionRequestMadeKey) == 'true';
      final alreadyAllowed =
          current.authorizationStatus == AuthorizationStatus.authorized ||
          current.authorizationStatus == AuthorizationStatus.provisional;
      if (alreadyAllowed) {
        await syncAuthenticatedDevice();
        return true;
      }

      if (!shouldRequestNotificationPermission(
        status: current.authorizationStatus,
        requestWasMade: alreadyRequested,
      )) {
        await openAppSettings();
        return false;
      }

      final settings = await _messaging.requestPermission(
        alert: true,
        announcement: false,
        badge: true,
        carPlay: false,
        criticalAlert: false,
        provisional: false,
        sound: true,
      );
      await _secureStorage.write(key: _permissionRequestMadeKey, value: 'true');
      _debugPushTrace('permission_result', {
        'status': settings.authorizationStatus.name,
      });
      _diagnostic('Permiso push: ${settings.authorizationStatus}');
      final allowed =
          settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;
      if (allowed) await syncAuthenticatedDevice();
      return allowed;
    } catch (error, stackTrace) {
      _diagnostic('No se pudo solicitar permiso push.', error, stackTrace);
      return false;
    }
  }

  static Future<AuthorizationStatus> authorizationStatus() async {
    if (!_firebaseReady) return AuthorizationStatus.notDetermined;
    try {
      final settings = await _messaging.getNotificationSettings();
      return settings.authorizationStatus;
    } catch (error, stackTrace) {
      _diagnostic('No se pudo consultar el permiso push.', error, stackTrace);
      return AuthorizationStatus.notDetermined;
    }
  }

  static Future<void> _configureForegroundPresentation() async {
    if (!Platform.isIOS && !Platform.isMacOS) return;
    try {
      await _messaging.setForegroundNotificationPresentationOptions(
        alert: false,
        badge: false,
        sound: false,
      );
    } catch (error, stackTrace) {
      _diagnostic(
        'No se pudo configurar presentación foreground.',
        error,
        stackTrace,
      );
    }
  }

  static void _bindMessageStreams() {
    FirebaseMessaging.onMessage.listen((message) async {
      _debugPushTrace(
        'message_received_foreground',
        _safeMessageContext(message),
      );
      _receivedMessages.add(Map<String, dynamic>.unmodifiable(message.data));
      await _showForegroundNotification(message);
    });

    FirebaseMessaging.onMessageOpenedApp.listen(_emitOpenedMessage);
    _messaging.onTokenRefresh.listen(
      (_) => syncAuthenticatedDevice(),
      onError:
          (Object error, StackTrace stackTrace) => _diagnostic(
            'El stream de token FCM reporto un error.',
            error,
            stackTrace,
          ),
    );
  }

  static void _emitOpenedMessage(RemoteMessage message) {
    _debugPushTrace('message_opened', _safeMessageContext(message));
    final data = Map<String, dynamic>.unmodifiable(message.data);
    _receivedMessages.add(data);
    _pendingOpenedMessages.add(data);
    _openedMessages.add(data);
  }

  static void _emitLocalOpened(String payload) {
    try {
      final value = jsonDecode(payload);
      if (value is Map) {
        final data = Map<String, dynamic>.unmodifiable(
          value.map((key, item) => MapEntry(key.toString(), item)),
        );
        _pendingOpenedMessages.add(data);
        _openedMessages.add(data);
      }
    } catch (_) {
      _diagnostic('Se descartó un payload local inválido.');
    }
  }

  static Future<void> syncAuthenticatedDevice() {
    final runningSync = _deviceSyncInFlight;
    if (runningSync != null) {
      _deviceSyncQueued = true;
      _debugPushTrace('device_sync_coalesced', const {});
      return runningSync;
    }

    final sync = _drainQueuedDeviceSyncs().whenComplete(
      () => _deviceSyncInFlight = null,
    );
    _deviceSyncInFlight = sync;
    return sync;
  }

  static Future<void> _drainQueuedDeviceSyncs() async {
    var passes = 0;
    do {
      _deviceSyncQueued = false;
      await _syncAuthenticatedDevice();
      passes++;
    } while (_deviceSyncQueued && passes < 2);

    if (_deviceSyncQueued) {
      _debugPushTrace('device_sync_queue_capped', {'max_passes': passes});
      _deviceSyncQueued = false;
    }
  }

  static Future<void> _syncAuthenticatedDevice() async {
    if (!_firebaseReady || !ApiClient.instance.hasToken) {
      _debugPushTrace('device_sync_skipped', {
        'firebase_ready': _firebaseReady,
        'authenticated': ApiClient.instance.hasToken,
      });
      return;
    }
    try {
      final permission = await _messaging.getNotificationSettings();
      _debugPushTrace('permission_checked', {
        'status': permission.authorizationStatus.name,
      });
      if (permission.authorizationStatus != AuthorizationStatus.authorized &&
          permission.authorizationStatus != AuthorizationStatus.provisional) {
        _debugPushTrace('device_sync_skipped', {
          'reason': 'permission_not_granted',
          'status': permission.authorizationStatus.name,
        });
        _diagnostic(
          'Dispositivo sin permiso push autorizado; no se registra token.',
        );
        return;
      }
      if (Platform.isIOS) {
        final apnsToken = await _getApnsTokenWithRetries();
        if (apnsToken == null) {
          _debugPushTrace('device_registration_skipped', {
            'reason': 'apns_token_unavailable',
          });
          _diagnostic(
            'No se registró el dispositivo iOS: apns_token_unavailable.',
          );
          return;
        }
      }
      final uuid = await _deviceUuid();
      _debugPushTrace('installation_identified', {'device_uuid': uuid});
      final token = await _messaging.getToken();
      if (token == null || token.trim().isEmpty) {
        _debugPushTrace('fcm_token_unavailable', {'available': false});
        _diagnostic('FCM no devolvio token para registrar el dispositivo.');
        return;
      }
      _debugPushTrace('fcm_token_available', {'available': true});
      await ApiClient.instance.registerDevice(
        deviceUuid: uuid,
        platform: Platform.isIOS ? 'ios' : 'android',
        pushToken: token,
        appVersion: const String.fromEnvironment('APP_VERSION'),
      );
      _debugPushTrace('device_registration_succeeded', {
        'device_uuid': uuid,
        'platform': _platformName,
      });
    } catch (error, stackTrace) {
      _debugPushTrace('device_sync_failed', {
        'exception': error.runtimeType.toString(),
        if (error is ApiException) 'http_status': error.statusCode,
        if (error is FirebaseException) 'firebase_code': error.code,
      });
      _diagnostic('No se pudo sincronizar el dispositivo.', error, stackTrace);
    }
  }

  static Future<String?> _getApnsTokenWithRetries() async {
    for (var attempt = 0; attempt <= apnsTokenRetryDelays.length; attempt++) {
      try {
        final token = await _messaging.getAPNSToken();
        if (token?.trim().isNotEmpty == true) {
          _debugPushTrace('apns_token_available', {
            'available': true,
            'attempt': attempt + 1,
          });
          return token;
        }
      } catch (error) {
        _debugPushTrace('apns_token_check_failed', {
          'attempt': attempt + 1,
          'exception': error.runtimeType.toString(),
          if (error is FirebaseException) 'firebase_code': error.code,
        });
      }

      if (attempt < apnsTokenRetryDelays.length) {
        final delay = apnsTokenRetryDelays[attempt];
        _debugPushTrace('apns_token_retry_scheduled', {
          'attempt': attempt + 1,
          'delay_ms': delay.inMilliseconds,
        });
        await Future<void>.delayed(delay);
      }
    }

    _debugPushTrace('apns_token_unavailable', {
      'attempts': apnsTokenRetryDelays.length + 1,
    });
    return null;
  }

  static Future<bool> revokeAuthenticatedDevice() async {
    if (!ApiClient.instance.hasToken) return false;
    try {
      await ApiClient.instance.revokeDevice(await _deviceUuid());
      return true;
    } catch (error, stackTrace) {
      _diagnostic(
        'No se pudo revocar remotamente el dispositivo.',
        error,
        stackTrace,
      );
      return false;
    }
  }

  static Future<void> clearLocalToken() async {
    if (!_firebaseReady) return;
    try {
      await _messaging.deleteToken();
    } catch (error, stackTrace) {
      _diagnostic('No se pudo borrar el token FCM local.', error, stackTrace);
    }
  }

  static Future<String> deviceUuidForCurrentInstallation() => _deviceUuid();

  static Future<void> _traceLocalTokenAvailability() async {
    try {
      final apnsToken = Platform.isIOS ? await _messaging.getAPNSToken() : null;
      _debugPushTrace('apns_token_available', {
        'available': !Platform.isIOS || apnsToken?.isNotEmpty == true,
      });
      if (Platform.isIOS && (apnsToken == null || apnsToken.isEmpty)) return;
      final fcmToken = await _messaging.getToken();
      _debugPushTrace('fcm_token_available', {
        'available': fcmToken?.isNotEmpty == true,
      });
    } catch (error) {
      _debugPushTrace('local_token_check_failed', {
        'exception': error.runtimeType.toString(),
        if (error is FirebaseException) 'firebase_code': error.code,
      });
    }
  }

  static Future<void> showLocalDebugNotification() async {
    if (!kDebugMode) throw UnsupportedError('push_debug_only');
    await _initializeLocalNotifications();
    const androidDetails = AndroidNotificationDetails(
      'redsky_general_notifications',
      'Red Sky Notifications',
      channelDescription: 'Alertas generales y operativas de Red Sky.',
      importance: Importance.high,
      priority: Priority.high,
    );
    const iosDetails = DarwinNotificationDetails(sound: 'default');
    await _localNotifications.show(
      908172,
      'Red Sky: simulación local',
      'Esta notificación se generó en el dispositivo; no pasó por FCM.',
      const NotificationDetails(android: androidDetails, iOS: iosDetails),
      payload: jsonEncode({
        'domain': 'diagnostic',
        'event': 'push.debug_local',
      }),
    );
  }

  static Future<Map<String, dynamic>> validateDebugRemotePayload() async {
    if (!kDebugMode) throw UnsupportedError('push_debug_only');
    await syncAuthenticatedDevice();
    return ApiClient.instance.validateDebugPushPayload(await _deviceUuid());
  }

  static Future<Map<String, dynamic>> sendDebugRemoteTest() async {
    if (!kDebugMode) throw UnsupportedError('push_debug_only');
    await syncAuthenticatedDevice();
    return ApiClient.instance.sendDebugRemotePush(await _deviceUuid());
  }

  static Future<String> _deviceUuid() async {
    final existing = await _secureStorage.read(key: _deviceUuidKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final generated = const Uuid().v4();
    await _secureStorage.write(
      key: _deviceUuidKey,
      value: generated,
      iOptions: const IOSOptions(
        accessibility: KeychainAccessibility.first_unlock_this_device,
      ),
    );
    return generated;
  }

  static void _diagnostic(
    String message, [
    Object? error,
    StackTrace? stackTrace,
  ]) {
    if (!AppEnvironment.current.allowsDiagnosticLogs) return;
    if (error == null) {
      debugPrint('[PUSH] $message');
      return;
    }

    final code = error is FirebaseException ? ' code=${error.code}' : '';
    debugPrint('[PUSH] $message ${error.runtimeType}$code');
  }

  static String get _platformName => Platform.isIOS ? 'ios' : 'android';

  static Map<String, Object?> _safeMessageContext(RemoteMessage message) => {
    'domain': message.data['domain']?.toString(),
    'event': message.data['event']?.toString(),
    'has_event_uuid': message.data['event_uuid']?.toString().isNotEmpty == true,
    'has_flight_request_id':
        message.data['flight_request_id']?.toString().isNotEmpty == true,
    'has_notification': message.notification != null,
  };

  static void _debugPushTrace(String event, Map<String, Object?> context) {
    if (!kDebugMode) return;
    debugPrint('[PUSH_DEBUG] ${jsonEncode({'event': event, ...context})}');
  }

  static Future<void> _showForegroundNotification(RemoteMessage message) async {
    final notification = message.notification;
    if (notification == null) return;

    final eventId = message.data['event_uuid']?.toString().trim() ?? '';
    final isCharterEvent =
        message.data['domain'] == 'charter' && eventId.isNotEmpty;
    if (isCharterEvent) {
      if (!_shownForegroundEventIds.add(eventId)) return;
      if (_shownForegroundEventIds.length > 128) {
        _shownForegroundEventIds.remove(_shownForegroundEventIds.first);
      }
    }

    const androidDetails = AndroidNotificationDetails(
      'redsky_general_notifications',
      'Red Sky Notifications',
      channelDescription: 'Alertas generales y operativas de Red Sky.',
      importance: Importance.high,
      priority: Priority.high,
    );
    const iosDetails = DarwinNotificationDetails();

    await _localNotifications.show(
      isCharterEvent ? _stableNotificationId(eventId) : notification.hashCode,
      notification.title,
      notification.body,
      const NotificationDetails(android: androidDetails, iOS: iosDetails),
      payload: jsonEncode(message.data),
    );
  }

  static int _stableNotificationId(String value) {
    var hash = 0x811c9dc5;
    for (final unit in value.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0x7fffffff;
    }
    return hash;
  }
}
