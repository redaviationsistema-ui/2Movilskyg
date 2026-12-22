import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:red_sky/core/cliente_api.dart';
import 'package:red_sky/models/empty_legs/empty_leg_booking.dart';
import 'package:red_sky/models/empty_legs/empty_leg_payment.dart';
import 'package:red_sky/providers/proveedor_pagos_empty_legs.dart';
import 'package:red_sky/services/servicio_pagos_empty_legs.dart';

void main() {
  group('EmptyLegPaymentService', () {
    test(
      'uses authorized endpoints and only sends purpose plus idempotency',
      () async {
        final calls = <http.Request>[];
        final client = ApiClient.forTesting(
          baseUrl: 'https://local.test/api/v1',
          httpClient: MockClient((request) async {
            calls.add(request);
            final body =
                request.body.isEmpty
                    ? <String, dynamic>{}
                    : jsonDecode(request.body) as Map<String, dynamic>;
            if (request.url.path.endsWith('/payment-availability')) {
              return _json({'success': true, 'availability': _availability()});
            }
            if (request.url.path.endsWith('/payment-intents')) {
              expect(body, {'purpose': 'deposit'});
              expect(request.headers['idempotency-key'], 'stable-attempt-key');
              return _json({
                'success': true,
                'payment': _attempt(status: 'requires_action'),
                'client_secret': 'pi_test_secret_ephemeral',
              }, status: 201);
            }
            if (request.url.path.endsWith('/payments/payment-uuid/recover')) {
              expect(request.body, isEmpty);
              return _json({
                'success': true,
                'payment': _attempt(status: 'requires_action'),
                'client_secret': 'pi_test_recovered_secret',
              });
            }
            if (request.url.path.endsWith('/reconcile')) {
              return _json({
                'success': true,
                'payment': _attempt(status: 'succeeded'),
                'client_secret': null,
                'server_time': '2026-12-11T18:00:00Z',
              });
            }
            if (request.url.path.endsWith('/payments')) {
              return _json({
                'success': true,
                'payments': [_attempt(status: 'succeeded')],
                'server_time': '2026-12-11T18:00:00Z',
              });
            }
            if (request.url.path.endsWith('/payments/payment-uuid')) {
              return _json({
                'success': true,
                'payment': _attempt(status: 'succeeded'),
              });
            }
            if (request.url.path.endsWith('/empty-leg-bookings/42')) {
              return _json({
                'success': true,
                'booking': _booking(status: 'confirmed'),
              });
            }
            return _json({'message': 'Unexpected endpoint'}, status: 500);
          }),
        )..setToken('session-token');
        final service = EmptyLegPaymentService(api: client);

        final availability = await service.availability(42);
        expect(availability.actions.keys, {'deposit', 'full'});
        expect(availability.actions['deposit']?.amountMinor, 245000);
        final created = await service.createOrRecover(
          bookingId: 42,
          purpose: 'deposit',
          idempotencyKey: 'stable-attempt-key',
        );
        expect(created.clientSecret, 'pi_test_secret_ephemeral');
        expect(created.payment.status, 'requires_action');
        final recovered = await service.recover(
          bookingId: 42,
          paymentId: 'payment-uuid',
        );
        expect(recovered.payment.id, 'payment-uuid');
        expect(recovered.clientSecret, 'pi_test_recovered_secret');
        expect((await service.payment(42, 'payment-uuid')).status, 'succeeded');
        expect((await service.history(42)).payments, hasLength(1));
        expect(
          (await service.reconcile(42, 'payment-uuid')).status,
          'succeeded',
        );
        expect(
          (await service.booking(42)).status,
          EmptyLegBookingStatus.confirmed,
        );
        expect(calls, hasLength(7));
        expect(
          calls.every(
            (request) =>
                request.headers['authorization'] == 'Bearer session-token',
          ),
          isTrue,
        );
      },
    );

    test('parses unknown status conservatively and financial refunds', () {
      final attempt = EmptyLegPaymentAttempt.fromJson({
        ..._attempt(status: 'future_state'),
        'refunds': [
          {
            'id': 'refund-uuid',
            'status': 'pending',
            'amount_minor': 120000,
            'currency': 'MXN',
            'reason': 'late_payment',
          },
        ],
      });
      expect(attempt.isActive, isTrue);
      expect(attempt.status, 'future_state');
      expect(attempt.refunds.single.status, 'pending');
    });

    test('accepts Laravel empty actions encoded as a JSON list', () {
      final unavailable = EmptyLegPaymentAvailability.fromJson({
        ..._availability(),
        'actions': [],
        'payments_available': false,
      });
      expect(unavailable.actions, isEmpty);
      expect(unavailable.paymentsAvailable, isFalse);
    });

    test(
      'parses Laravel action amounts without an allowed property and validates mode',
      () {
        final availability = EmptyLegPaymentAvailability.fromJson({
          ..._availability(),
          'payment_mode': 'live',
          'stripe_publishable_key': 'pk_live_authorizedfake',
          'actions': {
            'deposit': {'amount_minor': 245000},
            'full': {'amount_minor': 490000},
            'unknown': {'amount_minor': 1},
          },
        });
        expect(availability.paymentMode, 'live');
        expect(availability.isConsistent, isTrue);
        expect(availability.actions.keys, {'deposit', 'full'});
        expect(availability.actions['deposit']?.amountMinor, 245000);

        final invalid = EmptyLegPaymentAvailability.fromJson({
          ..._availability(),
          'payment_mode': 'sandbox',
        });
        expect(invalid.hasValidMode, isFalse);
      },
    );
  });

  group('EmptyLegPaymentProvider with simulated gateway', () {
    test(
      'PaymentSheet success is not confirmation until Laravel confirms',
      () async {
        final api = _FakeApi();
        final sheet = _FakeSheet();
        final journal = _MemoryJournal();
        final provider = _provider(api, sheet, journal);
        provider.bindAccount('client-a');
        await provider.refresh(42);

        await provider.pay(42, 'deposit');

        expect(sheet.calls, 1);
        expect(api.createdPurposes, ['deposit']);
        expect(provider.currentPayment?.status, 'succeeded');
        expect(
          provider.confirmedBooking?.status,
          EmptyLegBookingStatus.confirmed,
        );
        expect(api.reconciliations, 1);
        expect(journal.values.values.single['payment_id'], 'payment-uuid');
        provider.dispose();
      },
    );

    test(
      'uncertain create reuses the same key and never creates a second intent',
      () async {
        final api = _FakeApi()..timeoutFirstCreate = true;
        final journal = _MemoryJournal();
        final provider = _provider(api, _FakeSheet(), journal);
        provider.bindAccount('client-a');
        await provider.refresh(42);

        await provider.pay(42, 'deposit');
        final firstKey = journal.values.values.single['key'];
        expect(provider.confirmedBooking, isNull);
        expect(provider.statusMessage, contains('misma referencia'));

        await provider.pay(42, 'deposit');
        expect(api.createKeys, [firstKey, firstKey]);
        expect(api.createdPurposes, ['deposit', 'deposit']);
        expect(
          provider.confirmedBooking?.status,
          EmptyLegBookingStatus.confirmed,
        );
        provider.dispose();
      },
    );

    test(
      'recovers the same requires_action attempt without a local key or a new intent, even when hold expired',
      () async {
        final api =
            _FakeApi()
              ..hasActiveAttempt = true
              ..bookingStatus = 'expired'
              ..willConfirm = false;
        final sheet = _FakeSheet();
        final provider = _provider(api, sheet, _MemoryJournal());
        provider.bindAccount('client-a');
        await provider.refresh(42);
        expect(provider.availability?.activeAttempt?.status, 'requires_action');
        await provider.recoverActiveAttempt(42);
        expect(api.recoveries, 1);
        expect(api.bookingReads, 2); // refresh + post-sheet verification only
        expect(api.createKeys, isEmpty);
        expect(sheet.calls, 1);
        expect(provider.confirmedBooking, isNull);
        provider.dispose();
      },
    );

    test(
      'PaymentSheet cancellation still queries Laravel and does not mark paid locally',
      () async {
        final api = _FakeApi()..willConfirm = false;
        final provider = _provider(
          api,
          _FakeSheet()..result = false,
          _MemoryJournal(),
        );
        provider.bindAccount('client-a');
        await provider.refresh(42);

        await provider.pay(42, 'deposit');

        expect(api.reconciliations, 1);
        expect(provider.confirmedBooking, isNull);
        expect(provider.statusMessage, contains('pendiente'));
        provider.dispose();
      },
    );

    test(
      '0 percent deposit exposes only the server-authorized full action',
      () async {
        final api =
            _FakeApi()
              ..authorizedActions = {
                'full': const EmptyLegPaymentAction(amountMinor: 490000),
              };
        final provider = _provider(api, _FakeSheet(), _MemoryJournal());
        provider.bindAccount('client-a');
        await provider.refresh(42);

        await provider.pay(42, 'deposit');
        expect(api.createdPurposes, isEmpty);
        expect(provider.errorMessage, contains('no está disponible'));
        await provider.pay(42, 'full');
        expect(api.createdPurposes, ['full']);
        provider.dispose();
      },
    );

    test('review required blocks new payment intents', () async {
      final api = _FakeApi()..financialStatus = 'review_required';
      final provider = _provider(api, _FakeSheet(), _MemoryJournal());
      provider.bindAccount('client-a');
      await provider.refresh(42);

      await provider.pay(42, 'deposit');

      expect(api.createdPurposes, isEmpty);
      expect(provider.errorMessage, contains('requiere revisión'));
      provider.dispose();
    });

    test(
      'double tap cannot present two PaymentSheets or create two intents',
      () async {
        final api = _FakeApi();
        final sheet = _FakeSheet()..gate = Completer<void>();
        final provider = _provider(api, sheet, _MemoryJournal());
        provider.bindAccount('client-a');
        await provider.refresh(42);

        final first = provider.pay(42, 'deposit');
        await Future<void>.delayed(Duration.zero);
        await provider.pay(42, 'deposit');
        expect(api.createKeys, hasLength(1));
        expect(sheet.calls, 1);
        sheet.gate!.complete();
        await first;
        provider.dispose();
      },
    );

    test(
      'account change clears in-memory payment state but retains scoped journal',
      () async {
        final api = _FakeApi();
        final journal = _MemoryJournal();
        final provider = _provider(api, _FakeSheet(), journal);
        provider.bindAccount('client-a');
        await provider.refresh(42);
        await provider.pay(42, 'deposit');
        provider.bindAccount('client-b');

        expect(provider.currentPayment, isNull);
        expect(provider.confirmedBooking, isNull);
        expect(journal.values.keys.single, startsWith('client-a:'));
        provider.dispose();
      },
    );

    test(
      'Laravel payment_mode authorizes matching TEST and LIVE keys on Render',
      () {
        expect(_runtime().allowsTestPayments, isTrue);
        expect(_runtime(key: 'pk_live_fake').allowsTestPayments, isFalse);
        expect(
          _runtime(host: 'uber-aviones.onrender.com').allowsTestPayments,
          isTrue,
        );
        expect(_runtime(enabled: false).allowsTestPayments, isFalse);
        final production = _runtime(
          key: 'pk_live_localfake',
          host: 'uber-aviones.onrender.com',
          mode: 'live',
        );
        expect(production.allowsPayments, isTrue);
        expect(production.allowsTestPayments, isFalse);
        expect(_runtime(key: 'pk_live_localfake').allowsPayments, isFalse);
        expect(_runtime(mode: 'unknown').allowsPayments, isFalse);
      },
    );

    test('refresh follows Laravel payment switch without a rebuild', () async {
      final api = _FakeApi()..paymentsEnabled = false;
      final provider = _provider(api, _FakeSheet(), _MemoryJournal());
      provider.bindAccount('client-a');
      await provider.refresh(42);
      expect(provider.paymentsEnabled, isFalse);
      expect(provider.paymentSheetConfigured, isFalse);

      api.paymentsEnabled = true;
      await provider.refresh(42);
      expect(provider.paymentsEnabled, isTrue);
      expect(provider.paymentSheetConfigured, isTrue);

      api.paymentsEnabled = false;
      await provider.refresh(42);
      expect(provider.paymentsEnabled, isFalse);
      expect(provider.paymentSheetConfigured, isFalse);
      provider.dispose();
    });

    test(
      'mode change replaces PaymentSheet key using the latest Laravel authorization',
      () async {
        final api = _FakeApi()..apiHostValue = 'uber-aviones.onrender.com';
        final sheet = _FakeSheet();
        final provider = _provider(api, sheet, _MemoryJournal());
        provider.bindAccount('client-a');
        await provider.refresh(42);
        api.paymentMode = 'live';
        api.publishableKey = 'pk_live_backendauthorized';
        await provider.pay(42, 'deposit');
        expect(sheet.keys, ['pk_live_backendauthorized']);
        expect(sheet.productionModes, [true]);
        provider.dispose();
      },
    );
  });
}

