import 'package:flutter_test/flutter_test.dart';
import 'package:red_sky/screens/cliente/empty_legs/pantalla_pago_empty_leg.dart';

void main() {
  test('booking and financial states are translated for passengers', () {
    expect(emptyLegBookingStatusLabel('held'), 'Apartado temporal');
    expect(emptyLegBookingStatusLabel('confirmed'), 'Reservación confirmada');
    expect(emptyLegBookingStatusLabel('expired'), 'Apartado vencido');
    expect(emptyLegFinancialStatusLabel('unpaid'), 'Pendiente de pago');
    expect(emptyLegFinancialStatusLabel('partially_paid'), 'Anticipo recibido');
    expect(
      emptyLegPaymentStatusLabel('requires_action'),
      'Confirma el pago para completar tu reservación.',
    );
    expect(emptyLegFinancialStatusLabel('paid'), 'Liquidado');
    expect(
      emptyLegFinancialStatusLabel('refund_pending'),
      'Reembolso en proceso',
    );
    expect(emptyLegRefundStatusLabel('succeeded'), 'Completado');
  });

  test(
    'multiple Stripe readiness reasons collapse into one customer message',
    () {
      final message = emptyLegPaymentUnavailableMessage(
        const [
          'stripe_test_secret_required',
          'stripe_test_publishable_key_required',
          'stripe_webhook_secret_required',
        ],
        paymentsEnabled: true,
        sheetConfigured: false,
      );
      expect(
        message,
        'El pago en línea no está disponible por el momento. Inténtalo más tarde.',
      );
      expect(message, isNot(contains('stripe_')));
    },
  );

  test('availability conditions keep their own passenger messages', () {
    expect(
      emptyLegPaymentUnavailableMessage(
        const ['hold_expired'],
        paymentsEnabled: true,
        sheetConfigured: true,
      ),
      'El plazo para realizar este pago terminó.',
    );
    expect(
      emptyLegPaymentUnavailableMessage(
        const ['passengers_incomplete'],
        paymentsEnabled: true,
        sheetConfigured: true,
      ),
      'Completa los datos de los pasajeros para continuar.',
    );
    expect(
      emptyLegPaymentUnavailableMessage(
        const [],
        paymentsEnabled: false,
        sheetConfigured: false,
      ),
      'Los pagos en línea están temporalmente deshabilitados.',
    );
  });

  test('full settlement is based on Laravel paid status and zero balance', () {
    expect(emptyLegIsFullyPaid('paid', 0), isTrue);
    expect(emptyLegIsFullyPaid('paid', 1), isFalse);
    expect(emptyLegIsFullyPaid('refunded', 0), isFalse);
    expect(emptyLegIsFullyPaid('partially_refunded', 0), isFalse);
  });

  test('payment actions are named for passengers', () {
    expect(emptyLegPaymentActionLabel('deposit'), 'Pagar anticipo');
    expect(emptyLegPaymentActionLabel('balance'), 'Liquidar saldo');
    expect(emptyLegPaymentActionLabel('full'), 'Pagar total');
  });

  test(
    'detects an expired hold using UTC time and does not expire confirmed bookings',
    () {
      final now = DateTime.utc(2026, 12, 22, 18);
      expect(
        emptyLegPaymentHoldExpired(
          'held',
          DateTime.utc(2026, 12, 22, 17, 59),
          now: now,
        ),
        isTrue,
      );
      expect(
        emptyLegPaymentHoldExpired(
          'held',
          DateTime.utc(2026, 12, 22, 18, 1),
          now: now,
        ),
        isFalse,
      );
      expect(emptyLegPaymentHoldExpired('expired', null, now: now), isTrue);
      expect(
        emptyLegPaymentHoldExpired(
          'confirmed',
          DateTime.utc(2026, 12, 22, 17),
          now: now,
        ),
        isFalse,
      );
    },
  );

  test('payment progress uses dynamic net paid amount and clamps safely', () {
    expect(emptyLegPaidProgress(10000, 5000, 0), 0.5);
    expect(emptyLegPaidProgress(10000, 10000, 0), 1.0);
    expect(emptyLegPaidProgress(10000, 10000, 2500), 0.75);
    expect(emptyLegPaidProgress(10000, 0, 1000), 0.0);
    expect(emptyLegPaidProgress(0, 0, 0), 0.0);
  });

  test('hold countdown reports remaining time and expiry naturally', () {
    final now = DateTime.utc(2026, 12, 21, 12);
    expect(
      emptyLegTimeRemaining(
        now.add(const Duration(hours: 2, minutes: 14)),
        now,
      ),
      '2 h 14 min restantes',
    );
    expect(
      emptyLegTimeRemaining(now.add(const Duration(minutes: 37)), now),
      '37 min restantes',
    );
    expect(
      emptyLegTimeRemaining(now.add(const Duration(seconds: 59)), now),
      '1 min restantes',
    );
    expect(
      emptyLegTimeRemaining(now.subtract(const Duration(seconds: 10)), now),
      'El apartado venció',
    );
  });
}
