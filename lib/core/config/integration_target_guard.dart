class IntegrationTargetGuard {
  static String requireLoopbackApiBaseUrl(String rawUrl) {
    final normalized = rawUrl.trim();
    final uri = Uri.tryParse(normalized);
    if (normalized.isEmpty ||
        uri == null ||
        !uri.hasScheme ||
        uri.host.isEmpty) {
      throw StateError(
        'API_BASE_URL debe configurarse explícitamente para integración.',
      );
    }
    if (!const {'http', 'https'}.contains(uri.scheme.toLowerCase()) ||
        uri.userInfo.isNotEmpty) {
      throw StateError(
        'API_BASE_URL debe ser HTTP(S) y no incluir credenciales.',
      );
    }
    if (!const {
      'localhost',
      '127.0.0.1',
      '::1',
      '[::1]',
    }.contains(uri.host.toLowerCase())) {
      throw StateError(
        'La integración Flutter solo admite un host loopback explícito.',
      );
    }
    return normalized.replaceFirst(RegExp(r'/+$'), '');
  }
}
