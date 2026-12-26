import 'package:flutter_test/flutter_test.dart';
import 'package:red_sky/screens/cliente/empty_legs/pantalla_pago_empty_leg.dart';

void main() {
  test('journey progress uses the three required stages', () {
    final stages = emptyLegJourneySteps(
      financialStatus: 'unpaid',
      contractComplete: false,
    );
    expect(stages, hasLength(3));
    expect(stages.map((stage) => stage.status), [
      EmptyLegJourneyStepStatus.active,
      EmptyLegJourneyStepStatus.pending,
      EmptyLegJourneyStepStatus.pending,
    ]);
  });

  test('deposit completion makes Contract the active stage', () {
    final stages = emptyLegJourneySteps(
      financialStatus: 'partially_paid',
      contractComplete: false,
    );
    expect(stages.map((stage) => stage.status), [
      EmptyLegJourneyStepStatus.complete,
      EmptyLegJourneyStepStatus.active,
      EmptyLegJourneyStepStatus.pending,
    ]);
  });

  test('signed contract makes Liquidación the active stage', () {
    final stages = emptyLegJourneySteps(
      financialStatus: 'partially_paid',
      contractComplete: true,
    );
    expect(stages.map((stage) => stage.status), [
      EmptyLegJourneyStepStatus.complete,
      EmptyLegJourneyStepStatus.complete,
      EmptyLegJourneyStepStatus.active,
    ]);
  });

  test(
    'legacy paid booking with a pending contract is not shown as complete',
    () {
      final stages = emptyLegJourneySteps(
        financialStatus: 'paid',
        contractComplete: false,
      );
      expect(stages.map((stage) => stage.status), [
        EmptyLegJourneyStepStatus.complete,
        EmptyLegJourneyStepStatus.active,
        EmptyLegJourneyStepStatus.complete,
      ]);
    },
  );

  test('process is complete only after payment and contract confirmation', () {
    final stages = emptyLegJourneySteps(
      financialStatus: 'paid',
      contractComplete: true,
    );
    expect(
      stages.map((stage) => stage.status),
      everyElement(EmptyLegJourneyStepStatus.complete),
    );
  });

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
    'multiple Stripe setup reasons collapse into a nontechnical message',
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
        'La configuración de pagos de este entorno todavía no está disponible.',
      );
      expect(message, isNot(contains('stripe_')));
    },
  );

  test('settlement lock explains that contract signature comes first', () {
    expect(
      emptyLegPaymentUnavailableMessage(
        const ['contract_signature_required'],
        paymentsEnabled: true,
        sheetConfigured: true,
      ),
      'Para realizar la liquidación de tu vuelo, primero debes leer y firmar el contrato.',
    );
  });

  test(
    'Stripe environment setup does not look like a temporary network error',
    () {
      expect(
        emptyLegPaymentUnavailableMessage(
          const ['stripe_test_secret_required'],
          paymentsEnabled: true,
          sheetConfigured: true,
        ),
        'La configuración de pagos de este entorno todavía no está disponible.',
      );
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

  test('confirmed deposit unlocks contract before balance settlement', () {
    expect(
      emptyLegDepositIsConfirmed(
        financialStatus: 'partially_paid',
        paidMinor: 5000,
        refundedMinor: 0,
        depositMinor: 5000,
        outstandingMinor: 5000,
      ),
      isTrue,
    );
    expect(
      emptyLegDepositIsConfirmed(
        financialStatus: 'unpaid',
        paidMinor: 5000,
        refundedMinor: 0,
        depositMinor: 5000,
        outstandingMinor: 5000,
      ),
      isFalse,
    );
    expect(
      emptyLegDepositIsConfirmed(
        financialStatus: 'partially_paid',
        paidMinor: 5000,
        refundedMinor: 500,
        depositMinor: 5000,
        outstandingMinor: 5500,
      ),
      isFalse,
    );
  });

  test('zero deposit requires full payment before documentation', () {
    expect(
      emptyLegDepositIsConfirmed(
        financialStatus: 'partially_paid',
        paidMinor: 500,
        refundedMinor: 0,
        depositMinor: 0,
        outstandingMinor: 500,
      ),
      isFalse,
    );
    expect(
      emptyLegDepositIsConfirmed(
        financialStatus: 'paid',
        paidMinor: 1000,
        refundedMinor: 0,
        depositMinor: 0,
        outstandingMinor: 0,
      ),
      isTrue,
    );
  });

  test('payment actions use the apartado and liquidation stages', () {
    expect(emptyLegPaymentActionLabel('deposit'), 'Pagar apartado');
    expect(emptyLegPaymentActionLabel('balance'), 'Pagar liquidación');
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
