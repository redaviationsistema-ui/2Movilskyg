import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import '../core/cliente_api.dart';
import '../models/empty_legs/empty_leg_booking.dart';
import '../models/empty_legs/empty_leg_payment.dart';

class EmptyLegPaymentRuntime {
  const EmptyLegPaymentRuntime({
    required this.enabled,
    required this.publishableKey,
    required this.appEnvironment,
    this.apiHost,
  });

  static const fromBuild = EmptyLegPaymentRuntime(
    enabled: bool.fromEnvironment(
      'EMPTY_LEG_PAYMENTS_ENABLED',
      defaultValue: false,
    ),
    publishableKey: String.fromEnvironment('STRIPE_PUBLISHABLE_KEY'),
    appEnvironment: String.fromEnvironment(
      'APP_ENV',
      defaultValue: kReleaseMode ? 'production' : 'development',
    ),
  );

  final bool enabled;
  final String publishableKey, appEnvironment;
  final String? apiHost;

  bool get allowsTestPayments {
    final host = apiHost?.toLowerCase() ?? '';
    return enabled &&
        appEnvironment.toLowerCase() != 'production' &&
        publishableKey.startsWith('pk_test_') &&
        host != 'uber-aviones.onrender.com';
  }
}

class EmptyLegPaymentCreateResult {
  const EmptyLegPaymentCreateResult({
    required this.payment,
    required this.clientSecret,
  });

  final EmptyLegPaymentAttempt payment;
  final String? clientSecret;
}

abstract interface class EmptyLegPaymentApi {
  String get apiHost;
  Future<EmptyLegPaymentAvailability> availability(int bookingId);
  Future<EmptyLegPaymentCreateResult> createOrRecover({
    required int bookingId,
    required String purpose,
    required String idempotencyKey,
  });
  Future<EmptyLegPaymentCreateResult> recover({
    required int bookingId,
    required String paymentId,
  });
  Future<EmptyLegPaymentHistory> history(int bookingId);
  Future<EmptyLegPaymentAttempt> payment(int bookingId, String paymentId);
  Future<EmptyLegPaymentAttempt> reconcile(int bookingId, String paymentId);
  Future<EmptyLegBooking> booking(int bookingId);
}

class EmptyLegPaymentService implements EmptyLegPaymentApi {
  EmptyLegPaymentService({ApiClient? api}) : _api = api ?? ApiClient.instance;

  final ApiClient _api;
  static const _bookings = '/client/empty-leg-bookings';
  @override
  String get apiHost => Uri.tryParse(_api.baseUrl)?.host ?? '';

  @override
  Future<EmptyLegPaymentAvailability> availability(int bookingId) async {
    final response = await _api.get(
      '$_bookings/$bookingId/payment-availability',
      authenticated: true,
    );
    final data = response['availability'];
    if (data is! Map<String, dynamic> || data['booking_id'] != bookingId) {
      throw const FormatException('La disponibilidad financiera no coincide.');
    }
    return EmptyLegPaymentAvailability.fromJson(data);
  }

  @override
  Future<EmptyLegPaymentCreateResult> createOrRecover({
    required int bookingId,
    required String purpose,
    required String idempotencyKey,
  }) async {
    final response = await _api.post(
      '$_bookings/$bookingId/payment-intents',
      authenticated: true,
      headers: {'Idempotency-Key': idempotencyKey},
      body: {'purpose': purpose},
    );
    final rawPayment = response['payment'];
    if (rawPayment is! Map<String, dynamic>) {
      throw const FormatException('Laravel no devolvió el intento financiero.');
    }
    return EmptyLegPaymentCreateResult(
      payment: EmptyLegPaymentAttempt.fromJson(rawPayment),
      clientSecret:
          response['client_secret'] is String
              ? response['client_secret'] as String
              : null,
    );
  }

  @override
  Future<EmptyLegPaymentCreateResult> recover({
    required int bookingId,
    required String paymentId,
  }) async {
    final response = await _api.postWithoutBody(
      '$_bookings/$bookingId/payments/$paymentId/recover',
      authenticated: true,
    );
    final rawPayment = response['payment'];
    if (rawPayment is! Map<String, dynamic> || rawPayment['id'] != paymentId) {
      throw const FormatException('Laravel no confirmó el intento recuperado.');
    }
    return EmptyLegPaymentCreateResult(
      payment: EmptyLegPaymentAttempt.fromJson(rawPayment),
      clientSecret: response['client_secret'] is String
          ? response['client_secret'] as String
          : null,
    );
  }

