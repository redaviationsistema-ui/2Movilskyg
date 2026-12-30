import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:red_sky/core/auth/secure_session_storage.dart';
import 'package:red_sky/core/cliente_api.dart';
import 'package:red_sky/providers/proveedor_autenticacion.dart';
import 'package:red_sky/services/push_notifications_client.dart';

void main() {
  group('AuthProvider sign in', () {
    test(
      'wrong credentials do not expire/clear a session and repeated attempts stay signed out',
      () async {
        var calls = 0;
        var expirationCalls = 0;
        final storage = MemorySessionStorage(null);
        final api = _api((request) async {
          if (request.url.path == '/api/v1/auth/login') {
            calls++;
            return _json(401, {'message': 'Unauthenticated.'});
          }
          throw StateError('Unexpected request');
        });
        api.setUnauthorizedHandler(() async => expirationCalls++);
        final provider = AuthProvider(api: api, sessionStorage: storage);
        await provider.signIn(email: 'person@example.test', password: 'wrong');
        await provider.signIn(email: 'person@example.test', password: 'wrong');
        expect(calls, 2);
        expect(expirationCalls, 0);
        expect(storage.token, isNull);
        expect(
          provider.errorMessage,
          'Correo electrónico o contraseña incorrectos.',
        );
        provider.dispose();
      },
    );

    test(
      'login server failure is distinct and later successful login works',
      () async {
        var calls = 0;
        final storage = MemorySessionStorage(null);
        final provider = AuthProvider(
          api: _api((request) async {
            calls++;
            if (calls == 1) return _json(500, {'message': 'internal'});
            return _json(
              200,
              _sessionPayload('client')..['token'] = 'login-token',
            );
          }),
          sessionStorage: storage,
        );
        await provider.signIn(email: 'person@example.test', password: 'pw');
        expect(
          provider.errorMessage,
          'El servidor no está disponible por el momento.',
        );
        await provider.signIn(email: 'person@example.test', password: 'pw');
        expect(provider.isAuthenticated, isTrue);
        expect(storage.token, 'login-token');
        provider.dispose();
      },
    );
  });

  group('AuthProvider bootstrap', () {
    test(
      'restores a client session from the canonical effective role',
      () async {
        final storage = MemorySessionStorage('valid-token');
        final api = _api((request) async {
          expect(request.url.path, '/api/v1/auth/me');
          expect(request.headers['authorization'], 'Bearer valid-token');
          return _json(200, _sessionPayload('client'));
        });
        final provider = AuthProvider(api: api, sessionStorage: storage);

        await provider.bootstrapSession();

        expect(provider.bootstrapState, SessionBootstrapState.authenticated);
        expect(provider.role, AppUserRole.client);
        expect(provider.user?.email, 'client@example.test');
        expect(storage.token, 'valid-token');
      },
    );

    test('invalid token clears the persisted session', () async {
      final storage = MemorySessionStorage('expired-token');
      final provider = AuthProvider(
        api: _api((_) async => _json(401, {'message': 'Unauthenticated.'})),
        sessionStorage: storage,
      );

      await provider.bootstrapSession();

      expect(provider.bootstrapState, SessionBootstrapState.signedOut);
      expect(provider.role, AppUserRole.unknown);
      expect(storage.token, isNull);
    });

    test(
      'missing token opens login without waiting for a redundant Keychain delete',
      () async {
        final storage = _HangingDeleteSessionStorage();
        final provider = AuthProvider(
          api: _api((_) async => throw StateError('No API request expected')),
          sessionStorage: storage,
        );

        await provider.bootstrapSession().timeout(const Duration(seconds: 1));

        expect(provider.bootstrapState, SessionBootstrapState.signedOut);
        expect(provider.isAuthenticated, isFalse);
        expect(storage.deleteCalled, isFalse);
      },
    );

    test(
      'network failure preserves the persisted token and does not infer role',
      () async {
        final storage = MemorySessionStorage('offline-token');
        final provider = AuthProvider(
          api: _api((_) async => throw http.ClientException('offline')),
          sessionStorage: storage,
        );

        await provider.bootstrapSession();

        expect(provider.bootstrapState, SessionBootstrapState.offline);
        expect(provider.role, AppUserRole.unknown);
        expect(storage.token, 'offline-token');
      },
    );

    test('unknown effective role fails closed', () async {
      final storage = MemorySessionStorage('valid-token');
      final provider = AuthProvider(
        api: _api((_) async => _json(200, _sessionPayload('invented-role'))),
        sessionStorage: storage,
      );

      await provider.bootstrapSession();

      expect(provider.bootstrapState, SessionBootstrapState.denied);
      expect(provider.role, AppUserRole.unknown);
      expect(provider.isAuthenticated, isFalse);
      expect(storage.token, isNull);
    });
  });

  group('AuthProvider push device lifecycle', () {
    test(
      'logout revokes this installation and clears its local FCM token',
      () async {
        final storage = MemorySessionStorage('client-session');
        final push = _FakePushNotificationsClient();
        final api = _api((request) async {
          if (request.url.path == '/api/v1/auth/me') {
            return _json(200, _sessionPayload('client'));
          }
          if (request.url.path == '/api/v1/auth/logout') {
            expect(request.headers['authorization'], 'Bearer client-session');
            expect(jsonDecode(request.body), {
              'device_uuid': 'installation-uuid',
            });
            return _json(200, {'success': true});
          }
          throw StateError('Unexpected request ${request.url.path}');
        });
        final provider = AuthProvider(
          api: api,
          sessionStorage: storage,
          pushNotifications: push,
        );

        await provider.bootstrapSession();
        await provider.signOut();

        expect(provider.isAuthenticated, isFalse);
        expect(storage.token, isNull);
        expect(push.revocations, 0);
        expect(push.localTokenClears, 1);
        provider.dispose();
      },
    );

    test(
      'expired session attempts exact-device revocation and clears local token',
      () async {
        final storage = MemorySessionStorage('expired-session');
        final push = _FakePushNotificationsClient();
        final provider = AuthProvider(
          api: _api((_) async => _json(401, {'message': 'Unauthenticated.'})),
          sessionStorage: storage,
          pushNotifications: push,
        );

        await provider.bootstrapSession();

        expect(provider.bootstrapState, SessionBootstrapState.signedOut);
        expect(storage.token, isNull);
        expect(push.revocations, 1);
        expect(push.localTokenClears, 1);
        provider.dispose();
      },
    );

    test(
      'changing account ends the previous installation binding before syncing the new account',
      () async {
        final storage = MemorySessionStorage('old-session');
        final push = _FakePushNotificationsClient();
        final paths = <String>[];
        final api = _api((request) async {
          paths.add(request.url.path);
          if (request.url.path == '/api/v1/auth/me') {
            return _json(200, _sessionPayload('client'));
          }
          if (request.url.path == '/api/v1/auth/login') {
            return _json(200, {
              ..._sessionPayload('client'),
              'token': 'new-session',
              'user': {
                ...(_sessionPayload('client')['user'] as Map<String, dynamic>),
                'id': 8,
              },
            });
          }
          if (request.url.path == '/api/v1/auth/logout') {
            expect(request.headers['authorization'], 'Bearer old-session');
            expect(jsonDecode(request.body), {
              'device_uuid': 'installation-uuid',
            });
            return _json(200, {'success': true});
          }
          throw StateError('Unexpected request ${request.url.path}');
        });
        final provider = AuthProvider(
          api: api,
          sessionStorage: storage,
          pushNotifications: push,
        );

        await provider.bootstrapSession();
        await provider.signIn(email: 'new@example.test', password: 'pw');

        expect(
          paths.indexOf('/api/v1/auth/login'),
          lessThan(paths.indexOf('/api/v1/auth/logout')),
        );
        expect(storage.token, 'new-session');
        expect(provider.user?.id, '8');
        expect(push.localTokenClears, 1);
        expect(push.syncCalls, 2);
        provider.dispose();
      },
    );
  });

  group('AuthProvider registerClient', () {
    test(
      'accepts alternative backend identity validation fields when registration is already verified',
      () async {
        final storage = MemorySessionStorage(null);
        final selfie = File(
          '${Directory.systemTemp.path}/auth_provider_register_client_verified_selfie.jpg',
        );
        await selfie.writeAsBytes(List<int>.filled(32, 1), flush: true);
        addTearDown(() async {
          if (await selfie.exists()) {
            await selfie.delete();
          }
        });

        final provider = AuthProvider(
          api: _api((request) async {
            expect(request.url.path, '/api/v1/auth/register');
            return _json(201, {
              'success': true,
              'token': 'register-token',
              'login_context': {'effective_role': 'client'},
              'user': {
                'id': 10,
                'name': 'Client',
                'email': 'client@example.test',
                'role': 'client',
                'requires_identity_validation': '1',
                'identity_verification_status': 'approved',
                'biometric_image_saved': true,
                'biometric_selfie_path': 'biometrics/selfies/client.jpg',
                'profile': {'document_number': 'ABC123456'},
              },
            });
          }),
          sessionStorage: storage,
        );

        final ok = await provider.registerClient(
          name: 'Client',
          email: 'client@example.test',
          phone: '+52 5555555555',
          password: 'Password123!',
          passwordConfirmation: 'Password123!',
          documentNumber: 'ABC123456',
          identityValidationRequired: true,
          selfieBiometric: selfie,
        );

        expect(ok, isTrue);
        expect(provider.errorMessage, isNull);
        expect(provider.isAuthenticated, isTrue);
        expect(storage.token, 'register-token');
      },
    );

    test(
      'accepts pending identity with saved selfie as successful registration',
      () async {
        final storage = MemorySessionStorage(null);
        final selfie = File(
          '${Directory.systemTemp.path}/auth_provider_register_client_verified_selfie.jpg',
        );
        await selfie.writeAsBytes(List<int>.filled(32, 1), flush: true);
        addTearDown(() async {
          if (await selfie.exists()) {
            await selfie.delete();
          }
        });

        final provider = AuthProvider(
          api: _api((request) async {
            expect(request.url.path, '/api/v1/auth/register');
            return _json(201, {
              'success': true,
              'token': 'register-token',
              'login_context': {'effective_role': 'client'},
              'user': {
                'id': 10,
                'name': 'Client',
                'email': 'client@example.test',
                'role': 'client',
                'requires_identity_validation': '1',
                'identity_verification_status': 'pending',
                'biometric_image_saved': true,
                'biometric_selfie_path': 'biometrics/selfies/client.jpg',
                'profile': {'document_number': 'ABC123456'},
              },
            });
          }),
          sessionStorage: storage,
        );

        final ok = await provider.registerClient(
          name: 'Client',
          email: 'client@example.test',
          phone: '+52 5555555555',
          password: 'Password123!',
          passwordConfirmation: 'Password123!',
          documentNumber: 'ABC123456',
          identityValidationRequired: true,
          selfieBiometric: selfie,
        );

        expect(ok, isTrue);
        expect(provider.errorMessage, isNull);
        expect(provider.registrationIdentityMessage, contains('pendiente'));
        expect(provider.isAuthenticated, isTrue);
        expect(storage.token, 'register-token');
      },
    );

    test(
      'fails closed when backend omits the persisted document number',
      () async {
        final storage = MemorySessionStorage(null);
        final provider = AuthProvider(
          api: _api((request) async {
            expect(request.url.path, '/api/v1/auth/register');
            return _json(201, {
              'success': true,
              'token': 'register-token',
              'login_context': {'effective_role': 'client'},
              'user': {
                'id': 8,
                'name': 'Client',
                'email': 'client@example.test',
                'role': 'client',
                'profile': {
                  'identity_validation_required': true,
                  'document_number': '',
                },
                'identity_verification_status': 'approved',
                'biometric_image_saved': true,
                'biometric_selfie_path': 'biometrics/selfies/client.jpg',
              },
            });
          }),
          sessionStorage: storage,
        );

        final ok = await provider.registerClient(
          name: 'Client',
          email: 'client@example.test',
          phone: '+52 5555555555',
          password: 'Password123!',
          passwordConfirmation: 'Password123!',
          documentNumber: 'ABC123456',
          identityValidationRequired: true,
        );

        expect(ok, isFalse);
        expect(
          provider.errorMessage,
          'El backend no confirmo el numero de documento guardado en el perfil.',
        );
        expect(provider.isAuthenticated, isFalse);
        expect(storage.token, isNull);
      },
    );

    test(
      'fails closed when backend omits the saved biometric selfie reference',
      () async {
        final storage = MemorySessionStorage(null);
        final selfie = File(
          '${Directory.systemTemp.path}/auth_provider_register_client_selfie.jpg',
        );
        await selfie.writeAsBytes(List<int>.filled(32, 1), flush: true);
        addTearDown(() async {
          if (await selfie.exists()) {
            await selfie.delete();
          }
        });

        final provider = AuthProvider(
          api: _api((request) async {
            expect(request.url.path, '/api/v1/auth/register');
            return _json(201, {
              'success': true,
              'token': 'register-token',
              'login_context': {'effective_role': 'client'},
              'user': {
                'id': 9,
                'name': 'Client',
                'email': 'client@example.test',
                'role': 'client',
                'profile': {
                  'identity_validation_required': true,
                  'document_number': 'ABC123456',
                },
                'identity_verification_status': 'approved',
                'biometric_image_saved': true,
                'biometric_selfie_path': '',
                'biometric_selfie_url': '',
              },
            });
          }),
          sessionStorage: storage,
        );

        final ok = await provider.registerClient(
          name: 'Client',
          email: 'client@example.test',
          phone: '+52 5555555555',
          password: 'Password123!',
          passwordConfirmation: 'Password123!',
          documentNumber: 'ABC123456',
          identityValidationRequired: true,
          selfieBiometric: selfie,
        );

        expect(ok, isFalse);
        expect(
          provider.errorMessage,
          'El backend no devolvio la referencia de la selfie biometrica guardada.',
        );
        expect(provider.isAuthenticated, isFalse);
        expect(storage.token, isNull);
      },
    );
  });
}

