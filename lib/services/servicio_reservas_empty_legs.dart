import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/cliente_api.dart';
import '../core/config/api_environment_scope.dart';
import '../models/empty_legs/empty_leg_booking.dart';
import '../models/empty_legs/empty_leg_reschedule_proposal.dart';

class EmptyLegBookingService {
  EmptyLegBookingService({ApiClient? api}) : _api = api ?? ApiClient.instance;
  final ApiClient _api;
  static const _path = '/client/empty-leg-bookings';

  Future<int> create(EmptyLegIntent intent) async {
    final response = await _api.post(
      '/client/empty-legs/${intent.legId}/bookings',
      authenticated: true,
      headers: {'Idempotency-Key': intent.key},
      body: {'quantity': intent.quantity},
    );
    final booking = response['booking'];
    final id = booking is Map ? booking['id'] : null;
    if (id is! int || id < 1) {
      throw const FormatException('Identificador inválido en el alta');
    }
    return id;
  }

  Future<EmptyLegBookingDetail> detail(int id) async {
    final result = EmptyLegBookingDetail.fromJson(
      await _api.get('$_path/$id', authenticated: true),
    );
    if (result.booking.id != id) {
      throw const FormatException('Reserva inválida');
    }
    return result;
  }

  Future<EmptyLegBookingPage> list(int page) async =>
      EmptyLegBookingPage.fromJson(
        await _api.get(_path, authenticated: true, query: {'page': '$page'}),
      );

  Future<void> replacePassengers(int id, List<String> names) async {
    await _api.put(
      '$_path/$id/passengers',
      authenticated: true,
      body: {
        'passengers': [
          for (final name in names) {'full_name': name},
        ],
      },
    );
  }

  Future<void> cancel(int id) async {
    await _api.post('$_path/$id/cancel', authenticated: true);
  }

  Future<EmptyLegRescheduleProposalPage> proposals(int bookingId) async =>
      EmptyLegRescheduleProposalPage.fromJson(
        await _api.get(
          '$_path/$bookingId/reschedule-proposals',
          authenticated: true,
        ),
      );

  Future<void> decideProposal(
    int bookingId,
    String uuid, {
    required bool accept,
  }) async {
    if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(uuid)) {
      throw const FormatException('Propuesta inválida');
    }
    await _api.post(
      '$_path/$bookingId/reschedule-proposals/$uuid/${accept ? 'accept' : 'reject'}',
      authenticated: true,
    );
  }
}

class EmptyLegIntent {
  const EmptyLegIntent(
    this.account,
    this.legId,
    this.quantity,
    this.key, {
    this.bookingId,
  });
  final String account, key;
  final int legId, quantity;
  final int? bookingId;

  EmptyLegIntent withBooking(int id) =>
      EmptyLegIntent(account, legId, quantity, key, bookingId: id);

  Map<String, Object?> toJson() => {
    'account': account,
    'leg_id': legId,
    'quantity': quantity,
    'key': key,
    'booking_id': bookingId,
  };

  static EmptyLegIntent fromJson(Map<String, dynamic> json) => EmptyLegIntent(
    json['account'] as String,
    json['leg_id'] as int,
    json['quantity'] as int,
    json['key'] as String,
    bookingId: json['booking_id'] as int?,
  );
}

class EmptyLegIntentStore {
  EmptyLegIntentStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage(),
      _key = ApiEnvironmentScope.storageKey(_legacyKey);

  final FlutterSecureStorage _storage;
  static const _legacyKey = 'red_sky_empty_leg_pending_intent';
  final String _key;
  static const _ios = IOSOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
  );

  Future<EmptyLegIntent?> read() async {
    final value = await _storage.read(key: _key, iOptions: _ios);
    return value == null
        ? null
        : EmptyLegIntent.fromJson(jsonDecode(value) as Map<String, dynamic>);
  }

  Future<void> write(EmptyLegIntent? intent) async {
    if (intent == null) {
      await _storage.delete(key: _key, iOptions: _ios);
    } else {
      await _storage.write(
        key: _key,
        value: jsonEncode(intent.toJson()),
        iOptions: _ios,
      );
    }
  }
}