EmptyLegPaymentProvider _provider(
  _FakeApi api,
  _FakeSheet sheet,
  _MemoryJournal journal,
) => EmptyLegPaymentProvider(
  service: api,
  sheet: sheet,
  journal: journal,
  delay: (_) async {},
);

EmptyLegPaymentRuntime _runtime({
  bool enabled = true,
  String key = 'pk_test_localfake',
  String host = 'localhost',
  String mode = 'test',
}) => EmptyLegPaymentRuntime(
  enabled: enabled,
  paymentMode: mode,
  publishableKey: key,
  apiHost: host,
);

http.Response _json(Map<String, dynamic> value, {int status = 200}) =>
    http.Response(
      jsonEncode(value),
      status,
      headers: {'content-type': 'application/json'},
    );

Map<String, dynamic> _availability({bool active = false}) => {
  'booking_id': 42,
  'payment_mode': 'test',
  'payments_enabled': true,
  'payments_available': !active,
  'stripe_publishable_key': 'pk_test_localfake',
  'deposit_minor': 245000,
  'booking_status': 'held',
  'financial_status': active ? 'processing' : 'unpaid',
  'currency': 'MXN',
  'total_minor': 490000,
  'paid_minor': 0,
  'refunded_minor': 0,
  'outstanding_minor': 490000,
  'next_payment_minor': 245000,
  'passengers_required': 2,
  'passengers_complete': true,
  'expires_at': '2026-12-11T18:15:00Z',
  'balance_due_at': null,
  'server_time': '2026-12-11T18:00:00Z',
  'actions':
      active
          ? {}
          : {
            'deposit': {'amount_minor': 245000},
            'full': {'amount_minor': 490000},
          },
  'unavailable_reasons': active ? ['payment_attempt_in_progress'] : [],
  'active_attempt': active ? _attempt(status: 'requires_action') : null,
};

