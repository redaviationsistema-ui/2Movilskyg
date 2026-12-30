import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/acceso_comercial_cliente.dart';
import '../core/auth/secure_session_storage.dart';
import '../core/auth/session_cleanup_registry.dart';
import '../core/cliente_api.dart';
import '../core/config/app_environment.dart';
import '../services/push_notifications_client.dart';

enum AppUserRole { client, operator, admin, crew, unknown }

enum SessionBootstrapState {
  checking,
  authenticated,
  signedOut,
  offline,
  denied,
}

class AuthProvider extends ChangeNotifier {
  AuthProvider({
    ApiClient? api,
    SessionStorage? sessionStorage,
    PushNotificationsClient? pushNotifications,
  }) : _api = api ?? ApiClient.instance,
       _sessionStorage = sessionStorage ?? SecureSessionStorage(),
       _pushNotifications =
           pushNotifications ?? const FirebasePushNotificationsClient() {
    _api.setUnauthorizedHandler(_expireSession);
  }

  final ApiClient _api;
  final SessionStorage _sessionStorage;
  final PushNotificationsClient _pushNotifications;

  BackendUser? _user;
  Map<String, dynamic>? _accessData;
  Map<String, dynamic>? _loginContext;
  Map<String, dynamic>? _userPayload;

  bool isLoading = false;
  String? errorMessage;
  AppUserRole role = AppUserRole.unknown;
  SessionBootstrapState bootstrapState = SessionBootstrapState.checking;
  bool _bootstrapStarted = false;
  Future<void>? _expirationInFlight;

  String? get session => _api.hasToken ? 'backend-token' : null;
  BackendUser? get user => _user;
  Map<String, dynamic>? get accessData => _accessData;
  Map<String, dynamic>? get loginContext => _loginContext;
  Map<String, dynamic>? get userPayload => _userPayload;
  bool get isAuthenticated => _user != null;
  bool get hasVerifiedEmail =>
      _userPayload?['has_verified_email'] == true ||
      (_userPayload?['email_verified_at']?.toString().isNotEmpty ?? false);
  bool get isBootstrapping => bootstrapState == SessionBootstrapState.checking;

  String get identityStatus =>
      _userPayload?['identity_verification_status']?.toString() ?? 'pending';

  String get registrationIdentityMessage {
    switch (identityStatus) {
      case 'approved':
        return 'Cuenta creada. Identidad aprobada.';
      case 'rejected':
        return 'Cuenta creada. Identidad rechazada; requiere revisión.';
      default:
        return 'Cuenta creada. Identidad pendiente de revisión.';
    }
  }

  String get displayName {
    if (_user?.companyName.isNotEmpty == true) {
      return _user!.companyName;
    }
    if (_user?.name.isNotEmpty == true) {
      return _user!.name;
    }
    return 'Red Sky';
  }

