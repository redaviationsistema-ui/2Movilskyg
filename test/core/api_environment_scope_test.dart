import 'package:flutter_test/flutter_test.dart';
import 'package:red_sky/core/config/api_environment_scope.dart';

void main() {
  test('keeps the established production token key and cache filename', () {
    const production = ApiEnvironmentScope.productionApiBaseUrl;
    expect(
      ApiEnvironmentScope.storageKeyForApiBaseUrl('token', production),
      'token',
    );
    expect(
      ApiEnvironmentScope.databaseNameForApiBaseUrl(
        'reservation_cache.db',
        production,
      ),
      'reservation_cache.db',
    );
  });

  test('uses distinct safe scopes for different explicit backend URLs', () {
    final first = ApiEnvironmentScope.storageKeyForApiBaseUrl(
      'backend_token',
      'https://demo-a.example.test/api/v1',
    );
    final second = ApiEnvironmentScope.storageKeyForApiBaseUrl(
      'backend_token',
      'https://demo-b.example.test/api/v1',
    );
    expect(first, isNot(second));
    expect(first, startsWith('backend_token_'));
    expect(first, matches(RegExp(r'^[A-Za-z0-9_-]+$')));
    expect(
      ApiEnvironmentScope.databaseNameForApiBaseUrl(
        'reservation_cache.db',
        'https://demo-a.example.test/api/v1',
      ),
      endsWith('.db'),
    );
    expect(
      ApiEnvironmentScope.databaseNameForApiBaseUrl(
        'reservation_cache.db',
        'https://demo-a.example.test/api/v1',
      ),
      isNot('reservation_cache.db'),
    );
  });
}