Map<String, dynamic> _attempt({
  String id = 'payment-uuid',
  String status = 'requires_action',
  String paymentMode = 'test',
}) => {
  'id': id,
  'payment_mode': paymentMode,
  'purpose': 'deposit',
  'status': status,
  'stripe_status':
      status == 'succeeded' ? 'succeeded' : 'requires_payment_method',
  'currency': 'MXN',
  'amount_requested_minor': 245000,
  'amount_received_minor': status == 'succeeded' ? 245000 : 0,
  'amount_received_currency': status == 'succeeded' ? 'MXN' : null,
  'failure_code': null,
  'paid_at': status == 'succeeded' ? '2026-12-11T18:02:00Z' : null,
  'created_at': '2026-12-11T18:00:00Z',
  'refunds': [],
};

Map<String, dynamic> _booking({String status = 'held'}) => {
  'id': 42,
  'folio': 'folio-42',
  'publication_id': 11,
  'status': status,
  'quantity': 2,
  'unit_price_minor': 245000,
  'currency': 'MXN',
  'total_minor': 490000,
  'deposit_percent': 50,
  'deposit_minor': 245000,
  'balance_minor': 245000,
  'expires_at': '2026-12-11T18:15:00Z',
  'financial': {
    'status': status == 'confirmed' ? 'partially_paid' : 'unpaid',
    'paid_minor': status == 'confirmed' ? 245000 : 0,
    'refunded_minor': 0,
    'net_paid_minor': status == 'confirmed' ? 245000 : 0,
    'outstanding_minor': status == 'confirmed' ? 245000 : 490000,
    'balance_due_at': status == 'confirmed' ? '2026-12-20T18:00:00Z' : null,
  },
  'actions': [],
  'passengers': [],
  'empty_leg': {
    'id': 2,
    'aircraft': {
      'id': 3,
      'model': 'Citation',
      'category': 'jet',
      'capacity': 8,
    },
    'origin_airport': {
      'id': 1,
      'iata': 'TLC',
      'icao': 'MMTO',
      'name': 'Toluca',
    },
    'destination_airport': {
      'id': 2,
      'iata': 'PVR',
      'icao': 'MMPR',
      'name': 'Puerto Vallarta',
    },
    'departure_at': '2026-12-20T18:00:00Z',
    'arrival_at': '2026-12-20T20:00:00Z',
  },
};

