import 'package:flutter_test/flutter_test.dart';
import 'package:red_sky/core/config/integration_target_guard.dart';

void main() {
  test('permits only explicit loopback API targets for integration runs', () {
    expect(
      IntegrationTargetGuard.requireLoopbackApiBaseUrl(
        'http://127.0.0.1:8000/api/v1/',
      ),
      'http://127.0.0.1:8000/api/v1',
    );
    expect(
      () => IntegrationTargetGuard.requireLoopbackApiBaseUrl(''),
      throwsStateError,
    );
    expect(
      () => IntegrationTargetGuard.requireLoopbackApiBaseUrl(
        'https://uber-aviones.onrender.com/api/v1',
      ),
      throwsStateError,
    );
  });
}
