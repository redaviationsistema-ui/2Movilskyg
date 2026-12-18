import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';
import 'package:red_sky/core/config/integration_target_guard.dart';

Future<void> main() {
  final apiBaseUrl = Platform.environment['API_BASE_URL'] ?? '';
  IntegrationTargetGuard.requireLoopbackApiBaseUrl(apiBaseUrl);
  return integrationDriver();
}
