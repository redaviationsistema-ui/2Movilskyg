import 'package:flutter/foundation.dart';

import 'flutter_test_mode.dart';
import 'integration_target_guard.dart';

enum AppEnvironmentName { development, staging, debugCommercial, production }

class AppEnvironment {
  const AppEnvironment._({required this.name, required this.apiBaseUrl});

  static const productionApiBaseUrl =
      'https://uber-aviones.onrender.com/api/v1';

  /// Debug defaults to the commercial Laravel API. DEMO is opt-in through
  /// BACKEND_ENVIRONMENT=demo and then requires an explicit valid URL.
  static const configuredDemoApiBaseUrl = '';

  static final AppEnvironment current = resolve(
    isRelease: kReleaseMode,
    integrationTest: const bool.fromEnvironment(
      'INTEGRATION_TEST',
      defaultValue: false,
    ),
    apiBaseUrlOverride: const String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: '',
    ),
    demoApiBaseUrlOverride: const String.fromEnvironment(
      'DEMO_API_BASE_URL',
      defaultValue: '',
    ),
    backendEnvironment: const String.fromEnvironment(
      'BACKEND_ENVIRONMENT',
      defaultValue: '',
    ),
    unitTestMode: isFlutterTestMode,
  );

  final AppEnvironmentName name;
  final String apiBaseUrl;

  bool get isProduction => name == AppEnvironmentName.production;
  bool get showsEnvironmentBadge => !isProduction;
  bool get allowsDiagnosticLogs => name == AppEnvironmentName.development;
  String get label => switch (name) {
    AppEnvironmentName.production => 'PRODUCTION',
    AppEnvironmentName.debugCommercial => 'DEBUG · BACKEND COMERCIAL',
    AppEnvironmentName.staging => 'STAGING',
    AppEnvironmentName.development => 'DEMO',
  };

  /// Resolves build targets centrally so Debug can never silently use LIVE and
  /// Release can never be redirected by a development dart-define.
  @visibleForTesting
  static AppEnvironment resolve({
    required bool isRelease,
    bool integrationTest = false,
    String apiBaseUrlOverride = '',
    String demoApiBaseUrlOverride = '',
    String configuredDemoApiBaseUrl = AppEnvironment.configuredDemoApiBaseUrl,
    String backendEnvironment = '',
    bool unitTestMode = false,
  }) {
    if (isRelease) {
      return const AppEnvironment._(
        name: AppEnvironmentName.production,
        apiBaseUrl: productionApiBaseUrl,
      );
    }

    final explicitUrl = apiBaseUrlOverride.trim();
    final demoUrl = demoApiBaseUrlOverride.trim();
    final useDemo = backendEnvironment.trim().toLowerCase() == 'demo';
    if (backendEnvironment.trim().isNotEmpty &&
        !useDemo &&
        backendEnvironment.trim().toLowerCase() != 'commercial') {
      throw StateError('BACKEND_ENVIRONMENT debe ser demo o commercial.');
    }
    if (useDemo && explicitUrl.isNotEmpty) {
      throw StateError(
        'Para DEMO configura DEMO_API_BASE_URL, no API_BASE_URL.',
      );
    }
    if (!useDemo && demoUrl.isNotEmpty && explicitUrl.isEmpty) {
      throw StateError('DEMO_API_BASE_URL requiere BACKEND_ENVIRONMENT=demo.');
    }
    if (unitTestMode && explicitUrl.isEmpty && !useDemo) {
      return const AppEnvironment._(
        name: AppEnvironmentName.development,
        apiBaseUrl: 'https://127.0.0.1:9/api/v1',
      );
    }
    final rawUrl =
        integrationTest
            ? explicitUrl
            : useDemo
            ? demoUrl.isNotEmpty
                ? demoUrl
                : configuredDemoApiBaseUrl.trim()
            : explicitUrl.isNotEmpty
            ? explicitUrl
            : productionApiBaseUrl;

    if (rawUrl.isEmpty) {
      throw StateError(
        'Backend de Debug no configurado. Entorno DEMO no configurado.',
      );
    }

    final safeUrl =
        integrationTest
            ? IntegrationTargetGuard.requireLoopbackApiBaseUrl(rawUrl)
            : _validateDevelopmentUrl(rawUrl);
    return AppEnvironment._(
      name:
          useDemo || integrationTest
              ? AppEnvironmentName.development
              : rawUrl == productionApiBaseUrl
              ? AppEnvironmentName.debugCommercial
              : AppEnvironmentName.development,
      apiBaseUrl: safeUrl,
    );
  }

  static String _validateDevelopmentUrl(String rawUrl) {
    final normalized = rawUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.tryParse(normalized);
    if (uri == null ||
        !const {'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw StateError('La URL DEMO debe ser una URL HTTP(S) válida y segura.');
    }
    final loopbackHosts = {'localhost', '127.0.0.1', '::1'};
    if (uri.scheme != 'https' && !loopbackHosts.contains(uri.host)) {
      throw StateError('La URL DEMO debe usar HTTPS fuera de loopback.');
    }
    return normalized;
  }
}
