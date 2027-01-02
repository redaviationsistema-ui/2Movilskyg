import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:path/path.dart' as path;
import 'package:uuid/uuid.dart';

import 'config/app_environment.dart';
import 'idempotency_key.dart';
import '../models/flight_brief.dart';
import '../models/client_operation_tracking.dart';

const _emptyLegLocalTrace = bool.fromEnvironment('EMPTY_LEG_LOCAL_TRACE');
const _emptyLegLocalRunId = String.fromEnvironment('EMPTY_LEG_LOCAL_RUN_ID');

class BackendUser {
  final String id;
  final String name;
  final String email;
  final String role;
  final String companyName;
  final String phone;

  const BackendUser({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.companyName,
    required this.phone,
  });

  factory BackendUser.fromJson(Map<String, dynamic> json) {
    return BackendUser(
      id: json['id'].toString(),
      name: json['name']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      role: json['role']?.toString() ?? 'client',
      companyName: json['company_name']?.toString() ?? '',
      phone:
          json['phone']?.toString() ??
          (json['profile'] is Map
              ? (json['profile']['phone']?.toString() ?? '')
              : ''),
    );
  }
}

class ApiClient {
  ApiClient._({String? baseUrl, http.Client? httpClient})
    : _baseUrl = _resolveBaseUrl(baseUrl),
      _httpClient = httpClient ?? http.Client();

  ApiClient.forTesting({
    required String baseUrl,
    required http.Client httpClient,
  }) : _baseUrl = _resolveBaseUrl(baseUrl),
       _httpClient = httpClient;

  static final ApiClient instance = ApiClient._();
  static const Duration _requestTimeout = Duration(seconds: 35);
  static const Duration _multipartTimeout = Duration(seconds: 60);

  String? _token;
  final String _baseUrl;
  final http.Client _httpClient;
  Future<void> Function()? _unauthorizedHandler;

  bool get hasToken => _token != null && _token!.isNotEmpty;

  String get baseUrl => _baseUrl;

  String get backendOrigin {
    final uri = Uri.tryParse(baseUrl);
    if (uri == null || uri.scheme.isEmpty || uri.host.isEmpty) return '';
    return uri.origin;
  }

  void setToken(String? token) {
    final normalized = token?.trim() ?? '';
    _token = normalized.isEmpty ? null : normalized;
  }

  void setUnauthorizedHandler(Future<void> Function()? handler) {
    _unauthorizedHandler = handler;
  }

