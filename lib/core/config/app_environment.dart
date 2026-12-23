import 'package:flutter/foundation.dart';

import 'flutter_test_mode.dart';
import 'integration_target_guard.dart';

enum AppEnvironmentName { development, staging, production }

class AppEnvironment {
  const AppEnvironment._({required this.name, required this.apiBaseUrl});

  static const productionApiBaseUrl =
      'https://uber-aviones.onrender.com/api/v1';

  /// Set this once an authorized, isolated Laravel DEMO API URL is supplied.
  /// An empty value makes the normal Debug app stop with a clear message.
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
    unitTestMode: isFlutterTestMode,
  );

  final AppEnvironmentName name;
  final String apiBaseUrl;

  bool get isProduction => name == AppEnvironmentName.production;
  bool get showsEnvironmentBadge => !isProduction;
  bool get allowsDiagnosticLogs => name == AppEnvironmentName.development;
  String get label => isProduction ? 'PRODUCTION' : 'DEMO';

  /// Resolves build targets centrally so Debug can never silently use LIVE and
  /// Release can never be redirected by a development dart-define.
  @visibleForTesting
  static AppEnvironment resolve({
    required bool isRelease,
    bool integrationTest = false,
    String apiBaseUrlOverride = '',
    String demoApiBaseUrlOverride = '',
    String configuredDemoApiBaseUrl = AppEnvironment.configuredDemoApiBaseUrl,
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
    final rawUrl =
        integrationTest
            ? explicitUrl
            : explicitUrl.isNotEmpty
            ? explicitUrl
            : demoUrl.isNotEmpty
            ? demoUrl
            : configuredDemoApiBaseUrl.trim();

    if (rawUrl.isEmpty && unitTestMode) {
      return const AppEnvironment._(
        name: AppEnvironmentName.development,
        apiBaseUrl: 'https://127.0.0.1:9/api/v1',
      );
    }
    if (rawUrl.isEmpty) {
      return const AppEnvironment._(
        name: AppEnvironmentName.production,
        apiBaseUrl: productionApiBaseUrl,
      );
    }

    final safeUrl =
        integrationTest
            ? IntegrationTargetGuard.requireLoopbackApiBaseUrl(rawUrl)
            : _validateDevelopmentUrl(rawUrl);
    return AppEnvironment._(
      name: AppEnvironmentName.development,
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
