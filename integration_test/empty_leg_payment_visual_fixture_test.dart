import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:integration_test/integration_test.dart';
import 'package:provider/provider.dart';
import 'package:red_sky/core/cliente_api.dart';
import 'package:red_sky/core/auth/secure_session_storage.dart';
import 'package:red_sky/models/empty_legs/empty_leg_booking.dart';
import 'package:red_sky/models/empty_legs/empty_leg_payment.dart';
import 'package:red_sky/providers/proveedor_autenticacion.dart';
import 'package:red_sky/providers/proveedor_contratos_empty_legs.dart';
import 'package:red_sky/providers/proveedor_pagos_empty_legs.dart';
import 'package:red_sky/screens/cliente/empty_legs/pantalla_pago_empty_leg.dart';
import 'package:red_sky/services/servicio_contratos_empty_legs.dart';
import 'package:red_sky/services/servicio_pagos_empty_legs.dart';

const _scenarios = [
  'held',
  'test',
  'live',
  'expired',
  'deposit-paid',
  'processing',
  'settled',
  'contract-pending',
  'contract-signed',
  'history',
  'stripe-unavailable',
];

class _MemorySession implements SessionStorage {
  @override
  Future<String?> readToken() async => 'visual-fixture-session';
  @override
  Future<void> writeToken(String token) async {}
  @override
  Future<void> deleteToken() async {}
}

class _FixturePaymentApi implements EmptyLegPaymentApi {
  _FixturePaymentApi(this.scenario);
  final String scenario;
  @override
  String get apiHost => 'localhost';

  Map<String, dynamic> get data {
    final now = DateTime.now().toUtc();
    final paymentMode = scenario == 'live' ? 'live' : 'test';
    final expired = scenario == 'expired';
    final settled = const {
      'settled',
      'contract-pending',
      'contract-signed',
    }.contains(scenario);
    final depositPaid = scenario == 'deposit-paid';
    final historyScenario = scenario == 'history';
    final processing = scenario == 'processing';
    final total = 300000;
    final paid =
        settled
            ? total
            : depositPaid || historyScenario
            ? 150000
            : 0;
    final status =
        expired
            ? 'expired'
            : settled || depositPaid || historyScenario
            ? 'confirmed'
            : 'held';
    final actions = <String, dynamic>{
      if (!expired &&
          !settled &&
          !depositPaid &&
          !processing &&
          scenario != 'stripe-unavailable') ...{
        'deposit': {'amount_minor': 150000},
        'full': {'amount_minor': total},
      },
      if (depositPaid || historyScenario) 'balance': {'amount_minor': 150000},
    };
    Map<String, dynamic> attempt(
      String state,
      String purpose,
      int amount, {
      int received = 0,
      List<Map<String, dynamic>> refunds = const [],
    }) => <String, dynamic>{
      'id': 'visual-${purpose.toLowerCase()}-$state',
      'payment_mode': paymentMode,
      'purpose': purpose,
      'status': state,
      'stripe_status': state,
      'currency': 'USD',
      'amount_requested_minor': amount,
      'amount_received_minor': received,
      'amount_received_currency': received > 0 ? 'USD' : null,
      'failure_code': null,
      'paid_at': state == 'succeeded' ? now.toIso8601String() : null,
      'created_at': now.subtract(const Duration(hours: 2)).toIso8601String(),
      'refunds': refunds,
    };
    final history =
        historyScenario
            ? [
              attempt(
                'succeeded',
                'deposit',
                150000,
                received: 150000,
                refunds: [
                  {
                    'id': 'visual-refund-partial',
                    'status': 'succeeded',
                    'amount_minor': 20000,
                    'currency': 'USD',
                    'reason': 'partial',
                    'refunded_at': now.toIso8601String(),
                  },
                ],
              ),
              attempt('succeeded', 'balance', 20000, received: 20000),
              attempt('failed', 'full', 300000),
              attempt('cancelled', 'full', 300000),
              attempt(
                'succeeded',
                'full',
                150000,
                received: 150000,
                refunds: [
                  {
                    'id': 'visual-refund-full',
                    'status': 'succeeded',
                    'amount_minor': 150000,
                    'currency': 'USD',
                    'reason': 'full',
                    'refunded_at': now.toIso8601String(),
                  },
                ],
              ),
            ]
            : [if (processing) attempt('pending', 'deposit', 150000)];
    return {
      'booking_id': 42,
      'payment_mode': paymentMode,
      'payments_enabled': scenario != 'stripe-unavailable',
      'payments_available': actions.isNotEmpty,
      'stripe_publishable_key':
          scenario == 'stripe-unavailable'
              ? ''
              : 'pk_${paymentMode}_visualfixture',
      'deposit_minor': 150000,
      'booking_status': status,
      'financial_status':
          settled
              ? 'paid'
              : depositPaid || historyScenario
              ? 'partially_paid'
              : processing
              ? 'processing'
              : 'unpaid',
      'currency': 'USD',
      'total_minor': total,
      'paid_minor': historyScenario ? 320000 : paid,
      'refunded_minor': historyScenario ? 170000 : 0,
      'outstanding_minor': total - paid,
      'next_payment_minor': total - paid,
      'passengers_required': 1,
      'passengers_complete': true,
      'expires_at':
          (expired
                  ? now.subtract(const Duration(minutes: 2))
                  : now.add(const Duration(minutes: 28)))
              .toIso8601String(),
      'balance_due_at':
          depositPaid || historyScenario
              ? now.add(const Duration(days: 7)).toIso8601String()
              : null,
      'server_time': now.toIso8601String(),
      'actions': actions,
      'unavailable_reasons':
          scenario == 'stripe-unavailable'
              ? ['stripe_test_secret_required']
              : [],
      'active_attempt':
          processing ? attempt('pending', 'deposit', 150000) : null,
      '_history': history,
    };
  }

