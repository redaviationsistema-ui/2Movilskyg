import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../core/cliente_api.dart';
import '../models/empty_legs/empty_leg_contract.dart';

class EmptyLegSignatureStart {
  const EmptyLegSignatureStart({
    this.uri,
    this.waitingForRepresentative = false,
  });
  final Uri? uri;
  final bool waitingForRepresentative;
}

class EmptyLegContractService {
  EmptyLegContractService({ApiClient? api}) : _api = api ?? ApiClient.instance;

  final ApiClient _api;
  static const _bookings = '/client/empty-leg-bookings';

  Future<EmptyLegContractState> state(int bookingId) async {
    if (bookingId < 1) throw const FormatException('Reservación inválida');
    final response = await _api.get(
      '$_bookings/$bookingId/contract',
      authenticated: true,
    );
    final result = EmptyLegContractState.fromResponse(response);
    if (result.bookingId != bookingId) {
      throw const FormatException(
        'La respuesta contractual no corresponde a esta reservación',
      );
    }
    return result;
  }

  Future<Map<String, dynamic>> currentTerms(int bookingId) async {
    if (bookingId < 1) throw const FormatException('Reservación inválida');
    final response = await _api.get(
      '$_bookings/$bookingId/terms',
      authenticated: true,
    );
    if (response['booking_id'] != bookingId || response['terms'] is! Map) {
      throw const FormatException('No hay términos aprobados disponibles');
    }
    return Map<String, dynamic>.from(response);
  }

  Future<void> acceptTerms(
    int bookingId, {
    required String version,
    required String contentSha256,
  }) async {
    await _api.post(
      '$_bookings/$bookingId/terms/accept',
      authenticated: true,
      headers: {'Idempotency-Key': const Uuid().v4()},
      body: {
        'accepted': true,
        'version': version,
        'content_sha256': contentSha256,
      },
    );
  }

  Future<Map<String, dynamic>?> cancellation(int bookingId) async {
    if (bookingId < 1) throw const FormatException('Reservación inválida');
    try {
      final response = await _api.get(
        '$_bookings/$bookingId/cancellation',
        authenticated: true,
      );
      final value = response['cancellation'];
      return value is Map ? Map<String, dynamic>.from(value) : null;
    } on ApiException catch (failure) {
      if (failure.statusCode == 404) return null;
      rethrow;
    }
  }

  Future<Map<String, dynamic>> requestCancellation(
    int bookingId, {
    required String reason,
    required String idempotencyKey,
  }) async {
    final response = await _api.post(
      '$_bookings/$bookingId/cancellation-requests',
      authenticated: true,
      headers: {'Idempotency-Key': idempotencyKey},
      body: {'reason': reason},
    );
    final value = response['cancellation'];
    if (value is! Map) {
      throw const FormatException('Respuesta de cancelación inválida');
    }
    return Map<String, dynamic>.from(value);
  }

  Future<EmptyLegContractState> generate(
    int bookingId, {
    String? idempotencyKey,
  }) async {
    final response = await _api.post(
      '$_bookings/$bookingId/contract/generate',
      authenticated: true,
      headers: {'Idempotency-Key': idempotencyKey ?? const Uuid().v4()},
    );
    final result = EmptyLegContractState.fromResponse(response);
    if (result.bookingId != bookingId) {
      throw const FormatException(
        'La respuesta contractual no corresponde a esta reservación',
      );
    }
    return result;
  }

  Future<Uint8List> document(int bookingId, {bool signed = false}) {
    if (bookingId < 1) throw const FormatException('Reservación inválida');
    return _api.download(
      '$_bookings/$bookingId/contract/${signed ? 'signed-pdf' : 'pdf'}',
      authenticated: true,
    );
  }

  Future<EmptyLegSignatureStart> startSignature(
    int bookingId, {
    String? idempotencyKey,
  }) async {
    if (bookingId < 1) throw const FormatException('Reservación inválida');
    final response = await _api.post(
      '$_bookings/$bookingId/contract/signature',
      authenticated: true,
      headers: {'Idempotency-Key': idempotencyKey ?? const Uuid().v4()},
    );
    final signature = response['signature'];
    if (signature is Map && signature['waiting_for_representative'] == true) {
      return const EmptyLegSignatureStart(waitingForRepresentative: true);
    }
    final rawUrl = signature is Map ? signature['signing_url'] : null;
    final uri = rawUrl is String ? Uri.tryParse(rawUrl) : null;
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw const FormatException(
        'Laravel no devolvió una URL de firma segura',
      );
    }
    return EmptyLegSignatureStart(uri: uri);
  }
}