class _FakeApi implements EmptyLegPaymentApi {
  bool paymentsEnabled = true;
  bool timeoutFirstCreate = false;
  bool willConfirm = true;
  bool hasActiveAttempt = false;
  String paymentMode = 'test';
  String publishableKey = 'pk_test_localfake';
  String apiHostValue = 'localhost';
  String bookingStatus = 'held';
  int bookingReads = 0;
  String financialStatus = 'unpaid';
  Map<String, EmptyLegPaymentAction> authorizedActions = {
    'deposit': const EmptyLegPaymentAction(amountMinor: 245000),
    'full': const EmptyLegPaymentAction(amountMinor: 490000),
  };
  int reconciliations = 0;
  final List<String> createKeys = [];
  final List<String> createdPurposes = [];
  int recoveries = 0;

  @override
  String get apiHost => apiHostValue;

  @override
  Future<EmptyLegPaymentAvailability> availability(int bookingId) async =>
      EmptyLegPaymentAvailability.fromJson({
        ..._availability(active: hasActiveAttempt),
        'payment_mode': paymentMode,
        'stripe_publishable_key': publishableKey,
        'payments_enabled': paymentsEnabled,
        'payments_available': paymentsEnabled && !hasActiveAttempt,
        'actions':
            paymentsEnabled && !hasActiveAttempt
                ? {
                  for (final entry in authorizedActions.entries)
                    entry.key: {
                      'allowed': true,
                      'amount_minor': entry.value.amountMinor,
                    },
                }
                : <String, dynamic>{},
        'financial_status': financialStatus,
      });