  @override
  Future<EmptyLegPaymentAvailability> availability(int bookingId) async =>
      EmptyLegPaymentAvailability.fromJson(data);
  @override
  Future<EmptyLegPaymentHistory> history(int bookingId) async =>
      EmptyLegPaymentHistory.fromJson({
        'payments': data['_history'],
        'server_time': DateTime.now().toUtc().toIso8601String(),
      });
  @override
  Future<EmptyLegBooking> booking(int bookingId) async {
    final d = data;
    return EmptyLegBooking.fromJson({
      'id': 42,
      'folio': 'EL-VISUAL-0042',
      'publication_id': 8,
      'status': d['booking_status'],
      'quantity': 1,
      'unit_price_minor': 300000,
      'currency': 'USD',
      'total_minor': 300000,
      'deposit_percent': 50,
      'deposit_minor': 150000,
      'balance_minor': 150000,
      'expires_at': d['expires_at'],
      'actions': [],
      'passengers': [
        {'position': 1, 'full_name': 'Pasajero de prueba'},
      ],
      'financial': {
        'status': d['financial_status'],
        'paid_minor': d['paid_minor'],
        'refunded_minor': d['refunded_minor'],
        'net_paid_minor':
            (d['paid_minor'] as int) - (d['refunded_minor'] as int),
        'outstanding_minor': d['outstanding_minor'],
        'balance_due_at': d['balance_due_at'],
      },
      'empty_leg': {
        'id': 8,
        'aircraft': {
          'id': 9,
          'model': 'CESSNA 210',
          'category': 'single_engine',
          'capacity': 5,
        },
        'origin_airport': {
          'id': 1,
          'name': 'Aeropuerto Internacional de Toluca',
          'city': 'Toluca',
          'iata': 'TLC',
          'icao': 'MMTO',
        },
        'destination_airport': {
          'id': 2,
          'name': 'Aeropuerto Internacional de Cancún',
          'city': 'Cancún',
          'iata': 'CUN',
          'icao': 'MMUN',
        },
        'departure_at':
            DateTime.now()
                .toUtc()
                .add(const Duration(days: 3))
                .toIso8601String(),
        'arrival_at':
            DateTime.now()
                .toUtc()
                .add(const Duration(days: 3, hours: 2))
                .toIso8601String(),
      },
    });
  }

  @override
  Future<EmptyLegPaymentCreateResult> createOrRecover({
    required int bookingId,
    required String purpose,
    required String idempotencyKey,
  }) async =>
      throw StateError('Fixture must never call a real Stripe integration.');
  @override
  Future<EmptyLegPaymentCreateResult> recover({
    required int bookingId,
    required String paymentId,
  }) async => throw StateError('Fixture must never open Stripe.');
  @override
  Future<EmptyLegPaymentAttempt> payment(
    int bookingId,
    String paymentId,
  ) async => EmptyLegPaymentAttempt.fromJson((data['_history'] as List).first);
  @override
  Future<EmptyLegPaymentAttempt> reconcile(
    int bookingId,
    String paymentId,
  ) async => EmptyLegPaymentAttempt.fromJson((data['_history'] as List).first);
}