ApiClient _api(MockClientHandler handler) => ApiClient.forTesting(
  baseUrl: 'https://api.example.test/api/v1',
  httpClient: MockClient(handler),
);

http.Response _json(int status, Map<String, dynamic> payload) => http.Response(
  jsonEncode(payload),
  status,
  headers: {'content-type': 'application/json'},
);

Map<String, dynamic> _sessionPayload(String role) => {
  'success': true,
  'user': {
    'id': 7,
    'name': 'Client',
    'email': 'client@example.test',
    'role': 'client',
  },
  'login_context': {'effective_role': role},
};

class MemorySessionStorage implements SessionStorage {
  MemorySessionStorage(this.token);

  String? token;

  @override
  Future<void> deleteToken() async => token = null;

  @override
  Future<String?> readToken() async => token;

  @override
  Future<void> writeToken(String value) async => token = value;
}

class _HangingDeleteSessionStorage implements SessionStorage {
  bool deleteCalled = false;

  @override
  Future<String?> readToken() async => null;

  @override
  Future<void> writeToken(String token) async {}

  @override
  Future<void> deleteToken() {
    deleteCalled = true;
    return Completer<void>().future;
  }
}

class _FakePushNotificationsClient implements PushNotificationsClient {
  int syncCalls = 0;
  int revocations = 0;
  int localTokenClears = 0;

  @override
  Future<AuthorizationStatus> authorizationStatus() async =>
      AuthorizationStatus.authorized;

  @override
  Future<bool> requestPermissionContextually() async => true;

  @override
  Future<void> syncAuthenticatedDevice() async {
    syncCalls++;
  }

  @override
  Future<bool> revokeAuthenticatedDevice() async {
    revocations++;
    return true;
  }

  @override
  Future<void> clearLocalToken() async {
    localTokenClears++;
  }

  @override
  Future<String> deviceUuid() async => 'installation-uuid';

  @override
  Future<void> showLocalDebugNotification() async {}

  @override
  Future<Map<String, dynamic>> validateDebugRemotePayload() async => {};

  @override
  Future<Map<String, dynamic>> sendDebugRemoteTest() async => {};
}