  @override
  Future<EmptyLegPaymentCreateResult> createOrRecover({
    required int bookingId,
    required String purpose,
    required String idempotencyKey,
  }) async {
    createKeys.add(idempotencyKey);
    createdPurposes.add(purpose);
    if (timeoutFirstCreate && createKeys.length == 1) {
      throw const ApiException(
        'uncertain',
        statusCode: 503,
        payload: {'code': 'PAYMENT_CREATION_UNCERTAIN'},
      );
    }
    final clientSecretPrefix = paymentMode == 'live' ? 'pi_live_' : 'pi_test_';
    return EmptyLegPaymentCreateResult(
      payment: EmptyLegPaymentAttempt.fromJson(
        _attempt(paymentMode: paymentMode),
      ),
      clientSecret: '${clientSecretPrefix}secret_ephemeral',
    );
  }

  @override
  Future<EmptyLegPaymentCreateResult> recover({
    required int bookingId,
    required String paymentId,
  }) async {
    recoveries++;
    return EmptyLegPaymentCreateResult(
      payment: EmptyLegPaymentAttempt.fromJson(
        _attempt(id: paymentId, status: 'requires_action'),
      ),
      clientSecret: 'pi_test_recovered_secret',
    );
  }

  @override
  Future<EmptyLegPaymentHistory> history(int bookingId) async =>
      EmptyLegPaymentHistory.fromJson({
        'payments': [
          _attempt(status: willConfirm ? 'succeeded' : 'requires_action'),
        ],
        'server_time': '2026-12-11T18:02:00Z',
      });

  @override
  Future<EmptyLegPaymentAttempt> payment(
    int bookingId,
    String paymentId,
  ) async => EmptyLegPaymentAttempt.fromJson(_attempt());

  @override
  Future<EmptyLegPaymentAttempt> reconcile(
    int bookingId,
    String paymentId,
  ) async {
    reconciliations++;
    return EmptyLegPaymentAttempt.fromJson(
      _attempt(status: willConfirm ? 'succeeded' : 'requires_action'),
    );
  }

  @override
  Future<EmptyLegBooking> booking(int bookingId) async {
    bookingReads++;
    return EmptyLegBooking.fromJson(
      _booking(
        status:
            willConfirm && reconciliations > 0 ? 'confirmed' : bookingStatus,
      ),
    );
  }
}

class _FakeSheet implements EmptyLegPaymentSheet {
  bool result = true;
  int calls = 0;
  final List<String> keys = [];
  final List<bool> productionModes = [];
  Completer<void>? gate;

  @override
  Future<bool> present({
    required String publishableKey,
    required String clientSecret,
    bool production = false,
  }) async {
    calls++;
    keys.add(publishableKey);
    productionModes.add(production);
    await gate?.future;
    expect(publishableKey, matches(RegExp(r'^pk_(test|live)_')));
    expect(clientSecret, startsWith('pi_test_'));
    return result;
  }
}

class _MemoryJournal implements EmptyLegPaymentJournalStore {
  final Map<String, Map<String, String>> values = {};
  String _scope(String account, int booking, String purpose) =>
      '$account:$booking:$purpose';

  @override
  Future<Map<String, String>?> read(
    String account,
    int bookingId,
    String purpose,
  ) async => values[_scope(account, bookingId, purpose)];

  @override
  Future<Map<String, String>> getOrCreate(
    String account,
    int bookingId,
    String purpose,
  ) async {
    final key = _scope(account, bookingId, purpose);
    return values.putIfAbsent(
      key,
      () => {'key': 'stable-test-idempotency-key'},
    );
  }

  @override
  Future<void> write(
    String account,
    int bookingId,
    String purpose,
    Map<String, String> value,
  ) async {
    values[_scope(account, bookingId, purpose)] = Map.of(value);
  }

  @override
  Future<void> remove(String account, int bookingId, String purpose) async {
    values.remove(_scope(account, bookingId, purpose));
  }
}
