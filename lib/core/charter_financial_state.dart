/// Client-facing financial state supplied by the Charter API.
///
/// A successful TEST simulation is intentionally distinct from a commercial
/// payment so it can never advance the operational flight workflow.
enum CharterFinancialStateKind {
  pending,
  processing,
  partial,
  testCompleted,
  paid,
  failed,
  cancelled,
  refunded,
  partialRefund,
}

class CharterFinancialState {
  const CharterFinancialState({required this.kind, required this.paymentMode});

  final CharterFinancialStateKind kind;
  final String paymentMode;

  bool get overridesWorkflowLabel => kind != CharterFinancialStateKind.pending;

  String get label => switch (kind) {
    CharterFinancialStateKind.pending => 'Pago pendiente',
    CharterFinancialStateKind.processing => 'Verificando pago',
    CharterFinancialStateKind.partial => 'Pago parcial',
    CharterFinancialStateKind.testCompleted => 'Pago de prueba completado',
    CharterFinancialStateKind.paid => 'Pagado',
    CharterFinancialStateKind.failed => 'Pago no completado',
    CharterFinancialStateKind.cancelled => 'Pago cancelado',
    CharterFinancialStateKind.refunded => 'Pago reembolsado',
    CharterFinancialStateKind.partialRefund => 'Reembolso parcial',
  };

  static CharterFinancialState? resolve(Map<String, dynamic> source) {
    final request = _map(source);
    final reservation = _map(request['reservation']);
    final summary = _map(
      request['financial_summary'] ?? reservation['financial_summary'],
    );
    final mode =
        _firstText([
          request['payment_mode'],
          reservation['payment_mode'],
          summary['payment_mode'],
        ]).toLowerCase();
    final activeMode = mode == 'test' ? 'test' : 'live';
    final state =
        _firstText([
          request['payment_state'],
          reservation['payment_state'],
          summary['payment_state'],
        ]).toLowerCase();
    final financial =
        _firstText([
          request['financial_status'],
          reservation['financial_status'],
          summary['financial_status'],
        ]).toLowerCase();
    final refund =
        _firstText([
          request['refund_status'],
          reservation['refund_status'],
          summary['refund_status'],
        ]).toLowerCase();
    if (refund == 'refunded' ||
        financial == 'refunded' ||
        state == 'refunded') {
      return CharterFinancialState(
        kind: CharterFinancialStateKind.refunded,
        paymentMode: activeMode,
      );
    }
    if (refund == 'partially_refunded' ||
        financial == 'partially_refunded' ||
        state == 'partial_refunded') {
      return CharterFinancialState(
        kind: CharterFinancialStateKind.partialRefund,
        paymentMode: activeMode,
      );
    }

    if (activeMode == 'test' &&
        (state == 'test_simulation_completed' ||
            request['test_simulation_completed'] == true ||
            reservation['test_simulation_completed'] == true ||
            summary['test_simulation_completed'] == true)) {
      return CharterFinancialState(
        kind: CharterFinancialStateKind.testCompleted,
        paymentMode: activeMode,
      );
    }

    if ((state == 'paid' && activeMode == 'live') ||
        (financial == 'covered' && activeMode == 'live') ||
        ((request['payment_completed'] == true ||
                reservation['payment_completed'] == true ||
                summary['payment_completed'] == true) &&
            activeMode == 'live')) {
      return CharterFinancialState(
        kind: CharterFinancialStateKind.paid,
        paymentMode: activeMode,
      );
    }
    if (state == 'processing' ||
        state == 'requires_action' ||
        state == 'requires_confirmation') {
      return CharterFinancialState(
        kind: CharterFinancialStateKind.processing,
        paymentMode: activeMode,
      );
    }
    if (state == 'partial' ||
        state == 'partially_paid' ||
        financial == 'partial') {
      return CharterFinancialState(
        kind: CharterFinancialStateKind.partial,
        paymentMode: activeMode,
      );
    }
    if (state == 'failed' ||
        state == 'payment_failed' ||
        financial == 'failed') {
      return CharterFinancialState(
        kind: CharterFinancialStateKind.failed,
        paymentMode: activeMode,
      );
    }
    if (state == 'cancelled' || state == 'canceled') {
      return CharterFinancialState(
        kind: CharterFinancialStateKind.cancelled,
        paymentMode: activeMode,
      );
    }
    if (state == 'pending' || financial == 'pending' || financial == 'unpaid') {
      return CharterFinancialState(
        kind: CharterFinancialStateKind.pending,
        paymentMode: activeMode,
      );
    }
    return null;
  }
}

Map<String, dynamic> _map(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : const <String, dynamic>{};

String _firstText(Iterable<dynamic> values) {
  for (final value in values) {
    final text = value?.toString().trim() ?? '';
    if (text.isNotEmpty) return text;
  }
  return '';
}
