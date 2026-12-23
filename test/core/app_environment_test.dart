import 'package:flutter_test/flutter_test.dart';
import 'package:red_sky/core/config/app_environment.dart';

void main() {
  group('AppEnvironment Debug', () {
    test('uses the centrally configured DEMO URL without per-run defines', () {
      final environment = AppEnvironment.resolve(
        isRelease: false,
        configuredDemoApiBaseUrl: 'https://laravel-demo.example.test/api/v1/',
      );

      expect(
        environment.apiBaseUrl,
        'https://laravel-demo.example.test/api/v1',
      );
      expect(environment.name, AppEnvironmentName.development);
      expect(environment.label, 'DEMO');
      expect(environment.showsEnvironmentBadge, isTrue);
    });

    test('allows a development URL override', () {
      final environment = AppEnvironment.resolve(
        isRelease: false,
        apiBaseUrlOverride: 'https://custom-demo.example.test/api/v1',
        configuredDemoApiBaseUrl: 'https://laravel-demo.example.test/api/v1',
      );

      expect(environment.apiBaseUrl, 'https://custom-demo.example.test/api/v1');
    });

    test('does not fall back to production when DEMO URL is missing', () {
      expect(
        () => AppEnvironment.resolve(isRelease: false),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            allOf(
              contains('Entorno DEMO no configurado'),
              contains('No se utilizará'),
            ),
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
