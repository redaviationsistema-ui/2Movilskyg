import 'dart:convert';

import 'app_environment.dart';

/// Names local data by the configured API URL, keeping DEMO and LIVE sessions
/// and caches apart without using the host to choose a Stripe mode.
class ApiEnvironmentScope {
  ApiEnvironmentScope._();

  static const productionApiBaseUrl =
      'https://uber-aviones.onrender.com/api/v1';

  static String get apiBaseUrl => AppEnvironment.current.apiBaseUrl;

  static bool get isDefaultProduction => apiBaseUrl == productionApiBaseUrl;

  static String get suffix =>
      base64Url.encode(utf8.encode(apiBaseUrl)).replaceAll('=', '');

  static String storageKey(String legacyKey) =>
      storageKeyForApiBaseUrl(legacyKey, apiBaseUrl);

  static String storageKeyForApiBaseUrl(String legacyKey, String baseUrl) =>
      baseUrl == productionApiBaseUrl
          ? legacyKey
          : '${legacyKey}_${base64Url.encode(utf8.encode(baseUrl)).replaceAll('=', '')}';

  static String databaseName(String legacyName) {
    return databaseNameForApiBaseUrl(legacyName, apiBaseUrl);
  }

  static String databaseNameForApiBaseUrl(String legacyName, String baseUrl) {
    if (baseUrl == productionApiBaseUrl) return legacyName;
    final encoded = base64Url.encode(utf8.encode(baseUrl)).replaceAll('=', '');
    final dot = legacyName.lastIndexOf('.');
    if (dot < 0) return '${legacyName}_$encoded';
    return '${legacyName.substring(0, dot)}_$encoded${legacyName.substring(dot)}';
  }
}