  Future<void> signIn({required String email, required String password}) async {
    if (isLoading) return;
    isLoading = true;
    errorMessage = null;
    notifyListeners();

    try {
      final normalizedEmail = email.trim().toLowerCase();
      final response = await _api.login(
        email: normalizedEmail,
        password: password,
      );

      final token = _resolveToken(response);
      if (token == null || token.trim().isEmpty) {
        throw const ApiException('La respuesta no incluyó una sesión válida.');
      }
      final previousUserId = _user?.id;
      final nextUserId = _sessionUserId(response);
      if (previousUserId != null &&
          nextUserId != null &&
          previousUserId != nextUserId) {
        await _endPreviousDeviceSession();
      }
      _api.setToken(token);
      _storeSessionPayload(response, requireEffectiveRole: true);
      await _sessionStorage.writeToken(token);
      bootstrapState = SessionBootstrapState.authenticated;
      await _pushNotifications.syncAuthenticatedDevice();
    } on ApiException catch (e) {
      if (e.statusCode == 401) {
        errorMessage = 'Correo electrónico o contraseña incorrectos.';
      } else if (e.statusCode == 500 || (e.statusCode ?? 0) >= 500) {
        errorMessage = 'El servidor no está disponible por el momento.';
      } else {
        errorMessage = _apiErrorMessage(e);
      }
      bootstrapState = SessionBootstrapState.signedOut;
    } on SocketException {
      errorMessage = 'No fue posible conectar con el servidor.';
    } on HttpException {
      errorMessage = 'No fue posible conectar con el servidor.';
    } catch (_) {
      errorMessage = 'No fue posible conectar con el servidor.';
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> registerClient({
    required String name,
    String fullName = '',
    String lastName = '',
    required String email,
    required String phone,
    required String password,
    required String passwordConfirmation,
    String birthDate = '',
    String nationality = '',
    String base = '',
    String clientType = '',
    String companyName = '',
    String taxId = '',
    String documentType = 'INE',
    String documentIssuingCountry = '',
    String documentNumber = '',
    String ineCurp = '',
    String ineCic = '',
    String ineOcr = '',
    String ineScanRaw = '',
    String ineScanStatus = '',
    String identityVerificationStatus = '',
    String identityVerificationMessage = '',
    bool identityVerified = false,
    bool faceDetected = false,
    int facesCount = 0,
    double? faceConfidence,
    double? qualityBrightness,
    double? qualitySharpness,
    double? poseYaw,
    double? posePitch,
    double? poseRoll,
    bool? faceOccluded,
    bool biometricImageSaved = false,
    String biometricCapturedAt = '',
    String biometricProvider = 'aws_rekognition',
    String biometricTemplateType = 'selfie-photo',
    bool identityValidationRequired = true,
    String identificationDocumentId = '',
    File? ineFront,
    File? ineBack,
    File? selfieBiometric,
  }) async {
    isLoading = true;
    errorMessage = null;
    notifyListeners();

    try {
      final response = await _api.registerClient(
        name: name.trim(),
        fullName: fullName.trim(),
        lastName: lastName.trim(),
        email: email.trim().toLowerCase(),
        phone: phone.trim(),
        password: password,
        passwordConfirmation: passwordConfirmation,
        birthDate: birthDate,
        nationality: nationality.trim(),
        base: base.trim(),
        clientType: clientType.trim(),
        companyName: companyName.trim(),
        taxId: taxId.trim(),
        documentType: documentType.trim().isEmpty ? 'INE' : documentType.trim(),
        documentIssuingCountry: documentIssuingCountry.trim(),
        documentNumber: documentNumber.trim(),
        ineCurp: ineCurp.trim(),
        ineCic: ineCic.trim(),
        ineOcr: ineOcr.trim(),
        ineScanRaw: ineScanRaw.trim(),
        ineScanStatus: ineScanStatus.trim(),
        identityVerificationStatus: identityVerificationStatus.trim(),
        identityVerificationMessage: identityVerificationMessage.trim(),
        identityVerified: identityVerified,
        faceDetected: faceDetected,
        facesCount: facesCount,
        faceConfidence: faceConfidence,
        qualityBrightness: qualityBrightness,
        qualitySharpness: qualitySharpness,
        poseYaw: poseYaw,
        posePitch: posePitch,
        poseRoll: poseRoll,
        faceOccluded: faceOccluded,
        biometricImageSaved: biometricImageSaved,
        biometricCapturedAt: biometricCapturedAt,
        biometricProvider: biometricProvider,
        biometricTemplateType: biometricTemplateType,
        identityValidationRequired: identityValidationRequired,
        identificationDocumentId: identificationDocumentId.trim(),
        ineFront: ineFront,
        ineBack: ineBack,
        selfieBiometric: selfieBiometric,
      );
      _validateRegisteredClientResponse(
        response,
        expectedEmail: email.trim().toLowerCase(),
        expectedDocumentNumber: documentNumber.trim(),
        expectsIdentityValidation: identityValidationRequired,
        expectsBiometricSelfie: selfieBiometric != null,
      );

      final token = _resolveToken(response);
      if (token != null) _api.setToken(token);
      _storeSessionPayload(response, requireEffectiveRole: true);
      if (token != null) await _sessionStorage.writeToken(token);
      bootstrapState = SessionBootstrapState.authenticated;
      await _pushNotifications.syncAuthenticatedDevice();
      return true;
    } on ApiException catch (error) {
      if (!kReleaseMode) {
        debugPrint(
          '[AUTH registerClient] api error status=${error.statusCode} message=${error.message} payloadKeys=${error.payload?.keys.toList()}',
        );
      }
      errorMessage = _apiErrorMessage(error);
      return false;
    } catch (error, stackTrace) {
      if (!kReleaseMode) {
        debugPrint('[AUTH registerClient] unexpected error=$error');
        debugPrint('$stackTrace');
      }
      errorMessage = 'No fue posible crear la cuenta.';
      return false;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> registerCrew({
    required String name,
    required String email,
    required String phone,
    required String password,
    required String passwordConfirmation,
    String base = '',
    String baseAirportCode = '',
    String birthDate = '',
    String nationality = '',
    String licenseNumber = '',
    String licenseType = 'Licencia de sobrecargo',
    String licenseCategory = '',
    String licenseIssueDate = '',
    String licenseExpiration = '',
    String licenseStatus = '',
    String issuingCountry = '',
    String scanRaw = '',
    String scanStatus = '',
    File? documentFront,
  }) async {
    isLoading = true;
    errorMessage = null;
    notifyListeners();

    try {
      final response = await _api.registerCrew(
        name: name.trim(),
        email: email.trim().toLowerCase(),
        phone: phone.trim(),
        password: password,
        passwordConfirmation: passwordConfirmation,
        base: base.trim(),
        baseAirportCode: baseAirportCode.trim().toUpperCase(),
        birthDate: birthDate.trim(),
        nationality: nationality.trim(),
        licenseNumber: licenseNumber.trim(),
        licenseType: licenseType.trim(),
        licenseCategory: licenseCategory.trim(),
        documentIssueDate: licenseIssueDate.trim(),
        licenseExpiration: licenseExpiration.trim(),
        documentStatus: licenseStatus.trim(),
        issuingCountry: issuingCountry.trim(),
        ineScanRaw: scanRaw.trim(),
        ineScanStatus: scanStatus.trim(),
        documentFront: documentFront,
      );

      final token = _resolveToken(response);
      if (token != null) _api.setToken(token);
      _storeSessionPayload(response, requireEffectiveRole: true);
      if (token != null) await _sessionStorage.writeToken(token);
      bootstrapState = SessionBootstrapState.authenticated;
      return true;
    } on ApiException catch (error) {
      errorMessage = _apiErrorMessage(error);
      return false;
    } catch (_) {
      errorMessage = 'No fue posible crear la cuenta de sobrecargo.';
      return false;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    if (_api.hasToken) {
      try {
        await _api.logout(deviceUuid: await _pushNotifications.deviceUuid());
      } catch (_) {
        await _pushNotifications.revokeAuthenticatedDevice();
      }
    }

    await _clearLocalSession(revokePushDevice: false);
    bootstrapState = SessionBootstrapState.signedOut;
    errorMessage = null;
    notifyListeners();
  }

  Future<void> bootstrapSession({bool force = false}) async {
    if (_bootstrapStarted && !force) return;
    _bootstrapStarted = true;
    bootstrapState = SessionBootstrapState.checking;
    errorMessage = null;
    _authDiagnostic('bootstrap start force=$force hasToken=${_api.hasToken}');
    notifyListeners();

    final token = await _sessionStorage.readToken();
    if (token == null || token.trim().isEmpty) {
      _authDiagnostic('bootstrap no_persisted_token');
      // There is no credential to erase. Calling Keychain.delete for a missing
      // item can leave the native secure-storage channel pending on iOS and
      // keep AuthGateScreen in its initial loading state forever.
      _clearSessionInMemory();
      bootstrapState = SessionBootstrapState.signedOut;
      notifyListeners();
      return;
    }

    _api.setToken(token);
    try {
      final response = await _api.me();
      _storeSessionPayload(response, requireEffectiveRole: true);
      bootstrapState = SessionBootstrapState.authenticated;
      _authDiagnostic('bootstrap authenticated role=$role');
      await _pushNotifications.syncAuthenticatedDevice();
    } on ApiException catch (error) {
      _authDiagnostic(
        'bootstrap api_error status=${error.statusCode ?? 0} message=${error.message}',
      );
      if (error.statusCode == 401) {
        await _expireSession();
        bootstrapState = SessionBootstrapState.signedOut;
        errorMessage = 'Tu sesión venció. Inicia sesión nuevamente.';
      } else if (error.statusCode == 403) {
        bootstrapState = SessionBootstrapState.denied;
        errorMessage = 'No tienes permiso para acceder a esta aplicación.';
      } else if (error.message.contains('rol')) {
        await _clearLocalSession();
        bootstrapState = SessionBootstrapState.denied;
        errorMessage = error.message;
      } else {
        bootstrapState = SessionBootstrapState.offline;
        errorMessage = error.message;
      }
    } catch (_) {
      bootstrapState = SessionBootstrapState.offline;
      errorMessage = 'No fue posible validar la sesión. Revisa tu conexión.';
      _authDiagnostic('bootstrap unexpected_offline');
    }
    notifyListeners();
  }

  Future<void> _expireSession() {
    final activeExpiration = _expirationInFlight;
    if (activeExpiration != null) return activeExpiration;
    if (!_api.hasToken) return Future<void>.value();

    late final Future<void> expiration;
    expiration = _performSessionExpiration().whenComplete(() {
      if (identical(_expirationInFlight, expiration)) {
        _expirationInFlight = null;
      }
    });
    _expirationInFlight = expiration;
    return expiration;
  }

  Future<void> _performSessionExpiration() async {
    _authDiagnostic('expire_session unauthorized_handler');
    await _pushNotifications.revokeAuthenticatedDevice();
    await _clearLocalSession(revokePushDevice: false);
    bootstrapState = SessionBootstrapState.signedOut;
    errorMessage = 'Tu sesión ha expirado.';
    notifyListeners();
  }

  Future<void> _clearLocalSession({bool revokePushDevice = true}) async {
    _authDiagnostic('clear_local_session');
    if (revokePushDevice && _api.hasToken) {
      await _pushNotifications.revokeAuthenticatedDevice();
    }
    await _pushNotifications.clearLocalToken();
    _clearSessionInMemory();
    await _sessionStorage.deleteToken();
    await SessionCleanupRegistry.clearAll();
  }

  void _clearSessionInMemory() {
    _api.setToken(null);
    _user = null;
    _accessData = null;
    _loginContext = null;
    _userPayload = null;
    role = AppUserRole.unknown;
  }

  String? _sessionUserId(Map<String, dynamic> response) {
    final data = _asMap(response['data']) ?? const {};
    final user = _asMap(response['user'] ?? data['user'] ?? data['account']);
    final id = user?['id']?.toString().trim();
    return id == null || id.isEmpty ? null : id;
  }

  Future<void> _endPreviousDeviceSession() async {
    try {
      await _api.logout(deviceUuid: await _pushNotifications.deviceUuid());
    } catch (_) {
      await _pushNotifications.revokeAuthenticatedDevice();
    }
    await _pushNotifications.clearLocalToken();
  }

  Future<void> loadUserRole() async {
    if (!_api.hasToken) {
      role = AppUserRole.unknown;
      notifyListeners();
      return;
    }

    isLoading = true;
    errorMessage = null;
    notifyListeners();

    try {
      final response = await _api.me();
      _storeSessionPayload(response, requireEffectiveRole: true);
    } on ApiException catch (error) {
      _authDiagnostic(
        'loadUserRole api_error status=${error.statusCode ?? 0} message=${error.message}',
      );
      errorMessage = error.message;
    } finally {
      isLoading = false;
      notifyListeners();
    }
  }

  void syncAccessState(Map<String, dynamic>? source) {
    _accessData = syncCommercialAccessPayload(_accessData, source);
    notifyListeners();
  }

  void consumeTrialQuote() {
    _accessData = consumeTrialQuoteLocally(_accessData);
    notifyListeners();
  }

  Future<void> refreshCommercialAccessStatus() async {
    if (!_api.hasToken) return;

    try {
      _authDiagnostic('refreshCommercialAccessStatus start');
      final response = await _api.getClientAccessStatus();
      syncAccessState(response);
      _authDiagnostic('refreshCommercialAccessStatus success');
    } catch (error) {
      _authDiagnostic(
        'refreshCommercialAccessStatus ignored_error type=${error.runtimeType}',
      );
      // El flujo cliente debe seguir mostrando el ultimo snapshot si el backend no responde.
    }
  }

  void _authDiagnostic(String message) {
    if (AppEnvironment.current.allowsDiagnosticLogs) {
      debugPrint('[AUTH session] $message');
    }
  }

  Future<String> resendEmailVerification() async {
    final response = await _api.resendEmailVerification();
    return response['message']?.toString() ??
        'Enviamos un nuevo enlace de verificación.';
  }

  void _storeSessionPayload(
    Map<String, dynamic> response, {
    required bool requireEffectiveRole,
  }) {
    final data = _asMap(response['data']) ?? const {};
    final rawUser = response['user'] ?? data['user'] ?? data['account'];
    if (rawUser is! Map) {
      throw const ApiException('La respuesta no incluyo datos de usuario.');
    }

    final userJson = Map<String, dynamic>.from(rawUser);
    final loginContext = _asMap(
      response['login_context'] ??
          data['login_context'] ??
          data['loginContext'],
    );
    final effectiveRole = loginContext?['effective_role'];
    if (requireEffectiveRole && effectiveRole == null) {
      throw const ApiException(
        'La respuesta no incluyó el rol efectivo del usuario.',
      );
    }
    final resolvedRole = _roleFromDynamic(effectiveRole);
    if (resolvedRole == AppUserRole.unknown) {
      throw const ApiException('El rol de la cuenta no es compatible.');
    }

    final token = _resolveToken(response);
    if (token != null) _api.setToken(token);
    _userPayload = userJson;
    _accessData = _asMap(response['access'] ?? data['access']);
    _loginContext = loginContext;
    _user = BackendUser.fromJson(userJson);
    role = resolvedRole;
  }

  AppUserRole _roleFromDynamic(dynamic raw) {
    final value = raw?.toString().toLowerCase().trim();

    switch (value) {
      case 'admin':
      case 'administrator':
        return AppUserRole.admin;
      case 'operator':
      case 'operador':
      case 'provider':
      case 'proveedor':
        return AppUserRole.operator;
      case 'crew':
      case 'sobrecargo':
      case 'flight_attendant':
      case 'flight-attendant':
      case 'tripulacion':
      case 'cabin_crew':
      case 'cabin-crew':
        return AppUserRole.crew;
      case 'client':
      case 'cliente':
      case 'customer':
      case 'user':
        return AppUserRole.client;
      default:
        return AppUserRole.unknown;
    }
  }

  Map<String, dynamic>? _asMap(dynamic value) {
    if (value is Map) {
      return Map<String, dynamic>.from(value);
    }
    return null;
  }

  String? _resolveToken(Map<String, dynamic> response) {
    final data = _asMap(response['data']) ?? const {};
    return response['token']?.toString() ??
        response['access_token']?.toString() ??
        response['plainTextToken']?.toString() ??
        data['token']?.toString() ??
        data['access_token']?.toString() ??
        data['plainTextToken']?.toString();
  }

  String _apiErrorMessage(ApiException error) {
    final rawErrors = error.payload?['errors'];
    if (rawErrors is! Map) return error.message;

    final details = <String>[];
    for (final entry in rawErrors.entries) {
      final messages = entry.value;
      if (messages is List) {
        details.addAll(
          messages.where((item) => item != null).map((item) {
            final field = entry.key == 'email' ? 'Correo' : entry.key;
            return '$field: $item';
          }),
        );
      }
    }

    return details.isEmpty
        ? error.message
        : '${error.message}\n${details.join('\n')}';
  }

  void _validateRegisteredClientResponse(
    Map<String, dynamic> response, {
    required String expectedEmail,
    required String expectedDocumentNumber,
    required bool expectsIdentityValidation,
    required bool expectsBiometricSelfie,
  }) {
    final data = _asMap(response['data']) ?? const {};
    final rawUser = response['user'] ?? data['user'] ?? data['account'];
    if (rawUser is! Map) {
      throw const ApiException(
        'El backend no devolvio el usuario registrado para confirmar el alta.',
      );
    }

    final user = Map<String, dynamic>.from(rawUser);
    final profile = _asMap(user['profile']) ?? const {};
    final responseEmail = user['email']?.toString().trim().toLowerCase() ?? '';
    if (responseEmail.isEmpty || responseEmail != expectedEmail) {
      throw const ApiException(
        'El backend respondio con un correo distinto al registrado.',
      );
    }

    if (expectedDocumentNumber.isNotEmpty) {
      final responseDocumentNumber =
          profile['document_number']?.toString().trim() ?? '';
      if (responseDocumentNumber.isEmpty ||
          responseDocumentNumber != expectedDocumentNumber) {
        throw const ApiException(
          'El backend no confirmo el numero de documento guardado en el perfil.',
        );
      }
    }

    if (expectsIdentityValidation) {
      final identityStatus =
          _firstNonEmptyString([
            user['identity_verification_status'],
            user['identity_status'],
            profile['identity_verification_status'],
            profile['identity_status'],
            data['identity_verification_status'],
            data['identity_status'],
          ]).toLowerCase();
      final identityValidationRequired =
          _isTruthy(profile['identity_validation_required']) ||
          _isTruthy(profile['requires_identity_validation']) ||
          _isTruthy(user['identity_validation_required']) ||
          _isTruthy(user['requires_identity_validation']) ||
          _isTruthy(data['identity_validation_required']) ||
          _isTruthy(data['requires_identity_validation']) ||
          _isTruthy(user['identity_verified']) ||
          _isTruthy(profile['identity_verified']) ||
          _isTruthy(data['identity_verified']) ||
          _isActiveIdentityStatus(identityStatus);
      if (!identityValidationRequired) {
        throw const ApiException(
          'El backend no confirmo que la validacion de identidad quedo activa.',
        );
      }
    }

    if (expectsBiometricSelfie) {
      final status =
          user['identity_verification_status']
              ?.toString()
              .trim()
              .toLowerCase() ??
          '';
      final imageSaved =
          user['biometric_image_saved'] == true ||
          user['biometric_image_saved']?.toString() == '1';
      final selfiePath =
          user['biometric_selfie_path']?.toString().trim() ??
          user['biometric_selfie_url']?.toString().trim() ??
          '';

      if (!const {
        'pending',
        'review_required',
        'approved',
        'rejected',
      }.contains(status)) {
        throw const ApiException(
          'El backend no devolvio un estado de identidad reconocido.',
        );
      }
      if (!imageSaved) {
        throw const ApiException(
          'El backend no confirmo que la selfie biometrica quedo guardada.',
        );
      }
      if (selfiePath.isEmpty) {
        throw const ApiException(
          'El backend no devolvio la referencia de la selfie biometrica guardada.',
        );
      }
    }
  }

  bool _isTruthy(dynamic value) {
    if (value == null) return false;
    if (value is bool) return value;
    if (value is num) return value != 0;

    final normalized = value.toString().trim().toLowerCase();
    return normalized == '1' ||
        normalized == 'true' ||
        normalized == 'yes' ||
        normalized == 'si' ||
        normalized == 'activo' ||
        normalized == 'active' ||
        normalized == 'enabled';
  }

  String _firstNonEmptyString(List<dynamic> values) {
    for (final value in values) {
      final normalized = value?.toString().trim() ?? '';
      if (normalized.isNotEmpty) return normalized;
    }
    return '';
  }

  bool _isActiveIdentityStatus(String value) {
    if (value.isEmpty) return false;
    switch (value) {
      case 'pending':
      case 'pendiente':
      case 'processing':
      case 'in_review':
      case 'review':
      case 'approved':
      case 'aprobada':
      case 'aprobado':
      case 'verified':
      case 'verificada':
      case 'verificado':
      case 'rejected':
      case 'rechazada':
      case 'rechazado':
      case 'failed':
      case 'fallida':
      case 'fallido':
      case 'active':
      case 'activo':
        return true;
      default:
        return false;
    }
  }
}
