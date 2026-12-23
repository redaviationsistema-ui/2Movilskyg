import 'package:flutter_test/flutter_test.dart';
import 'package:red_sky/core/config/app_environment.dart';

void main() {
  group('AppEnvironment Debug', () {
    test('defaults Debug to commercial API without per-run defines', () {
      final environment = AppEnvironment.resolve(isRelease: false);

      expect(environment.apiBaseUrl, AppEnvironment.productionApiBaseUrl);
      expect(environment.name, AppEnvironmentName.debugCommercial);
      expect(environment.label, 'DEBUG · BACKEND COMERCIAL');
      expect(environment.showsEnvironmentBadge, isTrue);
    });

    test('allows a development URL override', () {
      final environment = AppEnvironment.resolve(
        isRelease: false,
        backendEnvironment: 'commercial',
        apiBaseUrlOverride: 'https://custom-commercial.example.test/api/v1',
      );

      expect(
        environment.apiBaseUrl,
        'https://custom-commercial.example.test/api/v1',
      );
    });

    test('allows explicit commercial backend selection in Debug', () {
      final environment = AppEnvironment.resolve(
        isRelease: false,
        backendEnvironment: 'commercial',
        apiBaseUrlOverride: AppEnvironment.productionApiBaseUrl,
      );

      expect(environment.apiBaseUrl, AppEnvironment.productionApiBaseUrl);
      expect(environment.isProduction, isFalse);
      expect(environment.showsEnvironmentBadge, isTrue);
    });

    test('explicit DEMO selection fails when its URL is missing', () {
      expect(
        () => AppEnvironment.resolve(
          isRelease: false,
          backendEnvironment: 'demo',
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('Entorno DEMO no configurado'),
          ),
        ),
      );
    });

    test('isolates unit tests to a local loopback API', () {
      final environment = AppEnvironment.resolve(
        isRelease: false,
        unitTestMode: true,
      );

      expect(environment.apiBaseUrl, 'https://127.0.0.1:9/api/v1');
      expect(
        environment.apiBaseUrl,
        isNot(AppEnvironment.productionApiBaseUrl),
      );
    });
  });

  group('AppEnvironment Release', () {
    test('always uses the commercial production API', () {
      final environment = AppEnvironment.resolve(
        isRelease: true,
        apiBaseUrlOverride: 'https://custom-demo.example.test/api/v1',
        demoApiBaseUrlOverride: 'https://laravel-demo.example.test/api/v1',
        configuredDemoApiBaseUrl: 'https://laravel-demo.example.test/api/v1',
      );

      expect(environment.apiBaseUrl, AppEnvironment.productionApiBaseUrl);
      expect(environment.name, AppEnvironmentName.production);
      expect(environment.showsEnvironmentBadge, isFalse);
    });
  });

  test('integration tests stay restricted to loopback', () {
    expect(
      () => AppEnvironment.resolve(
        isRelease: false,
        integrationTest: true,
        apiBaseUrlOverride: 'https://laravel-demo.example.test/api/v1',
      ),
      throwsStateError,
    );
  });
}
