import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:red_sky/core/cliente_api.dart';

void main() {
  test(
    'device registration updates the same installation when FCM renews its token',
    () async {
      final bodies = <Map<String, dynamic>>[];
      final api = ApiClient.forTesting(
        baseUrl: 'https://api.example.test/api/v1',
        httpClient: MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/api/v1/auth/devices');
          expect(request.headers['authorization'], 'Bearer client-token');
          bodies.add(jsonDecode(request.body) as Map<String, dynamic>);
          return http.Response('{"success":true}', 200);
        }),
      )..setToken('client-token');

      await api.registerDevice(
        deviceUuid: 'installation-uuid',
        platform: 'ios',
        pushToken: 'first-fcm-token',
        appVersion: '1.0.1',
      );
      await api.registerDevice(
        deviceUuid: 'installation-uuid',
        platform: 'ios',
        pushToken: 'renewed-fcm-token',
        appVersion: '1.0.1',
      );

      expect(bodies, hasLength(2));
      expect(bodies[0]['device_uuid'], 'installation-uuid');
      expect(bodies[0]['push_token'], 'first-fcm-token');
      expect(bodies[1]['device_uuid'], 'installation-uuid');
      expect(bodies[1]['push_token'], 'renewed-fcm-token');
    },
  );
}