  static String _resolveBaseUrl(String? explicit) {
    final value = (explicit ?? AppEnvironment.current.apiBaseUrl).trim();
    final uri = Uri.tryParse(value);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw StateError('API_BASE_URL no es una URL valida.');
    }
    final localHttpAllowed =
        const bool.fromEnvironment('ALLOW_HTTP_API') &&
        uri.scheme == 'http' &&
        const {'127.0.0.1', '::1', 'localhost'}.contains(uri.host);
    if (uri.scheme != 'https' && !localHttpAllowed) {
      throw StateError('API_BASE_URL debe utilizar HTTPS.');
    }
    return value.replaceAll(RegExp(r'/+$'), '');
  }

  Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) {
    return post(
      '/auth/login',
      body: {'email': email, 'password': password},
      expireSessionOnUnauthorized: false,
    );
  }

  Future<Map<String, dynamic>> forgotPassword(String email) => post(
    '/auth/forgot-password',
    body: {'email': email.trim().toLowerCase()},
  );

  Future<Map<String, dynamic>> resetPassword({
    required String email,
    required String token,
    required String password,
  }) => post(
    '/auth/reset-password',
    body: {
      'email': email.trim().toLowerCase(),
      'token': token,
      'password': password,
      'password_confirmation': password,
    },
  );

  Future<Map<String, dynamic>> resendEmailVerification() =>
      post('/auth/verify-email');

  Future<Map<String, dynamic>> registerClient({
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
  }) {
    final normalizedBaseAirport = _normalizeAirportCodeCandidate(base);
    return postMultipartFirstAvailable(
      const ['/auth/register'],
      fields: {
        'name': name,
        'full_name': fullName,
        'last_name': lastName,
        'email': email,
        'phone': phone,
        'password': password,
        'password_confirmation': passwordConfirmation,
        'role': 'client',
        'birth_date': birthDate,
        'nationality': nationality,
        'base': base,
        'city': base,
        'base_airport': normalizedBaseAirport,
        'client_type': clientType,
        'company_name': companyName,
        'tax_id': taxId,
        'document_type': documentType,
        'document_issuing_country': documentIssuingCountry,
        'issuing_country': documentIssuingCountry,
        'document_number': documentNumber,
        'identity_validation_required': identityValidationRequired ? '1' : '0',
        'identification_document_id': identificationDocumentId,
        'ine_curp': ineCurp,
        'ine_cic': ineCic,
        'ine_ocr': ineOcr,
        'ine_scan_raw': _limitTextPayload(ineScanRaw, 12000),
        'ine_scan_status': ineScanStatus,
        'identity_verification_status': identityVerificationStatus,
        'identity_verification_message': identityVerificationMessage,
        'biometric_version': 'v1',
        'faces_count': facesCount.toString(),
        'face_confidence': faceConfidence?.toString() ?? '',
        'quality_brightness': qualityBrightness?.toString() ?? '',
        'quality_sharpness': qualitySharpness?.toString() ?? '',
        'pose_yaw': poseYaw?.toString() ?? '',
        'pose_pitch': posePitch?.toString() ?? '',
        'pose_roll': poseRoll?.toString() ?? '',
        'face_occluded': faceOccluded == null ? '' : (faceOccluded ? '1' : '0'),
      },
      files: {
        if (ineFront != null) 'ine_front': ineFront,
        if (ineBack != null) 'ine_back': ineBack,
        if (selfieBiometric != null) 'selfie_biometric': selfieBiometric,
      },
    );
  }

  Future<Map<String, dynamic>> storeRegistrationIdentification({
    required File file,
    required String fullName,
    required String phone,
    required String birthDate,
    required String documentNumber,
    required String nationality,
    required String curp,
    required String documentType,
    String documentIssuingCountry = '',
    String documentName = 'Identificación oficial',
    String documentCategory = 'user_identification',
    String documentSlot = 'official_identification',
    bool requiresIdentityValidation = true,
    String replaceDocumentId = '',
  }) {
    return postMultipartFirstAvailable(
      const ['/auth/registration/identification'],
      fields: {
        'document_name': documentName,
        'document_type': documentType,
        'document_category': documentCategory,
        'document_slot': documentSlot,
        'full_name': fullName,
        'phone': phone,
        'birth_date': birthDate,
        'document_number': documentNumber,
        'nationality': nationality,
        'curp': curp,
        'document_issuing_country': documentIssuingCountry,
        'requires_identity_validation': requiresIdentityValidation ? '1' : '0',
        'replace_document_id': replaceDocumentId,
      },
      files: {'file': file},
    );
  }

  Future<Map<String, dynamic>> registerCrew({
    required String name,
    required String email,
    required String phone,
    required String password,
    required String passwordConfirmation,
    String base = '',
    String baseAirportCode = '',
    String birthDate = '',
    String nationality = '',
    String documentIssueDate = '',
    String documentStatus = '',
    String licenseType = 'Licencia de sobrecargo',
    String licenseCategory = '',
    String issuingCountry = '',
    String ineScanRaw = '',
    String ineScanStatus = '',
    String licenseNumber = '',
    String licenseExpiration = '',
    File? documentFront,
  }) {
    return postMultipartFirstAvailable(
      const ['/crew/register'],
      fields: {
        'name': name,
        'email': email,
        'phone': phone,
        'password': password,
        'password_confirmation': passwordConfirmation,
        'role': 'sobrecargo',
        'base': base,
        'base_airport': baseAirportCode.isEmpty ? base : baseAirportCode,
        'birth_date': birthDate,
        'nationality': nationality,
        'document_type': 'Licencia de sobrecargo',
        'document_number': licenseNumber,
        'document_issue_date': documentIssueDate,
        'document_expiration': licenseExpiration,
        'document_status': documentStatus,
        'identity_validation_required': '1',
        'ine_scan_raw': _limitTextPayload(ineScanRaw, 4000),
        'ine_scan_status': ineScanStatus,
        'license_type': licenseType,
        'license_number': licenseNumber,
        'license_category': licenseCategory,
        'license_birth_date': birthDate,
        'license_nationality': nationality,
        'license_issue_date': documentIssueDate,
        'license_expiration_date': licenseExpiration,
        'license_issuing_country': issuingCountry,
        'license_document_status': documentStatus,
      },
      files: {if (documentFront != null) 'license_file': documentFront},
    );
  }

  Future<Map<String, dynamic>> scanRegistrationDocument({
    required File document,
    String documentType = 'auto',
    String mergeMode = 'safe_overwrite',
  }) {
    return postMultipart(
      '/auth/ocr/scan-document',
      fields: {'document_type': documentType, 'merge_mode': mergeMode},
      files: {'documento': document},
    );
  }

  Future<Map<String, dynamic>> validateBiometricSelfie(File selfie) {
    return postMultipart(
      '/public/biometric/detect-face',
      fields: const {},
      files: {'selfie': selfie},
    );
  }

  Future<Map<String, dynamic>> me() {
    return get('/auth/me', authenticated: true);
  }

  Future<void> logout({String? deviceUuid}) async {
    await post(
      '/auth/logout',
      authenticated: true,
      body: {
        if (deviceUuid != null && deviceUuid.trim().isNotEmpty)
          'device_uuid': deviceUuid.trim(),
      },
    );
  }

  Future<void> registerDevice({
    required String deviceUuid,
    required String platform,
    String? pushToken,
    String? appVersion,
  }) async {
    await post(
      '/auth/devices',
      authenticated: true,
      body: {
        'device_uuid': deviceUuid,
        'platform': platform,
        'push_token': pushToken,
        'app_version': appVersion,
      },
    );
  }

  Future<Map<String, dynamic>> validateDebugPushPayload(String deviceUuid) {
    return post(
      '/cliente/debug/push/validate',
      authenticated: true,
      body: {'device_uuid': deviceUuid},
    );
  }

  Future<Map<String, dynamic>> sendDebugRemotePush(String deviceUuid) {
    return post(
      '/cliente/debug/push/remote-test',
      authenticated: true,
      body: {'device_uuid': deviceUuid},
    );
  }

  Future<void> revokeDevice(String deviceUuid) async {
    await delete(
      '/auth/devices/${Uri.encodeComponent(deviceUuid)}',
      authenticated: true,
    );
  }

  Future<List<Map<String, dynamic>>> getAirports() async {
    final data = await get('/public/airports');
    return _asListOfMaps(data['airports']);
  }

  Future<List<Map<String, dynamic>>> getAircraftPreview() async {
    final data = await get('/public/aircraft-preview');
    return _asListOfMaps(data['aircraft']);
  }

  Future<Map<String, dynamic>> getClientDashboard() {
    return getFirstAvailable(
      const ['/cliente/dashboard', '/client/dashboard'],
      authenticated: true,
      expireSessionOnUnauthorized: false,
    );
  }

  Future<List<Map<String, dynamic>>> getReservations() async {
    final data = await getFirstAvailable(
      const ['/cliente/reservas', '/client/reservations'],
      authenticated: true,
      expireSessionOnUnauthorized: false,
    );
    return _listFromPayload(data, const [
      'reservations',
      'reservas',
      'bookings',
      'flight_requests',
      'requests',
      'solicitudes',
      'items',
      'data',
    ]);
  }

  Future<Map<String, dynamic>> getAuthorizedClientReservation(
    String reservationId,
  ) {
    final normalizedId = reservationId.trim();
    if (normalizedId.isEmpty) {
      throw const ApiException('La notificacion no contiene reservation_id.');
    }
    return getFirstAvailable([
      '/cliente/reservas/$normalizedId',
      '/client/reservations/$normalizedId',
    ], authenticated: true);
  }

  Future<List<Map<String, dynamic>>> getClientFlightRequests() async {
    ApiException? lastError;

    for (final path in const ['/client/flight-requests']) {
      try {
        final data = await get(
          path,
          authenticated: true,
          expireSessionOnUnauthorized: false,
        );
        return _listFromPayload(data, const [
          'flight_requests',
          'requests',
          'solicitudes',
          'items',
          'data',
        ]);
      } on ApiException catch (error) {
        if (!_shouldTryAlternative(error, null)) rethrow;
        lastError = error;
      }
    }

    if (lastError != null) {
      return const [];
    }

    return const [];
  }

  Future<Map<String, dynamic>> getClientFlightRequest(
    String flightRequestId,
  ) async {
    final normalizedId = flightRequestId.trim();
    if (!RegExp(r'^\d+$').hasMatch(normalizedId) ||
        int.tryParse(normalizedId) == null ||
        int.parse(normalizedId) < 1) {
      throw const ApiException(
        'No fue posible identificar la solicitud Chárter.',
      );
    }

    final payload = await get(
      '/client/flight-requests/$normalizedId',
      authenticated: true,
    );
    final request = payload['flight_request'];
    if (request is Map) {
      return Map<String, dynamic>.from(request);
    }
    throw const ApiException('No fue posible cargar la solicitud Chárter.');
  }

  Future<FlightBrief> getFlightBrief(String flightRequestId) async {
    final normalizedFlightRequestId = flightRequestId.trim();
    if (normalizedFlightRequestId.isEmpty) {
      throw const ApiException(
        'No existe flight_request para consultar el Flight Brief.',
      );
    }

    final payload = await get(
      '/client/flight-requests/$normalizedFlightRequestId/flight-brief',
      authenticated: true,
    );
    return FlightBrief.fromJson(payload);
  }

  Future<ClientOperationTracking> getOperationTracking(
    String operationId,
  ) async {
    final normalizedOperationId = operationId.trim();
    if (normalizedOperationId.isEmpty) {
      throw const ApiException(
        'No existe operación para consultar el seguimiento.',
      );
    }

    final payload = await get(
      '/client/operations/$normalizedOperationId/tracking',
      authenticated: true,
    );
    return ClientOperationTracking.fromJson(payload);
  }

  Future<List<Map<String, dynamic>>> getClientAircraft({
    String? origin,
    int? passengers,
    DateTime? departure,
  }) async {
    try {
      final data = await get(
        '/client/aircraft',
        authenticated: true,
        expireSessionOnUnauthorized: false,
        query: {
          if (origin != null && origin.trim().isNotEmpty)
            'origin': origin.trim().toUpperCase(),
          if (origin != null && origin.trim().isNotEmpty)
            'base_airport': origin.trim().toUpperCase(),
          if (passengers != null && passengers > 0)
            'passengers': passengers.toString(),
          if (departure != null)
            'departure_datetime': departure.toIso8601String(),
        },
      );

      return _asListOfMaps(data['aircraft']);
    } on ApiException {
      return getAircraftPreview();
    }
  }

  Future<Map<String, dynamic>> previewClientQuotes({
    required String origin,
    required String destination,
    required DateTime departure,
    required int passengers,
    required String tripType,
    String? tripLabel,
    String? aircraftType,
    List<Map<String, dynamic>> requirements = const [],
    List<Map<String, dynamic>> legs = const [],
    String? flightPackage,
    String? priorityType,
    String? preference,
    String? pets,
    String? specialBaggage,
    String? notes,
  }) {
    return post(
      '/client/quotes/preview',
      authenticated: true,
      body: {
        'origin': origin,
        'destination': destination,
        'departure_datetime': departure.toIso8601String(),
        'passengers': passengers,
        'trip_type': tripType,
        'trip_label': tripLabel ?? _tripLabelForType(tripType),
        if (aircraftType != null && aircraftType.trim().isNotEmpty)
          'aircraft_type': aircraftType.trim(),
        if (flightPackage != null && flightPackage.trim().isNotEmpty)
          'flight_package': flightPackage.trim(),
        if (priorityType != null && priorityType.trim().isNotEmpty)
          'priority_type': priorityType.trim(),
        if (preference != null && preference.trim().isNotEmpty)
          'preference': preference.trim(),
        if (pets != null && pets.trim().isNotEmpty) 'pets': pets.trim(),
        if (specialBaggage != null && specialBaggage.trim().isNotEmpty)
          'special_baggage': specialBaggage.trim(),
        if (legs.isNotEmpty) 'legs': legs,
        if (requirements.isNotEmpty) 'requirements': requirements,
        if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      },
    );
  }

  Future<Map<String, dynamic>> previewClientQuotesPayload(
    Map<String, dynamic> payload,
  ) {
    return post('/client/quotes/preview', authenticated: true, body: payload);
  }

  Future<Map<String, dynamic>> createFlightRequest({
    required String origin,
    required String destination,
    required DateTime departure,
    required int passengers,
    required String tripType,
    String? tripLabel,
    String? notes,
    String? aircraftType,
    String? providerId,
    String? aircraftId,
    String? matchId,
    String? matchedOptionId,
    List<Map<String, dynamic>> requirements = const [],
    Map<String, dynamic> extraBody = const {},
  }) {
    return postFirstAvailable(
      const ['/client/flight-requests'],
      authenticated: true,
      body: {
        'origin': origin,
        'base_airport': origin,
        'destination': destination,
        'departure_datetime': departure.toIso8601String(),
        'passengers': passengers,
        'trip_type': tripType,
        'trip_label': tripLabel ?? _tripLabelForType(tripType),
        if (aircraftType != null && aircraftType.trim().isNotEmpty)
          'aircraft_type': aircraftType.trim(),
        if (providerId != null && providerId.isNotEmpty)
          'provider_id': providerId,
        if (aircraftId != null && aircraftId.isNotEmpty)
          'aircraft_id': aircraftId,
        if (matchId != null && matchId.isNotEmpty) 'match_id': matchId,
        if (matchedOptionId != null && matchedOptionId.isNotEmpty)
          'matched_option_id': matchedOptionId,
        if (requirements.isNotEmpty) 'requirements': requirements,
        if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
        ...extraBody,
      },
    );
  }

  Future<Map<String, dynamic>> createFlightRequestPayload(
    Map<String, dynamic> payload, {
    String? idempotencyKey,
  }) {
    return postFirstAvailable(
      const ['/client/flight-requests'],
      authenticated: true,
      body: payload,
      headers:
          idempotencyKey == null || idempotencyKey.trim().isEmpty
              ? null
              : {'Idempotency-Key': idempotencyKey.trim()},
    );
  }

  Future<Map<String, dynamic>> createClientReservation({
    required String flightRequestId,
    String? correlationId,
  }) {
    final normalizedFlightRequestId = flightRequestId.trim();
    if (normalizedFlightRequestId.isEmpty) {
      throw const ApiException(
        'No existe flight_request asociado para crear la reserva.',
      );
    }

    return () async {
      try {
        return await postFirstAvailable(
          const ['/cliente/reservas', '/client/reservations'],
          authenticated: true,
          body: {'flight_request_id': normalizedFlightRequestId},
          headers: {
            'Idempotency-Key': IdempotencyKey.forOperation(
              'create-reservation',
              normalizedFlightRequestId,
            ),
            if (correlationId != null && correlationId.trim().isNotEmpty)
              'X-Correlation-ID': correlationId.trim(),
          },
        );
      } on ApiException catch (error) {
        final status = error.statusCode ?? 0;
        if (status == 404) {
          throw ApiException(
            'No existe flight_request para crear la reserva.',
            statusCode: error.statusCode,
            cause: error,
            payload: error.payload,
          );
        }
        throw ApiException(
          'No fue posible crear reservation. ${error.message}',
          statusCode: error.statusCode,
          cause: error,
          payload: error.payload,
        );
      }
    }();
  }

  Future<String> ensureClientReservation({
    required String flightRequestId,
    String? existingReservationId,
    String? correlationId,
  }) async {
    final normalizedReservationId = existingReservationId?.trim() ?? '';
    if (normalizedReservationId.isNotEmpty) {
      return normalizedReservationId;
    }

    final payload = await createClientReservation(
      flightRequestId: flightRequestId,
      correlationId: correlationId,
    );
    final nestedReservation =
        payload['reservation'] is Map
            ? Map<String, dynamic>.from(payload['reservation'] as Map)
            : const <String, dynamic>{};
    final data =
        payload['data'] is Map
            ? Map<String, dynamic>.from(payload['data'] as Map)
            : const <String, dynamic>{};
    final nestedDataReservation =
        data['reservation'] is Map
            ? Map<String, dynamic>.from(data['reservation'] as Map)
            : const <String, dynamic>{};
    final reservationId =
        _firstTextValue(payload, const [
              'reservation_id',
              'reservationId',
              'booking_id',
              'bookingId',
            ]).isNotEmpty
            ? _firstTextValue(payload, const [
              'reservation_id',
              'reservationId',
              'booking_id',
              'bookingId',
            ])
            : (nestedReservation['id'] ??
                        nestedDataReservation['id'] ??
                        data['reservation_id'] ??
                        payload['id'])
                    ?.toString()
                    .trim() ??
                '';
    if (reservationId.isEmpty) {
      throw const ApiException(
        'No fue posible crear reservation porque el backend no devolvio reservation_id.',
      );
    }
    return reservationId;
  }

  Future<Map<String, dynamic>> signClientContract({
    required String reservationId,
    required Map<String, dynamic> contractPayload,
  }) {
    return postFirstAvailable(
      [
        '/cliente/reservas/$reservationId/contrato/firmar',
        '/client/reservations/$reservationId/contract/sign',
      ],
      authenticated: true,
      body: contractPayload,
    );
  }

  Future<Map<String, dynamic>> sendClientContractForSignature({
    required String reservationId,
    String? flightRequestId,
    required Map<String, dynamic> contractPayload,
    String? correlationId,
  }) {
    final normalizedReservationId = reservationId.trim();
    if (normalizedReservationId.isEmpty) {
      throw const ApiException(
        'No se encontro el identificador de la reservacion Chárter para preparar DocuSign.',
      );
    }
    final normalizedFlightRequestId = flightRequestId?.trim() ?? '';
    final path = '/cliente/reservas/$normalizedReservationId/contrato/docusign';
    final body = {
      if (normalizedFlightRequestId.isNotEmpty)
        'flight_request_id': normalizedFlightRequestId,
      for (final field in [
        'return_url',
        'callback_url',
        'return_path',
        'regenerate',
      ])
        if (contractPayload.containsKey(field)) field: contractPayload[field],
      'reservation_id': normalizedReservationId,
      'booking_id': normalizedReservationId,
    };

    return post(
      path,
      authenticated: true,
      body: body,
      headers: {
        'Idempotency-Key': IdempotencyKey.forOperation(
          'regenerate-contract',
          normalizedReservationId,
        ),
        if (correlationId != null && correlationId.trim().isNotEmpty)
          'X-Correlation-ID': correlationId.trim(),
      },
    );
  }

  Future<Map<String, dynamic>> getClientContractStatus(
    String contractId, {
    Future<void>? abortTrigger,
  }) {
    final normalizedId = contractId.trim();
    if (normalizedId.isEmpty) {
      throw const ApiException(
        'No se encontro el identificador del contrato para consultar estado.',
      );
    }

    return getFirstAvailable(
      [
        '/cliente/contratos/$normalizedId/estado',
        '/client/contracts/$normalizedId/status',
        '/contracts/$normalizedId/status',
      ],
      authenticated: true,
      abortTrigger: abortTrigger,
    );
  }

  Future<Map<String, dynamic>> getClientContract({
    String reservationId = '',
    String flightRequestId = '',
    Future<void>? abortTrigger,
  }) async {
    var normalizedReservationId = reservationId.trim();
    if (normalizedReservationId.isEmpty && flightRequestId.trim().isNotEmpty) {
      final payload = await getFirstAvailable(
        ['/client/flight-requests/${flightRequestId.trim()}'],
        authenticated: true,
        abortTrigger: abortTrigger,
      );
      final flightRequest = payload['flight_request'];
      if (flightRequest is Map) {
        final reservation = flightRequest['reservation'];
        normalizedReservationId =
            reservation is Map
                ? (reservation['id']?.toString().trim() ?? '')
                : (flightRequest['reservation_id']?.toString().trim() ?? '');
      }
    }
    if (normalizedReservationId.isEmpty) {
      throw const ApiException(
        'La solicitud aun no tiene una reserva asociada.',
      );
    }
    return getFirstAvailable(
      [
        '/cliente/reservas/$normalizedReservationId/contrato',
        '/client/reservations/$normalizedReservationId/contract',
      ],
      authenticated: true,
      abortTrigger: abortTrigger,
    );
  }

  Future<Uint8List> downloadClientContractPdf(String reservationId) {
    return downloadFirstAvailable([
      '/cliente/reservas/$reservationId/contrato/pdf',
      '/cliente/reservas/$reservationId/contrato/download',
      '/cliente/reservas/$reservationId/contrato/descargar',
      '/client/reservations/$reservationId/contract/pdf',
      '/client/reservations/$reservationId/contract/download',
    ], authenticated: true);
  }

  Future<Map<String, dynamic>> requestConcierge({
    required String message,
    String? reservationId,
    String? flightRequestId,
    String category = 'general',
  }) {
    return postFirstAvailable(
      const ['/client/concierge/request', '/cliente/concierge/request'],
      authenticated: true,
      body: {
        'message': message.trim(),
        'category': category,
        if (reservationId != null && reservationId.trim().isNotEmpty)
          'reservation_id': reservationId.trim(),
        if (flightRequestId != null && flightRequestId.trim().isNotEmpty)
          'flight_request_id': flightRequestId.trim(),
      },
    );
  }

  Future<Map<String, dynamic>> createClientPaymentIntent({
    required String flightRequestId,
    required Map<String, dynamic> paymentPayload,
  }) {
    final body = {
      'flight_request_id': flightRequestId,
      'booking_id': flightRequestId,
      ...paymentPayload,
    };

    return postFirstAvailable(
      const [
        '/cliente/stripe/payment-intent',
        '/client/stripe/payment-intent',
        '/stripe/payment-intent',
      ],
      authenticated: true,
      body: body,
    );
  }

  Future<Map<String, dynamic>> createClientCheckout({
    required String flightRequestId,
    required Map<String, dynamic> paymentPayload,
    String successUrl = '',
    String cancelUrl = '',
    String returnUrl = '',
  }) {
    final body = {
      'flight_request_id': flightRequestId,
      'booking_id': flightRequestId,
      if (successUrl.trim().isNotEmpty) 'success_url': successUrl.trim(),
      if (cancelUrl.trim().isNotEmpty) 'cancel_url': cancelUrl.trim(),
      if (returnUrl.trim().isNotEmpty) 'return_url': returnUrl.trim(),
      ...paymentPayload,
    };
    final checkoutScope = [
      paymentPayload['reservation_id']?.toString().trim() ?? '',
      flightRequestId.trim(),
      paymentPayload['contact_email']?.toString().trim().toLowerCase() ?? '',
      paymentPayload['payment_method']?.toString().trim().toLowerCase() ?? '',
      successUrl.trim(),
      cancelUrl.trim(),
      returnUrl.trim(),
    ].join('|');

    // Checkout is a financial write. The canonical endpoint is stable and must
    // not be retried through aliases after a 4xx/5xx financial response.
    return post(
      '/cliente/stripe/checkout/create',
      authenticated: true,
      body: body,
      headers: {
        'Idempotency-Key': IdempotencyKey.forOperationWithScope(
          'create-checkout',
          paymentPayload['reservation_id']?.toString().trim().isNotEmpty == true
              ? paymentPayload['reservation_id'].toString()
              : flightRequestId,
          scope: checkoutScope,
        ),
      },
    );
  }

  Future<Map<String, dynamic>> getClientPaymentAuthorization({
    required String reservationId,
    String flightRequestId = '',
  }) async {
    final normalizedReservationId = reservationId.trim();
    if (normalizedReservationId.isEmpty) {
      throw const ApiException(
        'No existe una reservacion para validar el pago.',
      );
    }
    try {
      return await getFirstAvailable(
        [
          '/cliente/reservas/$normalizedReservationId/payment-authorization',
          '/cliente/reservas/$normalizedReservationId/autorizacion-pago',
        ],
        authenticated: true,
        query: {
          'reservation_id': normalizedReservationId,
          if (flightRequestId.trim().isNotEmpty)
            'flight_request_id': flightRequestId.trim(),
        },
        fallbackStatusCodes: const {404, 405},
      );
    } on ApiException catch (error) {
      // A 409 can still carry authoritative terminal payment data (for
      // example, a completed TEST simulation that disables another checkout).
      // Preserve that payload for the UI; callers still inspect `authorized`.
      if (error.statusCode == 409 && error.payload != null) {
        return error.payload!;
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> getClientCharterFinancialSummary({
    required String reservationId,
  }) {
    final id = reservationId.trim();
    if (id.isEmpty) {
      throw const ApiException(
        'No existe reservación para consultar sus pagos.',
      );
    }
    return get('/cliente/reservas/$id/financial-summary', authenticated: true);
  }

  Future<Map<String, dynamic>> getClientCheckoutSuccess({
    String? sessionId,
    String? reservationId,
    String? flightRequestId,
  }) {
    final query = <String, String>{
      if (sessionId != null && sessionId.trim().isNotEmpty)
        'session_id': sessionId.trim(),
      if (sessionId != null && sessionId.trim().isNotEmpty)
        'checkout_session_id': sessionId.trim(),
      if (sessionId != null && sessionId.trim().isNotEmpty)
        'stripe_checkout_session_id': sessionId.trim(),
      if (reservationId != null && reservationId.trim().isNotEmpty)
        'reservation_id': reservationId.trim(),
      if (reservationId != null && reservationId.trim().isNotEmpty)
        'booking_id': reservationId.trim(),
      if (flightRequestId != null && flightRequestId.trim().isNotEmpty)
        'flight_request_id': flightRequestId.trim(),
      if (flightRequestId != null && flightRequestId.trim().isNotEmpty)
        'request_id': flightRequestId.trim(),
    };

    return getFirstAvailable(
      const [
        '/cliente/stripe/checkout/success',
        '/client/stripe/checkout/success',
        '/stripe/checkout/success',
      ],
      authenticated: true,
      query: query,
      fallbackStatusCodes: const {404, 405},
    );
  }

  Future<Map<String, dynamic>> cancelClientCheckout({String? sessionId}) {
    final query = <String, String>{
      if (sessionId != null && sessionId.trim().isNotEmpty)
        'session_id': sessionId.trim(),
    };

    return getFirstAvailable(
      const [
        '/cliente/stripe/checkout/cancel',
        '/client/stripe/checkout/cancel',
        '/stripe/checkout/cancel',
      ],
      authenticated: true,
      query: query,
    );
  }

  Future<Map<String, dynamic>> createClientWireIntent({
    required String flightRequestId,
    required Map<String, dynamic> paymentPayload,
  }) {
    final body = {
      'flight_request_id': flightRequestId,
      'booking_id': flightRequestId,
      ...paymentPayload,
    };

    return postFirstAvailable(
      const [
        '/cliente/stripe/wire-intent',
        '/client/stripe/wire-intent',
        '/stripe/wire-intent',
      ],
      authenticated: true,
      body: body,
    );
  }

  Future<Map<String, dynamic>> confirmClientPaymentIntent({
    required String flightRequestId,
    required Map<String, dynamic> paymentPayload,
  }) {
    final body = {
      'flight_request_id': flightRequestId,
      'booking_id': flightRequestId,
      ...paymentPayload,
    };

    return postFirstAvailable(
      const [
        '/cliente/stripe/payment-intent/confirm',
        '/client/stripe/payment-intent/confirm',
        '/stripe/payment-intent/confirm',
      ],
      authenticated: true,
      body: body,
      headers: {
        'Idempotency-Key': IdempotencyKey.forOperation(
          'confirm-payment',
          paymentPayload['reservation_id']?.toString().trim().isNotEmpty == true
              ? paymentPayload['reservation_id'].toString()
              : flightRequestId,
        ),
      },
    );
  }

  Future<Map<String, dynamic>> confirmClientPayment({
    required String reservationId,
    required Map<String, dynamic> paymentPayload,
  }) {
    return postFirstAvailable(
      [
        '/cliente/reservas/$reservationId/pago/confirmar',
        '/cliente/reservas/$reservationId/payment/confirm',
        '/client/reservations/$reservationId/payment/confirm',
        '/client/reservations/$reservationId/payments/confirm',
        '/cliente/solicitudes/$reservationId/pago/confirmar',
        '/cliente/solicitudes/$reservationId/payment/confirm',
        '/client/flight-requests/$reservationId/payment/confirm',
        '/client/flight-requests/$reservationId/payments/confirm',
      ],
      authenticated: true,
      body: paymentPayload,
      headers: {
        'Idempotency-Key': IdempotencyKey.forOperation(
          'confirm-payment',
          reservationId,
        ),
      },
    );
  }

  Future<Map<String, dynamic>> createClientAccessCheckout({
    required Map<String, dynamic> paymentPayload,
    String successUrl = '',
    String cancelUrl = '',
    String returnUrl = '',
  }) {
    return postFirstAvailable(
      const ['/client/access-payment/create', '/cliente/access-payment/create'],
      authenticated: true,
      body: {
        if (successUrl.trim().isNotEmpty) 'success_url': successUrl.trim(),
        if (cancelUrl.trim().isNotEmpty) 'cancel_url': cancelUrl.trim(),
        if (returnUrl.trim().isNotEmpty) 'return_url': returnUrl.trim(),
        ...paymentPayload,
      },
    );
  }

  Future<Map<String, dynamic>> getClientAccessPaymentSuccess({
    String? sessionId,
    String? contactEmail,
  }) {
    final query = <String, String>{
      if (sessionId != null && sessionId.trim().isNotEmpty) ...{
        'session_id': sessionId.trim(),
        'checkout_session_id': sessionId.trim(),
        'checkoutSessionId': sessionId.trim(),
        'sessionId': sessionId.trim(),
        'stripe_session_id': sessionId.trim(),
      },
      if (contactEmail != null && contactEmail.trim().isNotEmpty) ...{
        'contact_email': contactEmail.trim(),
        'email': contactEmail.trim(),
        'customer_email': contactEmail.trim(),
      },
    };

    return getFirstAvailable(
      const [
        '/client/access-payment/success',
        '/cliente/access-payment/success',
        '/access-payment/success',
        '/stripe/access-payment/success',
      ],
      authenticated: true,
      query: query,
    );
  }

  Future<Map<String, dynamic>> cancelClientAccessPayment({String? sessionId}) {
    final query = <String, String>{
      if (sessionId != null && sessionId.trim().isNotEmpty)
        'session_id': sessionId.trim(),
    };

    return getFirstAvailable(
      const ['/client/access-payment/cancel', '/cliente/access-payment/cancel'],
      authenticated: true,
      query: query,
    );
  }

  Future<Map<String, dynamic>> getClientAccessStatus() {
    return getFirstAvailable(const [
      '/client/access-status',
      '/cliente/access-status',
    ], authenticated: true);
  }

  Future<Map<String, dynamic>> getCrewPortal() {
    return getFirstAvailable(const [
      '/crew/portal',
      '/sobrecargo/portal',
      '/crew/dashboard',
      '/sobrecargo/dashboard',
    ], authenticated: true);
  }

  Future<Map<String, dynamic>> getCrewDashboard() {
    return getFirstAvailable(const [
      '/sobrecargo/dashboard',
      '/crew/dashboard',
      '/crew/portal',
    ], authenticated: true);
  }

  Future<Map<String, dynamic>> getCrewAssignments() {
    return getFirstAvailable(const [
      '/sobrecargo/assignments',
      '/crew/assignments',
      '/sobrecargo/operations',
      '/crew/operations',
    ], authenticated: true);
  }

  Future<Map<String, dynamic>> getCrewProfile() {
    return getFirstAvailable(const [
      '/sobrecargo/profile',
      '/crew/profile',
    ], authenticated: true);
  }

  Future<Map<String, dynamic>> getCrewDocuments() {
    return getFirstAvailable(const [
      '/sobrecargo/documents',
      '/crew/documents',
    ], authenticated: true);
  }

  Future<Map<String, dynamic>> getCrewIncidents({String? operationId}) {
    return getFirstAvailable(
      const [
        '/crew-operation-incidents',
        '/sobrecargo/incidents',
        '/sobrecargo/incidencias',
      ],
      authenticated: true,
      query: {
        if (operationId != null && operationId.trim().isNotEmpty)
          'crew_operation_id': operationId.trim(),
      },
    );
  }

  Future<Map<String, dynamic>> respondCrewAssignment({
    required String operationId,
    required String status,
    String reason = '',
  }) async {
    final payload = _crewAssignmentResponsePayload(status, reason);
    final paths = [
      '/sobrecargo/operations/$operationId/respond',
      '/sobrecargo/assignments/$operationId/respond',
      '/sobrecargo/operations/$operationId/assignment-response',
      '/crew/assignments/$operationId/respond',
      '/sobrecargo/asignaciones/$operationId/responder',
      '/admin/crew-assignments/$operationId/respond',
    ];
    ApiException? lastError;

    for (final path in paths) {
      try {
        final response = await _send(
          baseUrl,
          path,
          method: 'POST',
          authenticated: true,
          body: payload,
        );
        return _decode(response, baseUrl);
      } on ApiException catch (error) {
        if (!_shouldTryAlternative(error, null)) rethrow;
        lastError = error;
      } catch (_) {
        rethrow;
      }
    }

    throw lastError ??
        const ApiException('No fue posible completar la solicitud.');
  }

  Future<Map<String, dynamic>> updateCrewOperationStep({
    required String assignmentId,
    required String step,
    String note = '',
  }) async {
    final normalizedNote = note.trim();
    final base = '/sobrecargo/operations/$assignmentId';
    if (step == 'checkin') {
      return post(
        '$base/checkin',
        authenticated: true,
        body: {
          'fit_to_operate': true,
          if (normalizedNote.isNotEmpty) 'note': normalizedNote,
        },
      );
    }
    if (step == 'cabin_ready') {
      return post(
        '$base/cabin-ready',
        authenticated: true,
        body: {if (normalizedNote.isNotEmpty) 'note': normalizedNote},
      );
    }
    if (step == 'passengers_ready') {
      return post(
        '$base/passengers-ready',
        authenticated: true,
        body: {if (normalizedNote.isNotEmpty) 'note': normalizedNote},
      );
    }
    final target = switch (step) {
      'service_started' => 'in_flight',
      'service_finalized' => 'landed',
      _ => step,
    };
    return post(
      '$base/transition',
      authenticated: true,
      body: {
        'status': target,
        if (normalizedNote.isNotEmpty) 'notes': normalizedNote,
      },
    );
  }

  Future<Map<String, dynamic>> getCrewOperationWorkflow(String operationId) {
    return get(
      '/sobrecargo/operations/$operationId/workflow',
      authenticated: true,
    );
  }

  Future<Map<String, dynamic>> updateCrewChecklistItem({
    required String operationId,
    required String checklistType,
    required String itemId,
    required String status,
    String notes = '',
  }) {
    return put(
      '/sobrecargo/operations/$operationId/checklists/$checklistType/items/$itemId',
      authenticated: true,
      body: {'status': status, 'notes': notes.trim()},
    );
  }

  Future<Map<String, dynamic>> uploadCrewChecklistEvidence({
    required String operationId,
    required String checklistType,
    required String itemId,
    required File file,
  }) async {
    // Inspect bytes: changing the extension does not convert HEIC into JPEG.
    final bytes = await file.readAsBytes();
    final jpeg =
        bytes.length >= 3 &&
        bytes[0] == 255 &&
        bytes[1] == 216 &&
        bytes[2] == 255;
    final png =
        bytes.length >= 8 &&
        bytes.take(8).join(',') == '137,80,78,71,13,10,26,10';
    final webp =
        bytes.length >= 12 &&
        String.fromCharCodes(bytes.take(4)) == 'RIFF' &&
        String.fromCharCodes(bytes.skip(8).take(4)) == 'WEBP';
    if (!jpeg && !png && !webp) {
      throw ApiException(
        'Formato incompatible. Selecciona una foto JPEG o PNG; convierte HEIC/HEIF a JPEG antes de subir.',
      );
    }
    if (bytes.length > 10 * 1024 * 1024) {
      throw ApiException('La fotografía debe pesar como máximo 10 MB.');
    }
    if (operationId.isEmpty ||
        itemId.isEmpty ||
        !['preflight', 'postflight', 'preparation'].contains(checklistType)) {
      throw ApiException(
        'No se encontró el identificador real de la evidencia.',
      );
    }
    final extension =
        jpeg
            ? 'jpg'
            : png
            ? 'png'
            : 'webp';
    final request =
        http.MultipartRequest(
            'POST',
            _uri(
              baseUrl,
              '/sobrecargo/operations/$operationId/checklists/$checklistType/items/$itemId/evidence',
              null,
            ),
          )
          ..headers.addAll(_multipartHeaders(authenticated: true))
          ..files.add(
            http.MultipartFile.fromBytes(
              'file',
              bytes,
              filename:
                  '${path.basenameWithoutExtension(file.path)}.$extension',
              contentType: MediaType('image', jpeg ? 'jpeg' : extension),
            ),
          );
    late http.Response response;
    try {
      final streamed = await _httpClient
          .send(request)
          .timeout(_multipartTimeout);
      response = await http.Response.fromStream(
        streamed,
      ).timeout(_multipartTimeout);
    } on TimeoutException catch (error) {
      throw ApiException(
        'La carga de la evidencia excedió el tiempo de espera. Intenta nuevamente.',
        cause: error,
      );
    } on SocketException catch (error) {
      throw ApiException(
        'No fue posible conectar para subir la evidencia. Revisa tu conexión.',
        cause: error,
      );
    } on http.ClientException catch (error) {
      throw ApiException(
        'Se interrumpió la carga de la evidencia. Intenta nuevamente.',
        cause: error,
      );
    }
    late Map<String, dynamic> decoded;
    try {
      decoded = _decode(response, baseUrl);
    } on ApiException catch (error) {
      throw ApiException(
        'No fue posible subir la evidencia. Intenta nuevamente.',
        statusCode: error.statusCode,
        cause: error,
      );
    }
    if (response.statusCode != 201) {
      throw ApiException(
        'El servidor no confirmó el registro de la evidencia (HTTP ${response.statusCode}).',
      );
    }
    return decoded;
  }

  Future<Map<String, dynamic>> submitCrewFinalReport({
    required String operationId,
    required Map<String, dynamic> report,
  }) {
    return post(
      '/sobrecargo/operations/$operationId/report',
      authenticated: true,
      body: report,
    );
  }

  Future<Map<String, dynamic>> createCrewAvailabilityBlock({
    required DateTime startsAt,
    required DateTime endsAt,
    required String reason,
  }) {
    return saveCrewAvailabilityDay(
      date: startsAt,
      statusKey: 'BLOQUEO_SOLICITADO',
      comment: reason,
    );
  }

  Future<Map<String, dynamic>> getCrewAvailability({
    required DateTime from,
    required DateTime to,
  }) {
    return get(
      '/sobrecargo/availability',
      authenticated: true,
      query: {'from': _apiDate(from), 'to': _apiDate(to)},
    );
  }

  Future<Map<String, dynamic>> getCrewAvailabilityStatuses() {
    return get('/sobrecargo/availability/statuses', authenticated: true);
  }

  Future<Map<String, dynamic>> saveCrewAvailabilityDay({
    required DateTime date,
    required String statusKey,
    String comment = '',
    String base = '',
    String coverage = '',
  }) {
    final normalizedStatus = statusKey.trim().toUpperCase();
    final normalizedComment = comment.trim();
    final statusLabel = _humanizeAvailabilityStatus(normalizedStatus);
    return post(
      '/sobrecargo/availability',
      authenticated: true,
      body: {
        'fecha': _apiDate(date),
        'date': _apiDate(date),
        'from': _apiDate(date),
        'to': _apiDate(date),
        'fecha_inicio': _apiDate(date),
        'fecha_fin': _apiDate(date),
        'status_key': normalizedStatus,
        'clave': normalizedStatus,
        'status': statusLabel,
        'state': statusLabel,
        'motivo': normalizedComment,
        'comentario': normalizedComment,
        'comment': normalizedComment,
        'notes': normalizedComment,
        if (base.trim().isNotEmpty) 'base': base.trim(),
        if (coverage.trim().isNotEmpty) 'coverage': coverage.trim(),
      },
    );
  }

  String _humanizeAvailabilityStatus(String statusKey) {
    switch (statusKey.trim().toUpperCase()) {
      case 'DISPONIBLE':
        return 'Disponible';
      case 'NO_DISPONIBLE':
        return 'No disponible';
      case 'DESCANSO':
        return 'Descanso';
      case 'EN_OPERACION':
        return 'En operacion';
      case 'BLOQUEO_SOLICITADO':
        return 'Bloqueo solicitado';
      case 'BLOQUEO_APROBADO':
        return 'Bloqueo aprobado';
      case 'BLOQUEO_RECHAZADO':
        return 'Bloqueo rechazado';
      case 'POR_CONFIRMAR':
        return 'Por confirmar';
      default:
        return statusKey.trim();
    }
  }

  Future<Map<String, dynamic>> deleteCrewAvailability(String availabilityId) {
    return delete(
      '/sobrecargo/availability/$availabilityId',
      authenticated: true,
    );
  }

  Future<Map<String, dynamic>> createCrewIncident({
    required String operationId,
    required String crewId,
    required String description,
    String category = 'otro',
    String priority = 'media',
    String phase = 'Pre-vuelo',
    File? evidence,
  }) {
    return postMultipartFirstAvailable(
      const ['/crew-operation-incidents'],
      authenticated: true,
      fields: {
        'crew_operation_id': operationId,
        'crew_id': crewId,
        'category': category,
        'priority': priority,
        'phase': phase,
        'description': description,
      },
      files: {if (evidence != null) 'files[]': evidence},
    );
  }

  String _tripLabelForType(String tripType) {
    switch (tripType) {
      case 'round_trip':
        return 'Redondo';
      case 'multi_leg':
        return 'Multi-destino';
      default:
        return 'Ida';
    }
  }

  String _limitTextPayload(String value, int maxLength) {
    final normalized = value.trim();
    if (normalized.isEmpty) return '';
    return normalized.length > maxLength
        ? normalized.substring(0, maxLength)
        : normalized;
  }

  String _apiDate(DateTime value) {
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    return '${value.year}-$month-$day';
  }

  Map<String, dynamic> _crewAssignmentResponsePayload(
    String status,
    String reason,
  ) {
    final normalized = status.trim();
    final lower = normalized.toLowerCase();
    final response =
        lower == 'accepted' || lower == 'aceptado' || lower == 'confirmado'
            ? 'Confirmado'
            : lower == 'rejected' || lower == 'declined' || lower == 'rechazado'
            ? 'Rechazado'
            : lower == 'review_requested' ||
                lower == 'requested_changes' ||
                lower == 'solicitar revision'
            ? 'Solicitar revision'
            : normalized;
    final crewStatus = switch (response) {
      'Confirmado' => 'crew_confirmed',
      'Rechazado' => 'crew_declined',
      'Solicitar revision' => 'crew_change_requested',
      _ => '',
    };
    final trimmedReason = reason.trim();

    return {
      'response': response,
      'status': crewStatus.isEmpty ? response : crewStatus,
      'crew_status': crewStatus,
      if (response == 'Rechazado') 'reject_reason': 'other',
      if (trimmedReason.isNotEmpty) 'comment': trimmedReason,
      if (trimmedReason.isNotEmpty) 'reject_reason': trimmedReason,
      if (trimmedReason.isNotEmpty) 'comment': trimmedReason,
    };
  }

  Future<Map<String, dynamic>> getFirstAvailable(
    List<String> paths, {
    bool authenticated = false,
    Map<String, String>? query,
    Set<int>? fallbackStatusCodes,
    bool expireSessionOnUnauthorized = true,
    Future<void>? abortTrigger,
  }) async {
    ApiException? lastError;

    for (final path in paths) {
      try {
        return await get(
          path,
          authenticated: authenticated,
          query: query,
          expireSessionOnUnauthorized: expireSessionOnUnauthorized,
          abortTrigger: abortTrigger,
        );
      } on ApiException catch (error) {
        if (!_shouldTryAlternative(error, fallbackStatusCodes)) rethrow;
        lastError = error;
      }
    }

    throw lastError ??
        const ApiException('No fue posible completar la solicitud.');
  }

  Future<Map<String, dynamic>> postFirstAvailable(
    List<String> paths, {
    Map<String, dynamic>? body,
    bool authenticated = false,
    Map<String, String>? headers,
  }) async {
    ApiException? lastError;

    for (final path in paths) {
      try {
        return await post(
          path,
          body: body,
          authenticated: authenticated,
          headers: headers,
        );
      } on ApiException catch (error) {
        if (!_shouldTryAlternative(error, null)) rethrow;
        lastError = error;
      }
    }

    throw lastError ??
        const ApiException('No fue posible completar la solicitud.');
  }

  Future<Map<String, dynamic>> writeFirstAvailable(
    List<String> paths, {
    Map<String, dynamic>? body,
    bool authenticated = false,
    Map<String, String>? headers,
  }) async {
    ApiException? lastError;

    for (final path in paths) {
      for (final method in const ['POST', 'PATCH', 'PUT']) {
        try {
          return await _request(
            path,
            method: method,
            authenticated: authenticated,
            body: body,
            headers: headers,
          );
        } on ApiException catch (error) {
          if (!_shouldTryAlternative(error, null)) rethrow;
          lastError = error;
        }
      }
    }

    throw lastError ??
        const ApiException('No fue posible completar la solicitud.');
  }

  Future<Map<String, dynamic>> postMultipartFirstAvailable(
    List<String> paths, {
    required Map<String, String> fields,
    Map<String, File> files = const {},
    bool authenticated = false,
  }) async {
    ApiException? lastError;

    for (final path in paths) {
      try {
        return await postMultipart(
          path,
          fields: fields,
          files: files,
          authenticated: authenticated,
        );
      } on ApiException catch (error) {
        if (!_shouldTryAlternative(error, null)) rethrow;
        lastError = error;
      }
    }

    throw lastError ??
        const ApiException('No fue posible completar la solicitud.');
  }

  Future<Uint8List> downloadFirstAvailable(
    List<String> paths, {
    bool authenticated = false,
    Map<String, String>? query,
  }) async {
    ApiException? lastError;

    for (final path in paths) {
      try {
        return await download(path, authenticated: authenticated, query: query);
      } on ApiException catch (error) {
        if (!_shouldTryAlternative(error, null)) rethrow;
        lastError = error;
      }
    }

    throw lastError ??
        const ApiException('No fue posible descargar el documento.');
  }

  Future<Uint8List> download(
    String path, {
    bool authenticated = false,
    Map<String, String>? query,
  }) async {
    final response = await _send(
      baseUrl,
      path,
      method: 'GET',
      authenticated: authenticated,
      query: query,
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      Map<String, dynamic> decoded = const {};
      try {
        decoded =
            response.body.isEmpty
                ? const {}
                : (jsonDecode(response.body) as Map<String, dynamic>);
      } catch (_) {
        decoded = {
          'raw_body': response.body,
          'content_type': response.headers['content-type'],
        };
      }
      if (response.statusCode == 401 && _unauthorizedHandler != null) {
        unawaited(_unauthorizedHandler!.call());
      }
      throw ApiException(
        ApiErrorMapper.messageFor(response.statusCode, decoded),
        statusCode: response.statusCode,
        payload: decoded,
      );
    }

    return response.bodyBytes;
  }

  Future<Map<String, dynamic>> get(
    String path, {
    bool authenticated = false,
    Map<String, String>? query,
    bool expireSessionOnUnauthorized = true,
    Future<void>? abortTrigger,
  }) async {
    return _request(
      path,
      method: 'GET',
      authenticated: authenticated,
      query: query,
      expireSessionOnUnauthorized: expireSessionOnUnauthorized,
      abortTrigger: abortTrigger,
    );
  }

  Future<Map<String, dynamic>> post(
    String path, {
    Map<String, dynamic>? body,
    bool authenticated = false,
    Map<String, String>? headers,
    bool expireSessionOnUnauthorized = true,
  }) async {
    return _request(
      path,
      method: 'POST',
      authenticated: authenticated,
      body: body,
      headers: headers,
      expireSessionOnUnauthorized: expireSessionOnUnauthorized,
    );
  }

  Future<Map<String, dynamic>> postWithoutBody(
    String path, {
    bool authenticated = false,
    Map<String, String>? headers,
  }) async => _request(
    path,
    method: 'POST',
    authenticated: authenticated,
    headers: headers,
    omitBody: true,
  );

  Future<Map<String, dynamic>> delete(
    String path, {
    bool authenticated = false,
  }) async {
    return _request(path, method: 'DELETE', authenticated: authenticated);
  }

  Future<Map<String, dynamic>> patch(
    String path, {
    Map<String, dynamic>? body,
    bool authenticated = false,
  }) async {
    return _request(
      path,
      method: 'PATCH',
      authenticated: authenticated,
      body: body,
    );
  }

  Future<Map<String, dynamic>> put(
    String path, {
    Map<String, dynamic>? body,
    bool authenticated = false,
  }) async {
    return _request(
      path,
      method: 'PUT',
      authenticated: authenticated,
      body: body,
    );
  }

  Future<Map<String, dynamic>> postMultipart(
    String path, {
    required Map<String, String> fields,
    Map<String, File> files = const {},
    bool authenticated = false,
  }) async {
    final uri = _uri(baseUrl, path, null);
    final request =
        http.MultipartRequest('POST', uri)
          ..headers.addAll(_multipartHeaders(authenticated: authenticated))
          ..fields.addAll(fields);

    for (final entry in files.entries) {
      request.files.add(await _buildMultipartFile(entry.key, entry.value));
    }

    if (AppEnvironment.current.allowsDiagnosticLogs) {
      debugPrint(
        '[API multipart] path=$path fields=${fields.keys.toList()} fileFields=${files.keys.toList()}',
      );
    }
    http.StreamedResponse streamedResponse;
    try {
      streamedResponse = await _httpClient
          .send(request)
          .timeout(_multipartTimeout);
    } on TimeoutException catch (error) {
      throw ApiException(
        'La carga de archivos excedio el tiempo de espera. Verifica tu conexion e intenta de nuevo.',
        cause: error,
      );
    } on SocketException catch (error) {
      throw ApiException(
        'No fue posible conectar con el servidor para subir archivos.',
        cause: error,
      );
    } on HttpException catch (error) {
      throw ApiException(
        'La carga de archivos fallo antes de completarse.',
        cause: error,
      );
    }

    http.Response response;
    try {
      response = await http.Response.fromStream(
        streamedResponse,
      ).timeout(_multipartTimeout);
    } on TimeoutException catch (error) {
      throw ApiException(
        'La respuesta del servidor por la carga de archivos tardo demasiado.',
        cause: error,
      );
    }
    return _decode(response, baseUrl);
  }

  Future<http.MultipartFile> _buildMultipartFile(
    String fieldName,
    File file,
  ) async {
    final bytes = await file.readAsBytes();
    final fileName = _normalizedUploadFileName(file);
    final contentType = _contentTypeForFile(fileName);

    if (AppEnvironment.current.allowsDiagnosticLogs) {
      debugPrint(
        '[API multipart] file name=$fileName bytes=${bytes.length} field=$fieldName contentType=${contentType.mimeType}',
      );
    }

    return http.MultipartFile.fromBytes(
      fieldName,
      bytes,
      filename: fileName,
      contentType: contentType,
    );
  }

  String _normalizedUploadFileName(File file) {
    final originalName = path.basename(file.path).trim();
    final extension = path.extension(originalName).toLowerCase();

    if (extension == '.jpg' || extension == '.jpeg') return originalName;

    return '${path.basenameWithoutExtension(originalName)}.jpg';
  }

  MediaType _contentTypeForFile(String fileName) {
    final extension = path.extension(fileName).toLowerCase();
    return switch (extension) {
      '.jpg' || '.jpeg' => MediaType('image', 'jpeg'),
      '.png' => MediaType('image', 'png'),
      '.heic' => MediaType('image', 'heic'),
      '.pdf' => MediaType('application', 'pdf'),
      _ => MediaType('application', 'octet-stream'),
    };
  }

  Future<Map<String, dynamic>> _request(
    String path, {
    required String method,
    required bool authenticated,
    Map<String, dynamic>? body,
    Map<String, String>? query,
    Map<String, String>? headers,
    bool expireSessionOnUnauthorized = true,
    bool omitBody = false,
    Future<void>? abortTrigger,
  }) async {
    final stopwatch = Stopwatch()..start();
    final response = await _send(
      baseUrl,
      path,
      method: method,
      authenticated: authenticated,
      body: body,
      query: query,
      headers: headers,
      omitBody: omitBody,
      abortTrigger: abortTrigger,
    );
    if (AppEnvironment.current.allowsDiagnosticLogs) {
      debugPrint(
        // '[API response] method=$method path=$path status=${response.statusCode} elapsedMs=${stopwatch.elapsedMilliseconds}',
        '',
      );
    }
    return _decode(
      response,
      baseUrl,
      method: method,
      path: path,
      elapsed: stopwatch.elapsed,
      expireSessionOnUnauthorized: expireSessionOnUnauthorized,
    );
  }

  Future<http.Response> _send(
    String candidate,
    String path, {
    required String method,
    required bool authenticated,
    Map<String, dynamic>? body,
    Map<String, String>? query,
    Map<String, String>? headers,
    bool omitBody = false,
    Future<void>? abortTrigger,
  }) async {
    final uri = _uri(candidate, path, query);
    final requestHeaders = {
      ..._headers(authenticated: authenticated),
      ...?headers,
    };
    final traceRequestId =
        _shouldTraceEmptyLegRequest(uri) ? Uuid().v4() : null;
    if (traceRequestId != null) {
      requestHeaders.addAll({
        'X-Empty-Leg-Test-Source': 'flutter',
        'X-Empty-Leg-Test-Run': _emptyLegLocalRunId,
        'X-Empty-Leg-Request-ID': traceRequestId,
      });
    }
    if (_shouldLogQuoteTraffic(path)) {}

    switch (method) {
      case 'POST':
        final response = await _guardHttpRequest(
          () => _httpClient.post(
            uri,
            headers: requestHeaders,
            body: omitBody ? null : jsonEncode(body ?? {}),
          ),
        );
        _logHttpResponse(
          method: method,
          uri: uri,
          response: response,
          requestId: traceRequestId,
        );
        return response;
      case 'PATCH':
        final response = await _guardHttpRequest(
          () => _httpClient.patch(
            uri,
            headers: requestHeaders,
            body: jsonEncode(body ?? {}),
          ),
        );
        _logHttpResponse(
          method: method,
          uri: uri,
          response: response,
          requestId: traceRequestId,
        );
        return response;
      case 'PUT':
        final response = await _guardHttpRequest(
          () => _httpClient.put(
            uri,
            headers: requestHeaders,
            body: jsonEncode(body ?? {}),
          ),
        );
        _logHttpResponse(
          method: method,
          uri: uri,
          response: response,
          requestId: traceRequestId,
        );
        return response;
      case 'DELETE':
        final response = await _guardHttpRequest(
          () => _httpClient.delete(uri, headers: requestHeaders),
        );
        _logHttpResponse(
          method: method,
          uri: uri,
          response: response,
          requestId: traceRequestId,
        );
        return response;
      default:
        final response = await _guardHttpRequest(() async {
          if (abortTrigger == null) {
            return _httpClient.get(uri, headers: requestHeaders);
          }
          final request = http.AbortableRequest(
            'GET',
            uri,
            abortTrigger: abortTrigger,
          )..headers.addAll(requestHeaders);
          final streamed = await _httpClient.send(request);
          return http.Response.fromStream(streamed);
        });
        _logHttpResponse(
          method: method,
          uri: uri,
          response: response,
          requestId: traceRequestId,
        );
        return response;
    }
  }

  Future<http.Response> _guardHttpRequest(
    Future<http.Response> Function() request,
  ) async {
    try {
      return await request().timeout(_requestTimeout);
    } on TimeoutException catch (error) {
      throw ApiException(
        'El servidor tardo demasiado en responder. Intenta de nuevo.',
        cause: error,
      );
    } on SocketException catch (error) {
      throw ApiException(
        'No fue posible conectar con el servidor.',
        cause: error,
      );
    } on http.ClientException catch (error) {
      throw ApiException(
        'No fue posible conectar con el servidor.',
        cause: error,
      );
    } on HttpException catch (error) {
      throw ApiException(
        'La conexion con el servidor se interrumpio.',
        cause: error,
      );
    }
  }

  Uri _uri(String candidateBaseUrl, String path, Map<String, String>? query) {
    final uri = Uri.parse('${_normalizeBaseUrl(candidateBaseUrl)}$path');

    if (query == null || query.isEmpty) {
      return uri;
    }

    return uri.replace(queryParameters: {...uri.queryParameters, ...query});
  }

  String _normalizeBaseUrl(String value) {
    return value.replaceAll(RegExp(r'/+$'), '');
  }

  void _logHttpResponse({
    required String method,
    required Uri uri,
    required http.Response response,
    String? requestId,
  }) {
    if (requestId != null) {
      debugPrint(
        '[Empty Legs local trace] request=$requestId method=$method '
        'path=${uri.path} status=${response.statusCode}',
      );
    }
  }

  bool _shouldTraceEmptyLegRequest(Uri uri) {
    if (!_emptyLegLocalTrace ||
        !kDebugMode ||
        _emptyLegLocalRunId.isEmpty ||
        !const {'127.0.0.1', '::1', 'localhost'}.contains(uri.host)) {
      return false;
    }
    final path = uri.path;
    return path.endsWith('/auth/login') ||
        path.endsWith('/auth/me') ||
        path.contains('/client/empty-legs/') ||
        path.endsWith('/client/empty-legs') ||
        path.contains('/client/empty-leg-bookings');
  }

  bool _shouldLogQuoteTraffic(String path) {
    final normalizedPath = path.trim().toLowerCase();
    return normalizedPath.endsWith('/client/quotes/preview');
  }

  Map<String, String> _headers({required bool authenticated}) {
    return {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (authenticated && hasToken) 'Authorization': 'Bearer $_token',
    };
  }

  Map<String, String> _multipartHeaders({required bool authenticated}) {
    return {
      'Accept': 'application/json',
      if (authenticated && hasToken) 'Authorization': 'Bearer $_token',
    };
  }

  String _normalizeAirportCodeCandidate(String value) {
    final normalized = value.trim().toUpperCase();
    if (!RegExp(r'^[A-Z0-9]{3,4}$').hasMatch(normalized)) {
      return '';
    }
    return normalized;
  }

  bool _shouldTryAlternative(
    ApiException error,
    Set<int>? fallbackStatusCodes,
  ) {
    final status = error.statusCode ?? 0;
    if (fallbackStatusCodes != null) {
      return fallbackStatusCodes.contains(status);
    }
    return status == 0 || status == 404 || status == 405 || status >= 500;
  }

  String _debugPreviewBody(String body, {int max = 600}) {
    final normalized = body.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.length <= max) return normalized;
    return '${normalized.substring(0, max)}...';
  }

  Map<String, dynamic> _decode(
    http.Response response,
    String candidateBaseUrl, {
    String method = 'GET',
    String path = '',
    Duration? elapsed,
    bool expireSessionOnUnauthorized = true,
  }) {
    dynamic decodedRaw;
    try {
      decodedRaw =
          response.body.isEmpty
              ? <String, dynamic>{}
              : jsonDecode(response.body);
    } on FormatException catch (error) {
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiException(
          'El servidor devolvio una respuesta invalida (HTTP ${response.statusCode}).',
          statusCode: response.statusCode,
          cause: error,
          payload: {
            'raw_body': response.body,
            'content_type': response.headers['content-type'],
          },
        );
      }
      throw ApiException(
        'La respuesta del servidor no se pudo interpretar correctamente.',
        statusCode: response.statusCode,
        cause: error,
        payload: {
          'raw_body': response.body,
          'content_type': response.headers['content-type'],
        },
      );
    }

    final Map<String, dynamic> decoded =
        decodedRaw is Map<String, dynamic>
            ? decodedRaw
            : decodedRaw is Map
            ? Map<String, dynamic>.from(decodedRaw)
            : decodedRaw is List
            ? <String, dynamic>{'data': decodedRaw}
            : <String, dynamic>{'data': decodedRaw};

    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (AppEnvironment.current.allowsDiagnosticLogs &&
          !path.startsWith('/client/empty-leg-bookings')) {
        final isCharterDocuSignSigningPath =
            path.endsWith('/contrato/docusign') ||
            path.endsWith('/contract/docusign');
        if (isCharterDocuSignSigningPath) {
          debugPrint(
            '[API error] operation=charter_docusign_sign '
            'status=${response.statusCode} '
            'elapsedMs=${elapsed?.inMilliseconds ?? -1}',
          );
        } else {
          debugPrint(
            '[API error] method=$method path=$path status=${response.statusCode} elapsedMs=${elapsed?.inMilliseconds ?? -1} bodyPreview="${_debugPreviewBody(response.body)}"',
          );
        }
      }
      if (response.statusCode == 401 &&
          expireSessionOnUnauthorized &&
          _unauthorizedHandler != null) {
        unawaited(_unauthorizedHandler!.call());
      }
      throw ApiException(
        ApiErrorMapper.messageFor(response.statusCode, decoded),
        statusCode: response.statusCode,
        payload: decoded,
      );
    }

    if (decoded['success'] == false) {
      throw ApiException(decoded['message']?.toString() ?? 'Solicitud fallida');
    }

    return decoded;
  }

  String _firstTextValue(Map<String, dynamic>? payload, List<String> keys) {
    if (payload == null) return '';
    for (final key in keys) {
      final value = payload[key]?.toString().trim() ?? '';
      if (value.isNotEmpty && value.toLowerCase() != 'null') return value;
    }

    final data = payload['data'];
    if (data is Map) {
      final value = _firstTextValue(Map<String, dynamic>.from(data), keys);
      if (value.isNotEmpty) return value;
    }

    final reservation = payload['reservation'];
    if (reservation is Map) {
      final value = _firstTextValue(
        Map<String, dynamic>.from(reservation),
        keys,
      );
      if (value.isNotEmpty) return value;
    }

    return '';
  }

  List<Map<String, dynamic>> _asListOfMaps(dynamic value) {
    if (value is! List) return [];

    return value
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  List<Map<String, dynamic>> _listFromPayload(
    Map<String, dynamic> payload,
    List<String> keys,
  ) {
    for (final key in keys) {
      final list = _deepListOfMaps(payload[key]);
      if (list.isNotEmpty || payload.containsKey(key)) return list;
    }

    return _deepListOfMaps(payload);
  }

  List<Map<String, dynamic>> _deepListOfMaps(dynamic value) {
    if (value is List) return _asListOfMaps(value);
    if (value is Map) {
      final map = Map<String, dynamic>.from(value);
      for (final key in const [
        'data',
        'items',
        'results',
        'records',
        'reservations',
        'reservas',
        'flight_requests',
        'requests',
      ]) {
        final list = _deepListOfMaps(map[key]);
        if (list.isNotEmpty) return list;
      }
    }
    return const [];
  }
}

