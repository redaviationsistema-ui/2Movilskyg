int _paymentInt(Object? value, {int fallback = 0}) =>
    value is int ? value : fallback;

String _paymentString(Object? value, {String fallback = ''}) =>
    value is String ? value : fallback;

DateTime? _paymentDate(Object? value) =>
    value is String ? DateTime.tryParse(value)?.toUtc() : null;

Map<Object?, Object?> _paymentActions(Object? value) {
  // Laravel encodes an empty PHP array as JSON [] and a populated associative
  // array as an object. Accept both wire representations without weakening
  // action validation.
  if (value is Map) return value;
  if (value is List && value.isEmpty) return const {};
  return const {};
}

class EmptyLegPaymentAction {
  const EmptyLegPaymentAction({required this.amountMinor});

  factory EmptyLegPaymentAction.fromJson(Map<String, dynamic> json) =>
      EmptyLegPaymentAction(amountMinor: _paymentInt(json['amount_minor']));

  final int amountMinor;
}

class EmptyLegPaymentAvailability {
  EmptyLegPaymentAvailability.fromJson(Map<String, dynamic> json)
    : bookingId = _paymentInt(json['booking_id']),
      paymentMode = _paymentString(json['payment_mode'], fallback: 'unknown'),
      paymentsEnabled = json['payments_enabled'] == true,
      paymentsAvailable = json['payments_available'] == true,
      termsRequiredBeforeDeposit =
          json['terms'] is Map &&
          (json['terms'] as Map)['required_before_deposit'] == true,
      termsAvailable =
          json['terms'] is Map && (json['terms'] as Map)['available'] == true,
      termsAccepted =
          json['terms'] is Map && (json['terms'] as Map)['accepted'] == true,
      stripePublishableKey = _paymentString(json['stripe_publishable_key']),
      depositMinor = _paymentInt(json['deposit_minor']),
      bookingStatus = _paymentString(
        json['booking_status'],
        fallback: 'unknown',
      ),
      financialStatus = _paymentString(
        json['financial_status'],
        fallback: 'unknown',
      ),
      currency = _paymentString(json['currency']),
      totalMinor = _paymentInt(json['total_minor']),
      paidMinor = _paymentInt(json['paid_minor']),
      refundedMinor = _paymentInt(json['refunded_minor']),
      outstandingMinor = _paymentInt(json['outstanding_minor']),
      nextPaymentMinor =
          json['next_payment_minor'] is int
              ? json['next_payment_minor'] as int
              : null,
      passengersRequired = _paymentInt(json['passengers_required']),
      passengersComplete = json['passengers_complete'] == true,
      expiresAt = _paymentDate(json['expires_at']),
      balanceDueAt = _paymentDate(json['balance_due_at']),
      serverTime = _paymentDate(json['server_time']),
      actions = Map.unmodifiable(_parsePaymentActions(json['actions'])),
      unavailableReasons = List.unmodifiable(
        (json['unavailable_reasons'] as List? ?? const []).whereType<String>(),
      ),
      activeAttempt =
          json['active_attempt'] is Map<String, dynamic>
              ? EmptyLegPaymentAttempt.fromJson(
                json['active_attempt'] as Map<String, dynamic>,
              )
              : null;

  final int bookingId,
      totalMinor,
      depositMinor,
      paidMinor,
      refundedMinor,
      outstandingMinor;
  final int? nextPaymentMinor;
  final int passengersRequired;
  final String bookingStatus, financialStatus, currency, paymentMode;
  final bool passengersComplete;
  final bool paymentsEnabled, paymentsAvailable;
  final bool termsRequiredBeforeDeposit;
  final bool termsAvailable, termsAccepted;
  final String stripePublishableKey;
  final DateTime? expiresAt, balanceDueAt, serverTime;
  final Map<String, EmptyLegPaymentAction> actions;
  final List<String> unavailableReasons;
  final EmptyLegPaymentAttempt? activeAttempt;

  bool get hasValidMode => paymentMode == 'test' || paymentMode == 'live';