  @override
  Future<EmptyLegPaymentHistory> history(int bookingId) async =>
      EmptyLegPaymentHistory.fromJson(
        await _api.get('$_bookings/$bookingId/payments', authenticated: true),
      );

  @override
  Future<EmptyLegPaymentAttempt> payment(
    int bookingId,
    String paymentId,
  ) async {
    final response = await _api.get(
      '$_bookings/$bookingId/payments/$paymentId',
      authenticated: true,
    );
    final value = response['payment'];
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Laravel no devolvió el pago solicitado.');
    }
    return EmptyLegPaymentAttempt.fromJson(value);
  }

  @override
  Future<EmptyLegPaymentAttempt> reconcile(
    int bookingId,
    String paymentId,
  ) async {
    final response = await _api.post(
      '$_bookings/$bookingId/payments/$paymentId/reconcile',
      authenticated: true,
    );
    final value = response['payment'];
    if (value is! Map<String, dynamic>) {
      throw const FormatException(
        'Laravel no devolvió el resultado conciliado.',
      );
    }
    return EmptyLegPaymentAttempt.fromJson(value);
  }

  @override
  Future<EmptyLegBooking> booking(int bookingId) async {
    final response = await _api.get(
      '$_bookings/$bookingId',
      authenticated: true,
    );
    final value = response['booking'];
    if (value is! Map<String, dynamic> || value['id'] != bookingId) {
      throw const FormatException('La reservación financiera no coincide.');
    }
    return EmptyLegBooking.fromJson(value);
  }
}

abstract interface class EmptyLegPaymentJournalStore {
  Future<Map<String, String>?> read(
    String account,
    int bookingId,
    String purpose,
  );
  Future<Map<String, String>> getOrCreate(
    String account,
    int bookingId,
    String purpose,
  );
  Future<void> write(
    String account,
    int bookingId,
    String purpose,
    Map<String, String> value,
  );
  Future<void> remove(String account, int bookingId, String purpose);
}

class EmptyLegPaymentIntentJournal implements EmptyLegPaymentJournalStore {
  EmptyLegPaymentIntentJournal({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  static const _storageKey = 'red_sky_empty_leg_payment_journal_v1';
  static const _ios = IOSOptions(
    accessibility: KeychainAccessibility.first_unlock_this_device,
  );
  final FlutterSecureStorage _storage;

  Future<Map<String, dynamic>> _readAll() async {
    final raw = await _storage.read(key: _storageKey, iOptions: _ios);
    if (raw == null) return {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : {};
    } catch (_) {
      return {};
    }
  }

  String _scope(String account, int bookingId, String purpose) =>
      '$account:$bookingId:$purpose';

  @override
  Future<Map<String, String>?> read(
    String account,
    int bookingId,
    String purpose,
  ) async {
    final value = (await _readAll())[_scope(account, bookingId, purpose)];
    if (value is! Map) return null;
    final key = value['key'];
    final paymentId = value['payment_id'];
    if (key is! String || key.isEmpty) return null;
    return {
      'key': key,
      if (paymentId is String && paymentId.isNotEmpty) 'payment_id': paymentId,
    };
  }

  @override
  Future<Map<String, String>> getOrCreate(
    String account,
    int bookingId,
    String purpose,
  ) async {
    final existing = await read(account, bookingId, purpose);
    if (existing != null) return existing;
    final created = {'key': 'empty-leg-mobile-${const Uuid().v4()}'};
    await write(account, bookingId, purpose, created);
    return created;
  }

  @override
  Future<void> write(
    String account,
    int bookingId,
    String purpose,
    Map<String, String> value,
  ) async {
    final all = await _readAll();
    all[_scope(account, bookingId, purpose)] = value;
    await _storage.write(
      key: _storageKey,
      value: jsonEncode(all),
      iOptions: _ios,
    );
  }

  @override
  Future<void> remove(String account, int bookingId, String purpose) async {
    final all = await _readAll();
    all.remove(_scope(account, bookingId, purpose));
    if (all.isEmpty) {
      await _storage.delete(key: _storageKey, iOptions: _ios);
    } else {
      await _storage.write(
        key: _storageKey,
        value: jsonEncode(all),
        iOptions: _ios,
      );
    }
  }
}