class ApiException implements Exception {
  final String message;
  final int? statusCode;
  final Object? cause;
  final Map<String, dynamic>? payload;

  const ApiException(this.message, {this.statusCode, this.cause, this.payload});

  bool get isAircraftAvailabilityConflict {
    if (statusCode != 409) return false;
    final values = [
      payload?['code'],
      payload?['error_code'],
      payload?['error'],
      payload?['message'],
      message,
    ];
    return values.any((value) {
      final normalized = value.toString().toUpperCase();
      return normalized.contains('AIRCRAFT_NOT_AVAILABLE') ||
          normalized.contains('AIRCRAFT_ALREADY_RESERVED');
    });
  }

  bool get isAircraftNotAvailable => isAircraftAvailabilityConflict;

  @override
  String toString() => message;
}

class ApiErrorMapper {
  const ApiErrorMapper._();

  static String messageFor(int statusCode, Map<String, dynamic> payload) {
    switch (statusCode) {
      case 401:
        return 'Tu sesión venció. Inicia sesión nuevamente.';
      case 403:
        return 'No tienes permiso para realizar esta acción.';
      case 404:
        return 'No se encontró la información solicitada.';
      case 409:
        return payload['message']?.toString() ??
            'La información cambió. Actualiza e inténtalo nuevamente.';
      case 422:
        return payload['message']?.toString() ?? 'Revisa los datos capturados.';
      case 429:
        return 'Has realizado demasiados intentos. Espera unos minutos e inténtalo nuevamente.';
      default:
        if (statusCode >= 500) {
          return 'No fue posible completar la operación. Inténtalo nuevamente.';
        }
        return payload['message']?.toString() ?? 'Solicitud fallida.';
    }
  }
}