class _NoStripeSheet implements EmptyLegPaymentSheet {
  @override
  Future<bool> present({
    required String publishableKey,
    required String clientSecret,
    bool production = false,
  }) async => throw StateError('PaymentSheet disabled in visual fixture.');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('capture isolated Empty Legs financial scenarios', (
    tester,
  ) async {
    await initializeDateFormatting('es_MX');
    await tester.binding.setSurfaceSize(const Size(402, 874));
    final authApi = ApiClient.forTesting(
      baseUrl: 'https://fixture.invalid/api/v1',
      httpClient: MockClient(
        (request) async => http.Response(
          jsonEncode({
            'success': true,
            'login_context': {'effective_role': 'client'},
            'user': {
              'id': 1,
              'name': 'Cliente de prueba',
              'email': 'cliente@example.test',
              'role': 'client',
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        ),
      ),
    );
    final auth = AuthProvider(api: authApi, sessionStorage: _MemorySession());
    await auth.bootstrapSession();
    expect(auth.isAuthenticated, isTrue);
    final selectedScenario = const String.fromEnvironment(
      'EL_PAYMENT_FIXTURE_SCENARIO',
      defaultValue: 'all',
    );
    final scenarios =
        selectedScenario == 'all' ? _scenarios : [selectedScenario];
    expect(_scenarios, containsAll(scenarios));
    for (final scenario in scenarios) {
      final contractApi = ApiClient.forTesting(
        baseUrl: 'https://fixture.invalid/api/v1',
        httpClient: MockClient((request) async {
          final signed =
              request.url.path.endsWith('/contract') &&
              scenario == 'contract-signed';
          return http.Response(
            jsonEncode({
              'success': true,
              'contract_state': {
                'booking_id': 42,
                'status': signed ? 'signed' : 'eligible',
                'template': {'status': 'approved'},
                'eligible': true,
                'generation_status': signed ? 'generated' : 'not_started',
                'signature_status': signed ? 'signed' : 'not_started',
                'actions': {
                  'generate': !signed,
                  'view_document': signed,
                  'download_signed_document': signed,
                },
                'reasons': [],
                'contract_id': signed ? 72 : null,
                'document_available': signed,
                'signed_document_available': signed,
                'snapshot_integrity': signed,
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      final paymentProvider = EmptyLegPaymentProvider(
        service: _FixturePaymentApi(scenario),
        sheet: _NoStripeSheet(),
      )..attachAuth(auth);
      final contractProvider = EmptyLegContractProvider(
        service: EmptyLegContractService(api: contractApi),
      )..attachAuth(auth);
      final boundaryKey = GlobalKey();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<AuthProvider>.value(value: auth),
            ChangeNotifierProvider<EmptyLegPaymentProvider>.value(
              value: paymentProvider,
            ),
            ChangeNotifierProvider<EmptyLegContractProvider>.value(
              value: contractProvider,
            ),
          ],
          child: MaterialApp(
            home: RepaintBoundary(
              key: boundaryKey,
              child: Stack(
                children: [
                  const Positioned(
                    top: 8,
                    left: 12,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Color(0xCC111827),
                          borderRadius: BorderRadius.all(Radius.circular(8)),
                        ),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          child: Text(
                            'ESCENARIO SIMULADO · SIN STRIPE',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 32),
                    child: EmptyLegPaymentScreen(bookingId: 42, account: '1'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 80 && paymentProvider.availability == null; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('Pago de tu viaje'), findsOneWidget);
      if (scenario == 'history') {
        final scrollable = find.byType(Scrollable).first;
        for (var i = 0; i < 5; i++) {
          await tester.drag(scrollable, const Offset(0, -700));
          await tester.pumpAndSettle();
        }
        final historyTile = find.byType(ExpansionTile);
        expect(historyTile, findsOneWidget);
        await tester.ensureVisible(historyTile);
        await tester.tap(historyTile);
        await tester.pumpAndSettle();
      }
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final output = File(
        '${Directory.systemTemp.path}/empty_legs_payment_$scenario.png',
      );
      await output.writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
      debugPrint('EMPTY_LEG_PAYMENT_FIXTURE_SCREENSHOT:${output.path}');
      debugPrint('EMPTY_LEG_PAYMENT_FIXTURE_SCENARIO:$scenario');
      await tester.pumpWidget(const SizedBox.shrink());
      paymentProvider.dispose();
      contractProvider.dispose();
    }
    await Future<void>.delayed(const Duration(seconds: 20));
    auth.dispose();
  });
}
