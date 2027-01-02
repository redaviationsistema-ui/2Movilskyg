enum CharterPaymentActionKind {
  signContract,
  verify,
  viewReservation,
  retryPayment,
  pay,
  continuePayment,
  refresh,
  none,
}

class CharterPaymentPresentation {
  const CharterPaymentPresentation({
    required this.title,
    required this.statusLabel,
    required this.message,
    required this.actionLabel,
    required this.actionKind,
    required this.actionEnabled,
  });

  final String title;
  final String statusLabel;
  final String message;
  final String actionLabel;
  final CharterPaymentActionKind actionKind;
  final bool actionEnabled;

  factory CharterPaymentPresentation.resolve({
    required String financialStatus,
    required bool contractPending,
    required bool paymentFailed,
    required bool reservationCancelled,
    required bool checkoutCancelled,
    required bool paymentConfirmed,
    bool testSimulationCompleted = false,
    required bool paymentInProgress,
    required bool informationAvailable,
    required bool paymentAuthorized,
    required bool reusableCheckoutAvailable,
    required String balanceLabel,
  }) {
    final status = financialStatus.trim().toLowerCase();
    final known =
        informationAvailable &&
        const {
          'pending',
          'processing',
          'partially_paid',
          'covered',
          'refunded',
          'partially_refunded',
          'refund_pending',
          'refund_processing',
          'refund_failed',
          'requires_review',
          'information_unavailable',
        }.contains(status);

    if (reservationCancelled) {
      return const CharterPaymentPresentation(
        title: 'Reservación cancelada',
        statusLabel: 'Reservación cancelada',
        message: 'Esta reservación no admite nuevos pagos.',
        actionLabel: 'Reservación cancelada',
        actionKind: CharterPaymentActionKind.none,
        actionEnabled: false,
      );
    }
    if (testSimulationCompleted) {
      return const CharterPaymentPresentation(
        title: 'Pago seguro',
        statusLabel: 'Pago de prueba completado',
        message:
            'La simulación de Stripe TEST se completó. No se realizó un cobro comercial.',
        actionLabel: 'Ver mi reservación',
        actionKind: CharterPaymentActionKind.viewReservation,
        actionEnabled: true,
      );
    }
    if (status == 'refunded') {
      return const CharterPaymentPresentation(
        title: 'Pago reembolsado',
        statusLabel: 'Pago reembolsado',
        message: 'El importe fue reembolsado. No se abrirá otro pago.',
        actionLabel: 'Pago reembolsado',
        actionKind: CharterPaymentActionKind.none,
        actionEnabled: false,
      );
    }
    if (status == 'partially_refunded') {
      return const CharterPaymentPresentation(
        title: 'Reembolso parcial',
        statusLabel: 'Reembolso parcial',
        message:
            'El saldo se actualizará con la información financiera oficial.',
        actionLabel: 'Reembolso parcial',
        actionKind: CharterPaymentActionKind.none,
        actionEnabled: false,
      );
    }
    if (paymentInProgress ||
        status == 'processing' ||
        status == 'refund_pending' ||
        status == 'refund_processing') {
      return const CharterPaymentPresentation(
        title: 'Verificación de pago',
        statusLabel: 'Verificación de pago en proceso',
        message:
            'Estamos verificando tu pago. No necesitas realizar otro pago.',
        actionLabel: 'Verificando pago…',
        actionKind: CharterPaymentActionKind.verify,
        actionEnabled: false,
      );
    }
    if (contractPending) {
      return const CharterPaymentPresentation(
        title: 'Pago seguro',
        statusLabel: 'Contrato pendiente',
        message: 'Firma el contrato para continuar con el pago.',
        actionLabel: 'Firmar contrato',
        actionKind: CharterPaymentActionKind.signContract,
        actionEnabled: true,
      );
    }
    if (paymentConfirmed || status == 'covered') {
      return const CharterPaymentPresentation(
        title: 'Pago completado',
        statusLabel: 'Pago completado',
        message: 'El pago está confirmado por el sistema.',
        actionLabel: 'Ver mi reservación',
        actionKind: CharterPaymentActionKind.viewReservation,
        actionEnabled: true,
      );
    }
    if (!known ||
        status == 'requires_review' ||
        status == 'information_unavailable') {
      return const CharterPaymentPresentation(
        title: 'Pago seguro',
        statusLabel: 'Actualizando estado',
        message:
            'Aún no pudimos confirmar la información financiera de tu reservación.',
        actionLabel: 'Actualizar información',
        actionKind: CharterPaymentActionKind.refresh,
        actionEnabled: true,
      );
    }
    if (paymentFailed) {
      return CharterPaymentPresentation(
        title: 'Completar pago',
        statusLabel: 'Pago no completado',
        message: '',
        actionLabel:
            paymentAuthorized
                ? 'Reintentar pago · $balanceLabel'
                : 'Actualizar información',
        actionKind:
            paymentAuthorized
                ? CharterPaymentActionKind.retryPayment
                : CharterPaymentActionKind.refresh,
        actionEnabled: true,
      );
    }
    if (status == 'partially_paid') {
      return CharterPaymentPresentation(
        title: 'Saldo pendiente',
        statusLabel: 'Pago parcial',
        message: '',
        actionLabel: 'Completar pago · $balanceLabel',
        actionKind:
            paymentAuthorized
                ? CharterPaymentActionKind.pay
                : CharterPaymentActionKind.none,
        actionEnabled: paymentAuthorized,
      );
    }
    if (checkoutCancelled) {
      return CharterPaymentPresentation(
        title: 'Completar pago',
        statusLabel: 'Pago pendiente',
        message: '',
        actionLabel:
            paymentAuthorized
                ? 'Continuar con el pago'
                : 'Actualizar información',
        actionKind:
            paymentAuthorized
                ? CharterPaymentActionKind.continuePayment
                : CharterPaymentActionKind.refresh,
        actionEnabled: true,
      );
    }
    if (reusableCheckoutAvailable) {
      return const CharterPaymentPresentation(
        title: 'Pago seguro',
        statusLabel: 'Pago pendiente',
        message: '',
        actionLabel: 'Continuar con el pago',
        actionKind: CharterPaymentActionKind.continuePayment,
        actionEnabled: true,
      );
    }
    if (status == 'pending' && paymentAuthorized) {
      return CharterPaymentPresentation(
        title: 'Pago seguro',
        statusLabel: 'Pago pendiente',
        message: '',
        actionLabel: 'Pagar · $balanceLabel',
        actionKind: CharterPaymentActionKind.pay,
        actionEnabled: true,
      );
    }
    return const CharterPaymentPresentation(
      title: 'Pago seguro',
      statusLabel: 'Actualizando estado',
      message: 'El pago se habilitará cuando Laravel confirme la autorización.',
      actionLabel: 'Actualizar información',
      actionKind: CharterPaymentActionKind.refresh,
      actionEnabled: true,
    );
  }
}