  bool get isConsistent =>
      hasValidMode && paymentsAvailable == actions.isNotEmpty;
}

Map<String, EmptyLegPaymentAction> _parsePaymentActions(Object? value) {
  final raw = _paymentActions(value);
  final result = <String, EmptyLegPaymentAction>{};
  for (final entry in raw.entries) {
    final name = entry.key.toString();
    final action = entry.value;
    if (!const {'deposit', 'full', 'balance'}.contains(name) ||
        action is! Map) {
      continue;
    }
    final data = Map<String, dynamic>.from(action);
    if (data['allowed'] == false) continue;
    final amount = _paymentInt(data['amount_minor']);
    if (amount <= 0) continue;
    result[name] = EmptyLegPaymentAction(amountMinor: amount);
  }
  return result;
}

class EmptyLegRefund {
  EmptyLegRefund.fromJson(Map<String, dynamic> json)
    : id = _paymentString(json['id']),
      status = _paymentString(json['status'], fallback: 'unknown'),
      amountMinor = _paymentInt(json['amount_minor']),
      currency = _paymentString(json['currency']),
      reason = _paymentString(json['reason']),
      refundedAt = _paymentDate(json['refunded_at']);

  final String id, status, currency, reason;
  final int amountMinor;
  final DateTime? refundedAt;
}

class EmptyLegPaymentAttempt {
  EmptyLegPaymentAttempt.fromJson(Map<String, dynamic> json)
    : id = _paymentString(json['id']),
      purpose = _paymentString(json['purpose'], fallback: 'unknown'),
      paymentMode = _paymentString(json['payment_mode'], fallback: 'unknown'),
      status = _paymentString(json['status'], fallback: 'unknown'),
      stripeStatus = _paymentString(json['stripe_status']),
      currency = _paymentString(json['currency']),
      amountRequestedMinor = _paymentInt(json['amount_requested_minor']),
      amountReceivedMinor = _paymentInt(json['amount_received_minor']),
      amountReceivedCurrency = _paymentString(json['amount_received_currency']),
      failureCode =
          json['failure_code'] is String
              ? json['failure_code'] as String
              : null,
      paidAt = _paymentDate(json['paid_at']),
      createdAt = _paymentDate(json['created_at']),
      refunds = List.unmodifiable(
        (json['refunds'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(EmptyLegRefund.fromJson),
      );

  final String id,
      purpose,
      paymentMode,
      status,
      stripeStatus,
      currency,
      amountReceivedCurrency;
  final String? failureCode;
  final int amountRequestedMinor, amountReceivedMinor;
  final DateTime? paidAt, createdAt;
  final List<EmptyLegRefund> refunds;

  bool get isActive =>
      !const {'succeeded', 'failed', 'cancelled'}.contains(status);

  bool get canPresentPaymentSheet =>
      const {'creating', 'pending', 'requires_action'}.contains(status);
}

class EmptyLegPaymentHistory {
  EmptyLegPaymentHistory.fromJson(Map<String, dynamic> json)
    : payments = List.unmodifiable(
        (json['payments'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(EmptyLegPaymentAttempt.fromJson),
      ),
      serverTime = _paymentDate(json['server_time']);

  final List<EmptyLegPaymentAttempt> payments;
  final DateTime? serverTime;
}

class EmptyLegFinancialSummary {
  EmptyLegFinancialSummary.fromJson(Map<String, dynamic> json)
    : status = _paymentString(json['status'], fallback: 'unknown'),
      paidMinor = _paymentInt(json['paid_minor']),
      refundedMinor = _paymentInt(json['refunded_minor']),
      netPaidMinor = _paymentInt(json['net_paid_minor']),
      outstandingMinor = _paymentInt(json['outstanding_minor']),
      balanceDueAt = _paymentDate(json['balance_due_at']);

  final String status;
  final int paidMinor, refundedMinor, netPaidMinor, outstandingMinor;
  final DateTime? balanceDueAt;
}
