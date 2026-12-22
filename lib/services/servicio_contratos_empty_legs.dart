import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../core/cliente_api.dart';
import '../models/empty_legs/empty_leg_contract.dart';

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
}
