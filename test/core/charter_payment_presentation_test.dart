import 'package:flutter_test/flutter_test.dart';
import 'package:red_sky/core/charter_payment_presentation.dart';

CharterPaymentPresentation resolve({
  String status = 'pending',
  bool contractPending = false,
  bool paymentFailed = false,
  bool reservationCancelled = false,
  bool checkoutCancelled = false,
  bool paymentConfirmed = false,
  bool testSimulationCompleted = false,
  bool paymentInProgress = false,
  bool informationAvailable = true,
  bool paymentAuthorized = true,
  bool reusableCheckoutAvailable = false,
}) => CharterPaymentPresentation.resolve(
  financialStatus: status,
  contractPending: contractPending,
  paymentFailed: paymentFailed,
  reservationCancelled: reservationCancelled,
  checkoutCancelled: checkoutCancelled,
  paymentConfirmed: paymentConfirmed,
  testSimulationCompleted: testSimulationCompleted,
  paymentInProgress: paymentInProgress,
  informationAvailable: informationAvailable,
  paymentAuthorized: paymentAuthorized,
  reusableCheckoutAvailable: reusableCheckoutAvailable,
  balanceLabel: r'$8,682.86 USD',
);

void main() {
  test(
    'completed TEST simulation is terminal without commercial settlement',
    () {
      final presentation = resolve(
        status: 'pending',
        testSimulationCompleted: true,
        paymentAuthorized: false,
      );

      expect(presentation.statusLabel, 'Pago de prueba completado');
      expect(presentation.actionLabel, 'Ver mi reservación');
      expect(presentation.actionKind, CharterPaymentActionKind.viewReservation);
      expect(presentation.actionEnabled, isTrue);
    },
  );

  test('routes contract pending to the existing signature step', () {
    final state = resolve(contractPending: true);
    expect(state.actionKind, CharterPaymentActionKind.signContract);
    expect(state.actionLabel, 'Firmar contrato');
    expect(state.statusLabel, 'Contrato pendiente');
  });

  test(
    'does not offer another charge while payment is processing at zero balance',
    () {
      final state = resolve(status: 'processing', paymentInProgress: true);
      expect(state.actionKind, CharterPaymentActionKind.verify);
      expect(state.actionEnabled, isFalse);
      expect(state.actionLabel, 'Verificando pago…');
      expect(state.message, contains('No necesitas realizar otro pago'));
    },
  );

  test('confirmed payment leads to reservation details', () {
    final state = resolve(status: 'covered', paymentConfirmed: true);
    expect(state.actionKind, CharterPaymentActionKind.viewReservation);
    expect(state.actionLabel, 'Ver mi reservación');
  });

  test(
    'partial payment only enables its remaining balance when authorized',
    () {
      final blocked = resolve(
        status: 'partially_paid',
        paymentAuthorized: false,
      );
      expect(blocked.actionKind, CharterPaymentActionKind.none);
      expect(blocked.actionEnabled, isFalse);
      expect(blocked.actionLabel, 'Completar pago · \$8,682.86 USD');

      final authorized = resolve(status: 'partially_paid');
      expect(authorized.actionKind, CharterPaymentActionKind.pay);
      expect(authorized.actionEnabled, isTrue);
    },
  );

  test('failed and cancelled checkouts can continue only when authorized', () {
    final failed = resolve(paymentFailed: true);
    expect(failed.actionKind, CharterPaymentActionKind.retryPayment);
    expect(failed.actionLabel, 'Reintentar pago · \$8,682.86 USD');

    final cancelled = resolve(checkoutCancelled: true);
    expect(cancelled.actionKind, CharterPaymentActionKind.continuePayment);
    expect(cancelled.actionLabel, 'Continuar con el pago');
  });

  test('cancelled and refunded reservations do not allow another payment', () {
    expect(
      resolve(reservationCancelled: true).actionKind,
      CharterPaymentActionKind.none,
    );
    expect(resolve(status: 'refunded').actionEnabled, isFalse);
  });

  test('unknown financial response offers refresh and stays neutral', () {
    final state = resolve(
      status: 'unknown_from_backend',
      informationAvailable: false,
      paymentAuthorized: false,
    );
    expect(state.statusLabel, 'Actualizando estado');
    expect(state.actionKind, CharterPaymentActionKind.refresh);
  });
}
