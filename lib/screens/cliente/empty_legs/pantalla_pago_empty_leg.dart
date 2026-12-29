import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../models/empty_legs/empty_leg_booking.dart';
import '../../../models/empty_legs/empty_leg_payment.dart';
import '../../../core/app_theme.dart';
import '../../../providers/proveedor_autenticacion.dart';
import '../../../providers/proveedor_pagos_empty_legs.dart';
import '../../../providers/proveedor_contratos_empty_legs.dart';
import '../tema_cliente.dart';
import 'empty_leg_components.dart';
import 'empty_leg_format.dart';
import 'pantalla_contrato_empty_leg.dart';

String emptyLegPaymentAmount(int minor, String currency) {
  final whole = minor ~/ 100;
  final cents = (minor % 100).abs().toString().padLeft(2, '0');
  final formatted = NumberFormat.decimalPattern('es_MX').format(whole);
  return '$currency $formatted.$cents';
}

double emptyLegPaidProgress(int totalMinor, int paidMinor, int refundedMinor) {
  if (totalMinor <= 0) return 0;
  return ((paidMinor - refundedMinor) / totalMinor).clamp(0.0, 1.0).toDouble();
}

String emptyLegTimeRemaining(DateTime expiresAt, DateTime now) {
  final seconds = expiresAt.difference(now).inSeconds;
  if (seconds <= 0) return 'El apartado venció';
  final minutes = (seconds + 59) ~/ 60;
  if (minutes < 60) return '$minutes min restantes';
  final hours = minutes ~/ 60;
  final remainingMinutes = minutes % 60;
  if (remainingMinutes == 0) return '$hours h restantes';
  return '$hours h $remainingMinutes min restantes';
}

bool emptyLegIsFullyPaid(String financialStatus, int outstandingMinor) =>
    financialStatus == 'paid' && outstandingMinor <= 0;

bool emptyLegDepositIsConfirmed({
  required String financialStatus,
  required int paidMinor,
  required int refundedMinor,
  required int depositMinor,
  required int outstandingMinor,
}) {
  if (financialStatus != 'partially_paid' && financialStatus != 'paid') {
    return false;
  }
  if (depositMinor <= 0) {
    return emptyLegIsFullyPaid(financialStatus, outstandingMinor);
  }
  return paidMinor - refundedMinor >= depositMinor;
}

bool emptyLegPaymentHoldExpired(
  String bookingStatus,
  DateTime? expiresAt, {
  DateTime? now,
}) =>
    bookingStatus == 'expired' ||
    (bookingStatus == 'held' &&
        expiresAt != null &&
        !expiresAt.isAfter((now ?? DateTime.now()).toUtc()));

class EmptyLegPaymentScreen extends StatefulWidget {
  const EmptyLegPaymentScreen({
    super.key,
    required this.bookingId,
    required this.account,
  });

  final int bookingId;
  final String account;

  @override
  State<EmptyLegPaymentScreen> createState() => _EmptyLegPaymentScreenState();
}

class _EmptyLegPaymentScreenState extends State<EmptyLegPaymentScreen>
    with WidgetsBindingObserver {
  Timer? _countdownTimer;
  int? _observedBookingId;
  bool _lastObservedDepositConfirmed = false;
  bool _autoContractNavigationStarted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
    _countdownTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  bool get _valid =>
      mounted && context.read<AuthProvider>().user?.id == widget.account;

  Future<void> _refresh() async {
    if (!_valid) return;
    final state = context.read<EmptyLegPaymentProvider>();
    await state.refresh(widget.bookingId);
    if (!mounted || !_valid) return;
    if (_depositConfirmed(state.availability)) {
      await context.read<EmptyLegContractProvider>().refresh(widget.bookingId);
    }
    final active = state.currentPayment;
    if (_valid && active != null && active.isActive) {
      await state.reconcile(widget.bookingId, active.id);
    }
    if (_valid) await _observePaymentState(state);
  }

  Future<void> _handlePay(String purpose) async {
    if (!_valid) return;
    final payments = context.read<EmptyLegPaymentProvider>();
    final current = payments.availability;
    final hadConfirmedDeposit =
        current?.bookingId == widget.bookingId && _depositConfirmed(current);
    if ((purpose == 'deposit' || purpose == 'full') &&
        current?.termsRequiredBeforeDeposit == true) {
      final termsProvider = context.read<EmptyLegContractProvider>();
      try {
        final payload = await termsProvider.currentTerms(widget.bookingId);
        if (!_valid) return;
        if (payload['accepted'] != true) {
          final terms = payload['terms'];
          final amounts = payload['amounts'];
          if (payload['available'] != true ||
              terms is! Map ||
              amounts is! Map) {
            throw const FormatException(
              'No hay una versión aprobada de los términos. El pago permanece bloqueado.',
            );
          }
          final version = terms['version'];
          final digest = terms['content_sha256'];
          final content = terms['content'];
          final currency = amounts['currency'];
          final total = amounts['total_minor'];
          final deposit = amounts['deposit_minor'];
          final balance = amounts['balance_minor'];
          final percent = amounts['deposit_percent'];
          if (version is! String ||
              digest is! String ||
              content is! String ||
              currency is! String ||
              total is! int ||
              deposit is! int ||
              balance is! int ||
              percent is! int) {
            throw const FormatException(
              'Laravel devolvió términos o importes incompletos.',
            );
          }
          if (!mounted) return;
          final accepted = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (dialogContext) {
              var readFullTerms = false;
              var checked = false;
              return StatefulBuilder(
                builder:
                    (context, setDialogState) => AlertDialog(
                      backgroundColor: ClientThemeColors.darkCardSoft,
                      title: Text('Términos Empty Legs · $version'),
                      content: SizedBox(
                        width: 520,
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                'Antes de pagar el apartado, revisa estas condiciones.',
                              ),
                              const SizedBox(height: 12),
                              _PaymentRow(
                                'Importe total',
                                emptyLegPaymentAmount(total, currency),
                              ),
                              _PaymentRow(
                                'Apartado ($percent%)',
                                emptyLegPaymentAmount(deposit, currency),
                              ),
                              _PaymentRow(
                                'Liquidación restante',
                                emptyLegPaymentAmount(balance, currency),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Después de confirmar el apartado, Laravel preparará la documentación de tu reservación. Podrás revisarla y firmarla cuando esté disponible; la liquidación se habilitará después de verificar la firma.',
                              ),
                              const SizedBox(height: 8),
                              TextButton.icon(
                                onPressed:
                                    () => setDialogState(() {
                                      readFullTerms = !readFullTerms;
                                      if (!readFullTerms) checked = false;
                                    }),
                                icon: const Icon(Icons.description_outlined),
                                label: Text(
                                  readFullTerms
                                      ? 'Ocultar términos completos'
                                      : 'Leer términos completos',
                                ),
                              ),
                              if (readFullTerms)
                                Container(
                                  constraints: const BoxConstraints(
                                    maxHeight: 220,
                                  ),
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: EmptyLegDesignTokens.background,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: EmptyLegDesignTokens.accent
                                          .withValues(alpha: .55),
                                    ),
                                  ),
                                  child: SingleChildScrollView(
                                    child: SelectableText(content),
                                  ),
                                ),
                              const SizedBox(height: 8),
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                value: checked,
                                onChanged:
                                    readFullTerms
                                        ? (value) => setDialogState(
                                          () => checked = value == true,
                                        )
                                        : null,
                                title: Text(
                                  'Leí y acepto la versión $version de los términos.',
                                ),
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                              ),
                            ],
                          ),
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(dialogContext, false),
                          child: const Text('Ahora no'),
                        ),
                        FilledButton(
                          onPressed:
                              checked
                                  ? () => Navigator.pop(dialogContext, true)
                                  : null,
                          child: const Text('Aceptar y continuar'),
                        ),
                      ],
                    ),
              );
            },
          );
          if (accepted != true || !_valid) return;
          await termsProvider.acceptTerms(
            widget.bookingId,
            version: version,
            contentSha256: digest,
          );
          if (!_valid) return;
          await payments.refresh(widget.bookingId);
        }
      } catch (failure) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(failure.toString())));
        return;
      }
    }
    await payments.pay(widget.bookingId, purpose);
    if (_valid && !hadConfirmedDeposit) await _observePaymentState(payments);
  }

  bool _depositConfirmed(EmptyLegPaymentAvailability? current) =>
      current != null &&
      emptyLegDepositIsConfirmed(
        financialStatus: current.financialStatus,
        paidMinor: current.paidMinor,
        refundedMinor: current.refundedMinor,
        depositMinor: current.depositMinor,
        outstandingMinor: current.outstandingMinor,
      );

  Future<void> _observePaymentState(EmptyLegPaymentProvider payments) async {
    final current = payments.availability;
    if (current?.bookingId != widget.bookingId) return;
    final depositConfirmed = _depositConfirmed(current);
    if (_observedBookingId != widget.bookingId) {
      _observedBookingId = widget.bookingId;
      _lastObservedDepositConfirmed = depositConfirmed;
      return;
    }
    final justConfirmedDeposit =
        !_lastObservedDepositConfirmed && depositConfirmed;
    _lastObservedDepositConfirmed = depositConfirmed;
    if (justConfirmedDeposit) await _openContractAfterDeposit();
  }

  Future<void> _openContractAfterDeposit() async {
    if (_autoContractNavigationStarted || !_valid) return;
    final contracts = context.read<EmptyLegContractProvider>();
    final messenger = ScaffoldMessenger.of(context);
    var authorized = false;
    for (var attempt = 0; attempt < 10 && _valid && !authorized; attempt++) {
      await contracts.refresh(widget.bookingId);
      final contract = contracts.state;
      authorized = (contract?.actions.generate == true &&
              contract?.automaticGeneration != true) ||
          contract?.actions.viewDocument == true ||
          contract?.actions.sign == true ||
          contract?.signed == true;
      if (!authorized && attempt < 9) {
        await Future<void>.delayed(const Duration(milliseconds: 800));
      }
    }
    if (!_valid) return;
    if (!authorized) return;
    _autoContractNavigationStarted = true;
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'Anticipo confirmado. Abriremos la documentación del contrato.',
        ),
        duration: Duration(milliseconds: 900),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (!_valid) return;
    await _openContract();
  }

  Future<void> _openContract() async {
    if (!_valid) return;
    final payments = context.read<EmptyLegPaymentProvider>();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        settings: const RouteSettings(name: '/cliente/empty-legs/contrato'),
        builder:
            (_) => EmptyLegContractScreen(
              bookingId: widget.bookingId,
              account: widget.account,
              booking: payments.bookingSnapshot,
            ),
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authAccount = context.select<AuthProvider, String?>(
      (auth) =>
          auth.isAuthenticated && auth.role == AppUserRole.client
              ? auth.user?.id
              : null,
    );
    final state = context.watch<EmptyLegPaymentProvider>();
    final contractState = context.watch<EmptyLegContractProvider>().state;
    final availability = state.availability;
    final paymentAttempt = state.currentPayment ?? availability?.activeAttempt;
    final active = paymentAttempt?.isActive == true ? paymentAttempt : null;
    final bookingSnapshot = state.bookingSnapshot;
    final canPay = authAccount == widget.account;
    final paymentUnavailableMessage =
        availability == null
            ? null
            : emptyLegPaymentUnavailableMessage(
              availability.unavailableReasons,
              paymentsEnabled: state.paymentsEnabled,
              sheetConfigured: state.paymentSheetConfigured,
            );
    final isFullyPaid =
        availability != null &&
        emptyLegIsFullyPaid(
          availability.financialStatus,
          availability.outstandingMinor,
        );
    final depositConfirmed = _depositConfirmed(availability);
    final holdExpired = emptyLegPaymentHoldExpired(
      availability?.bookingStatus ?? 'unknown',
      availability?.expiresAt,
    );
    final latestPayment =
        state.history?.payments.isNotEmpty == true
            ? state.history!.payments.first
            : null;
    final theme = EmptyLegDesignTokens.theme(AppTheme.darkTheme);

    return Theme(
      data: theme.copyWith(
        appBarTheme: theme.appBarTheme.copyWith(
          backgroundColor: EmptyLegDesignTokens.background,
          foregroundColor: EmptyLegDesignTokens.textPrimary,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
        scaffoldBackgroundColor: EmptyLegDesignTokens.background,
      ),
      child: Scaffold(
        backgroundColor: EmptyLegDesignTokens.background,
        appBar: AppBar(
          title: const Text('Pagos de mi viaje'),
          actions: [
            IconButton(
              tooltip: 'Actualizar estado',
              onPressed: state.busy || !canPay ? null : _refresh,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: EmptyLegGradientBody(
          child:
              !canPay
                  ? const Center(
                    child: Text('Inicia sesión para ver este pago.'),
                  )
                  : SafeArea(
                    top: false,
                    child: RefreshIndicator(
                      onRefresh: _refresh,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                        children: [
                          if (state.busy && availability == null) ...[
                            const EmptyLegSkeleton(),
                            const SizedBox(height: 12),
                            const EmptyLegSkeleton(),
                          ] else if (state.busy)
                            const LinearProgressIndicator(),
                          if (availability != null) ...[
                            if (availability.paymentMode == 'test') ...[
                              const _TestPaymentBanner(),
                              const SizedBox(height: 10),
                            ],
                            _JourneyProgress(
                              financialStatus: availability.financialStatus,
                              contractComplete:
                                  contractState?.bookingId ==
                                      widget.bookingId &&
                                  contractState?.signed == true &&
                                  contractState?.signedAt != null,
                              depositPercent:
                                  bookingSnapshot?.amounts.depositPercent,
                            ),
                            _EconomicCard(
                              availability: availability,
                              booking: bookingSnapshot,
                              isFullyPaid: isFullyPaid,
                            ),
                            if (!availability.passengersComplete &&
                                !isFullyPaid)
                              const _PaymentNotice(
                                text:
                                    'Completa los datos de los pasajeros desde el detalle de la reservación antes de pagar.',
                              ),
                            if (active == null &&
                                latestPayment?.status == 'failed')
                              const _PaymentNotice(
                                text:
                                    'El último pago no se completó. Puedes volver a intentarlo si Laravel mantiene una opción disponible.',
                              ),
                            if (active == null &&
                                latestPayment?.status == 'cancelled')
                              const _PaymentNotice(
                                text:
                                    'El intento anterior fue cancelado. Consulta las opciones disponibles para continuar.',
                              ),
                            if (active != null)
                              _ActivePaymentCard(
                                active: active,
                                busy: state.busy,
                                canRecover: state.canRecoverPayment,
                                onVerify:
                                    () => state.reconcile(
                                      widget.bookingId,
                                      active.id,
                                    ),
                                onContinue:
                                    () => state.recoverActiveAttempt(
                                      widget.bookingId,
                                    ),
                              )
                            else if (active == null && holdExpired)
                              const _PaymentNotice(
                                text:
                                    'El apartado venció y ya no admite pagos nuevos. Actualiza el estado o consulta Empty Legs disponibles.',
                              )
                            else if (!isFullyPaid &&
                                availability.actions.isNotEmpty)
                              _AuthorizedPaymentActions(
                                availability: availability,
                                busy: state.busy,
                                canPresent: state.paymentSheetConfigured,
                                onPay: _handlePay,
                              )
                            else if (!isFullyPaid &&
                                paymentUnavailableMessage != null &&
                                (availability.unavailableReasons.isNotEmpty ||
                                    availability.actions.isNotEmpty ||
                                    !state.paymentsEnabled))
                              _PaymentNotice(text: paymentUnavailableMessage),
                            if (depositConfirmed)
                              _ContractNextStepCard(
                                bookingId: widget.bookingId,
                                account: widget.account,
                                booking: bookingSnapshot,
                                onOpen: _openContract,
                                onRefresh:
                                    () => context
                                        .read<EmptyLegContractProvider>()
                                        .refresh(widget.bookingId),
                              ),
                          ],
                          if (state.errorMessage case final String error)
                            _PaymentNotice(
                              text: error,
                              onRetry: state.busy ? null : _refresh,
                            ),
                          if (state.statusMessage case final String message)
                            _PaymentNotice(text: message),
                          const SizedBox(height: 4),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              onPressed:
                                  () => openEmptyLegPaymentHistory(
                                    context,
                                    bookingId: widget.bookingId,
                                    account: widget.account,
                                  ),
                              icon: const Icon(Icons.receipt_long_outlined),
                              label: const Text('Ver historial de pagos'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
        ),
      ),
    );
  }
}

class _JourneyProgress extends StatelessWidget {
  const _JourneyProgress({
    required this.financialStatus,
    required this.contractComplete,
    required this.depositPercent,
  });

  final String financialStatus;
  final bool contractComplete;
  final int? depositPercent;

  @override
  Widget build(BuildContext context) {
    final steps = emptyLegJourneySteps(
      financialStatus: financialStatus,
      contractComplete: contractComplete,
    );
    final labels = [
      depositPercent == null ? 'Anticipo' : 'Anticipo ($depositPercent%)',
      'Contrato',
      'Saldo pendiente',
    ];
    const icons = [
      Icons.airplane_ticket_outlined,
      Icons.description_outlined,
      Icons.payments_outlined,
    ];
    return _PaymentCard(
      title: 'Tu viaje',
      children: [
        Text(
          emptyLegFinancialStatusLabel(financialStatus),
          style: const TextStyle(
            color: ClientThemeColors.accent,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < labels.length; i++) ...[
              Expanded(
                flex: 3,
                child: Column(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color:
                            steps[i].status ==
                                    EmptyLegJourneyStepStatus.complete
                                ? ClientThemeColors.accent
                                : ClientThemeColors.darkCardSoft,
                        border: Border.all(
                          color:
                              steps[i].status ==
                                      EmptyLegJourneyStepStatus.active
                                  ? ClientThemeColors.accent
                                  : steps[i].status ==
                                      EmptyLegJourneyStepStatus.complete
                                  ? ClientThemeColors.accent
                                  : Colors.white.withValues(alpha: .34),
                          width:
                              steps[i].status ==
                                      EmptyLegJourneyStepStatus.active
                                  ? 1.6
                                  : 1,
                        ),
                      ),
                      child: Icon(
                        steps[i].status == EmptyLegJourneyStepStatus.complete
                            ? Icons.check_rounded
                            : icons[i],
                        size: 19,
                        color:
                            steps[i].status ==
                                    EmptyLegJourneyStepStatus.complete
                                ? ClientThemeColors.textOnAccent
                                : steps[i].status ==
                                    EmptyLegJourneyStepStatus.active
                                ? ClientThemeColors.accent
                                : Colors.white,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      labels[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight:
                            steps[i].status == EmptyLegJourneyStepStatus.pending
                                ? FontWeight.w500
                                : FontWeight.w700,
                        color:
                            steps[i].status == EmptyLegJourneyStepStatus.active
                                ? ClientThemeColors.accent
                                : steps[i].status ==
                                    EmptyLegJourneyStepStatus.complete
                                ? ClientThemeColors.text
                                : Colors.white.withValues(alpha: .68),
                      ),
                    ),
                  ],
                ),
              ),
              if (i < labels.length - 1)
                Expanded(
                  flex: 2,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 18),
                    child: Container(
                      height: 1,
                      color:
                          steps[i].status == EmptyLegJourneyStepStatus.complete
                              ? ClientThemeColors.accent.withValues(alpha: .72)
                              : Colors.white.withValues(alpha: .2),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ],
    );
  }
}

enum EmptyLegJourneyStepStatus { pending, active, complete }

class EmptyLegJourneyStep {
  const EmptyLegJourneyStep(this.status);

  final EmptyLegJourneyStepStatus status;
}

List<EmptyLegJourneyStep> emptyLegJourneySteps({
  required String financialStatus,
  required bool contractComplete,
}) {
  final depositComplete = const {
    'partially_paid',
    'paid',
  }.contains(financialStatus);
  final liquidationComplete = financialStatus == 'paid';
  final activeIndex =
      !depositComplete
          ? 0
          : !contractComplete
          ? 1
          : !liquidationComplete
          ? 2
          : 3;
  final complete = [depositComplete, contractComplete, liquidationComplete];
  return List.generate(
    3,
    (index) => EmptyLegJourneyStep(
      complete[index]
          ? EmptyLegJourneyStepStatus.complete
          : index == activeIndex
          ? EmptyLegJourneyStepStatus.active
          : EmptyLegJourneyStepStatus.pending,
    ),
  );
}

class _EconomicCard extends StatelessWidget {
  const _EconomicCard({
    required this.availability,
    required this.booking,
    required this.isFullyPaid,
  });
  final EmptyLegPaymentAvailability availability;
  final EmptyLegBooking? booking;
  final bool isFullyPaid;

  @override
  Widget build(BuildContext context) {
    final progress = emptyLegPaidProgress(
      availability.totalMinor,
      availability.paidMinor,
      availability.refundedMinor,
    );
    final partial =
        availability.financialStatus == 'partially_paid' && !isFullyPaid;
    return _PaymentCard(
      title: 'Resumen de pago',
      children: [
        if (!isFullyPaid)
          _PaymentRow(
            'Total del viaje',
            emptyLegPaymentAmount(
              availability.totalMinor,
              availability.currency,
            ),
          ),
        if (!isFullyPaid && availability.actions['deposit'] != null)
          _PaymentRow(
            'Anticipo autorizado',
            emptyLegPaymentAmount(
              availability.actions['deposit']!.amountMinor,
              availability.currency,
            ),
          ),
        _PaymentRow(
          isFullyPaid ? 'Total pagado' : 'Pagado',
          emptyLegPaymentAmount(availability.paidMinor, availability.currency),
          valueColor: isFullyPaid ? const Color(0xFF65C98C) : null,
        ),
        const SizedBox(height: 5),
        LinearProgressIndicator(
          value: progress,
          minHeight: 5,
          backgroundColor: ClientThemeColors.darkCardSoft,
          valueColor: AlwaysStoppedAnimation(
            isFullyPaid ? const Color(0xFF65C98C) : ClientThemeColors.accent,
          ),
          borderRadius: BorderRadius.circular(5),
        ),
        const SizedBox(height: 4),
        Text('${(progress * 100).round()}% pagado'),
        _PaymentRow(
          'Saldo pendiente',
          emptyLegPaymentAmount(
            availability.outstandingMinor,
            availability.currency,
          ),
          valueColor:
              isFullyPaid ? const Color(0xFF65C98C) : ClientThemeColors.accent,
        ),
        if (partial && availability.outstandingMinor > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Te falta pagar ${emptyLegPaymentAmount(availability.outstandingMinor, availability.currency)}.',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        if (availability.refundedMinor > 0)
          _PaymentRow(
            'Reembolsado',
            emptyLegPaymentAmount(
              availability.refundedMinor,
              availability.currency,
            ),
          ),
      ],
    );
  }
}

class _AuthorizedPaymentActions extends StatelessWidget {
  const _AuthorizedPaymentActions({
    required this.availability,
    required this.busy,
    required this.canPresent,
    required this.onPay,
  });
  final EmptyLegPaymentAvailability availability;
  final bool busy, canPresent;
  final ValueChanged<String> onPay;

  @override
  Widget build(BuildContext context) {
    final entries =
        availability.actions.entries.toList()..sort(
          (a, b) => _actionPriority(a.key).compareTo(_actionPriority(b.key)),
        );
    return _PaymentCard(
      title: 'Siguiente paso',
      children: [
        for (var i = 0; i < entries.length; i++) ...[
          if (i > 0) const SizedBox(height: 7),
          if (i == 0)
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: ClientThemeColors.accent,
                foregroundColor: ClientThemeColors.textOnAccent,
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed:
                  busy || !availability.passengersComplete || !canPresent
                      ? null
                      : () => onPay(entries[i].key),
              icon: const Icon(Icons.lock_outline_rounded),
              label: Text(
                '${emptyLegPaymentActionLabel(entries[i].key)} · '
                '${emptyLegPaymentAmount(entries[i].value.amountMinor, availability.currency)}',
              ),
            )
          else
            OutlinedButton.icon(
              onPressed:
                  busy || !availability.passengersComplete || !canPresent
                      ? null
                      : () => onPay(entries[i].key),
              icon: const Icon(Icons.payments_outlined),
              label: Text(
                '${emptyLegPaymentActionLabel(entries[i].key)} · '
                '${emptyLegPaymentAmount(entries[i].value.amountMinor, availability.currency)}',
              ),
            ),
        ],
      ],
    );
  }
}

String emptyLegPaymentActionLabel(String purpose) => switch (purpose) {
  'deposit' => 'Pagar apartado',
  'balance' => 'Pagar liquidación',
  'full' => 'Pagar total',
  _ => 'Continuar al pago',
};

int _actionPriority(String purpose) => switch (purpose) {
  'deposit' => 0,
  'balance' => 1,
  'full' => 2,
  _ => 3,
};

class _ActivePaymentCard extends StatelessWidget {
  const _ActivePaymentCard({
    required this.active,
    required this.busy,
    required this.canRecover,
    required this.onVerify,
    required this.onContinue,
  });
  final EmptyLegPaymentAttempt active;
  final bool busy, canRecover;
  final VoidCallback onVerify, onContinue;

  @override
  Widget build(BuildContext context) {
    final requiresAction = active.status == 'requires_action';
    return _PaymentCard(
      title:
          requiresAction
              ? 'Tu pago está listo para continuar'
              : 'Pago en proceso',
      children: [
        _PaymentRow(
          'Importe',
          emptyLegPaymentAmount(active.amountRequestedMinor, active.currency),
        ),
        if (active.amountReceivedMinor > 0)
          _PaymentRow(
            'Recibido',
            emptyLegPaymentAmount(
              active.amountReceivedMinor,
              active.amountReceivedCurrency.isEmpty
                  ? active.currency
                  : active.amountReceivedCurrency,
            ),
          ),
        const SizedBox(height: 4),
        if (requiresAction && canRecover)
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: ClientThemeColors.accent,
              foregroundColor: ClientThemeColors.textOnAccent,
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: busy ? null : onContinue,
            icon: const Icon(Icons.lock_open_rounded),
            label: const Text('Continuar pago'),
          ),
        if (active.isActive)
          OutlinedButton.icon(
            onPressed: busy ? null : onVerify,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Verificar estado'),
          ),
      ],
    );
  }
}

class _ContractNextStepCard extends StatefulWidget {
  const _ContractNextStepCard({
    required this.bookingId,
    required this.account,
    required this.booking,
    required this.onOpen,
    required this.onRefresh,
  });

  final int bookingId;
  final String account;
  final EmptyLegBooking? booking;
  final VoidCallback onOpen;
  final VoidCallback onRefresh;

  @override
  State<_ContractNextStepCard> createState() => _ContractNextStepCardState();
}

class _ContractNextStepCardState extends State<_ContractNextStepCard> {
  Future<void> _requestCancellation(EmptyLegContractProvider provider) async {
    final controller = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder:
          (dialogContext) => AlertDialog(
            title: const Text('Solicitar cancelación'),
            content: TextField(
              controller: controller,
              minLines: 3,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: 'Motivo (10 caracteres mínimo)',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Volver'),
              ),
              FilledButton(
                onPressed:
                    () => Navigator.pop(dialogContext, controller.text.trim()),
                child: const Text('Enviar solicitud'),
              ),
            ],
          ),
    );
    controller.dispose();
    if (reason == null || reason.length < 10 || !mounted) return;
    await provider.requestCancellation(widget.bookingId, reason);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          context.read<EmptyLegContractProvider>().refresh(widget.bookingId),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => Consumer<EmptyLegContractProvider>(
    builder: (context, provider, _) {
      final state =
          provider.state?.bookingId == widget.bookingId ? provider.state : null;
      final cancellation = provider.cancellation;
      final cancellationStatus = cancellation?['status']?.toString();
      final cancellationLabels = <String, String>{
        'pending_policy': 'Cancelación pendiente de política aprobada',
        'pending_approval': 'Devolución solicitada, en revisión',
        'refund_processing': 'Devolución en proceso',
        'review_required': 'Devolución pendiente de revisión administrativa',
        'declined': 'Solicitud de cancelación rechazada',
        'cancelled': 'Reservación cancelada',
      };
      final text =
          state?.signed == true
              ? 'Tu documentación está completa.'
              : state?.signatureStatus == 'signing'
              ? 'La firma está en proceso. Espera la confirmación del proveedor de firma.'
              : const {'sent', 'delivered'}.contains(state?.signatureStatus)
              ? 'El contrato está pendiente de firma. Laravel confirmará el resultado.'
              : state?.signatureStatus == 'declined'
              ? 'El contrato fue rechazado. El saldo permanece bloqueado y la devolución requiere revisión administrativa.'
              : state?.templatePending == true
              ? 'Tu anticipo está confirmado. Estamos preparando la documentación contractual de tu viaje.'
              : state?.actions.viewDocument == true
              ? 'Tu contrato está disponible para consulta.'
              : state?.actions.generate == true
              ? 'El anticipo está confirmado. Continúa con la documentación antes de liquidar el saldo.'
              : 'El anticipo está confirmado. Consulta el estado de la documentación antes de liquidar el saldo.';
      return _PaymentCard(
        title: 'Contrato de mi vuelo',
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.verified_user_outlined,
                color: ClientThemeColors.accent,
              ),
              const SizedBox(width: 9),
              Expanded(child: Text(text)),
            ],
          ),
          if (provider.loading && state == null) ...[
            const SizedBox(height: 9),
            const LinearProgressIndicator(),
          ],
          if (provider.error != null && state != null) ...[
            const SizedBox(height: 6),
            Text(
              provider.error!,
              style: const TextStyle(color: ClientThemeColors.muted),
            ),
          ],
          if (state?.reasons.isNotEmpty == true) ...[
            const SizedBox(height: 7),
            Text(
              _emptyLegContractReason([
                ...state!.reasons,
                ...state.signingReasons,
              ]),
              style: const TextStyle(color: ClientThemeColors.muted),
            ),
          ],
          if (state?.signatureStatus == 'declined') ...[
            const SizedBox(height: 8),
            if (cancellation != null) ...[
              Text(
                cancellationLabels[cancellationStatus] ??
                    'Estado: $cancellationStatus',
              ),
              if (cancellation['refund_status'] != null)
                Text(
                  'Devolución: ${switch (cancellation['refund_status']) {
                    'succeeded' => 'completada',
                    'pending' || 'processing' => 'en proceso',
                    'failed' => 'pendiente de revisión',
                    _ => 'en revisión',
                  }}',
                ),
              if (cancellation['approved_refund_minor'] is num)
                Text(
                  'Importe confirmado por Laravel: ${emptyLegPaymentAmount((cancellation['approved_refund_minor'] as num).toInt(), cancellation['currency']?.toString() ?? 'MXN')}',
                ),
              if (cancellation['refund_status'] != 'succeeded')
                const Text(
                  'La devolución no se mostrará como completada hasta que Laravel confirme el resultado de Stripe.',
                ),
            ] else
              FilledButton.tonalIcon(
                onPressed:
                    provider.cancellationRequesting
                        ? null
                        : () => _requestCancellation(provider),
                icon:
                    provider.cancellationRequesting
                        ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                        : const Icon(Icons.request_quote_outlined),
                label: const Text('Solicitar cancelación'),
              ),
            if (provider.message != null) Text(provider.message!),
          ],
          const SizedBox(height: 9),
          TextButton.icon(
            onPressed: provider.loading ? null : widget.onRefresh,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Actualizar estado del contrato'),
          ),
          FilledButton.tonalIcon(
            onPressed: widget.onOpen,
            icon: const Icon(Icons.description_outlined),
            label: Text(
              state?.actions.sign == true
                  ? 'Leer y firmar contrato'
                  : state?.actions.downloadSignedDocument == true
                  ? 'Consultar contrato firmado'
                  : const {
                    'signing',
                    'sent',
                    'delivered',
                  }.contains(state?.signatureStatus)
                  ? 'Consultar estado de firma'
                  : state?.actions.generate == true ||
                      state?.actions.viewDocument == true
                  ? 'Consultar contrato'
                  : 'Consultar estado contractual',
            ),
          ),
        ],
      );
    },
  );
}

Future<void> openEmptyLegPaymentHistory(
  BuildContext context, {
  required int bookingId,
  required String account,
}) async {
  final auth = context.read<AuthProvider>();
  if (!auth.isAuthenticated ||
      auth.role != AppUserRole.client ||
      auth.user?.id != account) {
    return;
  }
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      settings: const RouteSettings(
        name: '/cliente/empty-legs/historial-pagos',
      ),
      builder:
          (_) => _EmptyLegPaymentHistoryScreen(
            bookingId: bookingId,
            account: account,
          ),
    ),
  );
}

class _EmptyLegPaymentHistoryScreen extends StatefulWidget {
  const _EmptyLegPaymentHistoryScreen({
    required this.bookingId,
    required this.account,
  });
  final int bookingId;
  final String account;

  @override
  State<_EmptyLegPaymentHistoryScreen> createState() =>
      _EmptyLegPaymentHistoryScreenState();
}

class _EmptyLegPaymentHistoryScreenState
    extends State<_EmptyLegPaymentHistoryScreen> {
  bool get _valid {
    final auth = context.read<AuthProvider>();
    return auth.isAuthenticated &&
        auth.role == AppUserRole.client &&
        auth.user?.id == widget.account;
  }

  @override
  void initState() {
    super.initState();
    final payments = context.read<EmptyLegPaymentProvider>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_valid) unawaited(payments.refreshHistory(widget.bookingId));
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final valid =
        auth.isAuthenticated &&
        auth.role == AppUserRole.client &&
        auth.user?.id == widget.account;
    final payments = context.watch<EmptyLegPaymentProvider>();
    final history =
        payments.bookingId == widget.bookingId ? payments.history : null;
    return Theme(
      data: EmptyLegDesignTokens.theme(AppTheme.darkTheme),
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Historial de pagos'),
          actions: [
            IconButton(
              tooltip: 'Actualizar historial',
              onPressed:
                  !valid || payments.busy
                      ? null
                      : () => payments.refreshHistory(widget.bookingId),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body:
            !valid
                ? const Center(
                  child: Text('Inicia sesión para consultar los movimientos.'),
                )
                : RefreshIndicator(
                  onRefresh: () => payments.refreshHistory(widget.bookingId),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                    children: [
                      if (payments.busy && history == null)
                        const EmptyLegSkeleton(),
                      if (payments.errorMessage case final String message)
                        _PaymentNotice(
                          text: message,
                          onRetry:
                              () => payments.refreshHistory(widget.bookingId),
                        ),
                      if (history != null && history.payments.isEmpty)
                        const _PaymentNotice(
                          text:
                              'Aún no tienes movimientos registrados para este viaje.',
                        ),
                      for (final payment
                          in history?.payments ??
                              const <EmptyLegPaymentAttempt>[])
                        _PaymentHistoryMovement(payment: payment),
                    ],
                  ),
                ),
      ),
    );
  }
}

class _PaymentHistoryMovement extends StatelessWidget {
  const _PaymentHistoryMovement({required this.payment});
  final EmptyLegPaymentAttempt payment;

  @override
  Widget build(BuildContext context) {
    final label = switch (payment.purpose) {
      'deposit' => 'Anticipo',
      'balance' => 'Pago de saldo',
      'full' => 'Pago total',
      _ => 'Movimiento de pago',
    };
    final status = switch (payment.status) {
      'succeeded' => 'Pago recibido',
      'processing' || 'pending' || 'requires_action' => 'En verificación',
      'failed' => 'No completado',
      'cancelled' => 'Cancelado',
      _ => 'Pendiente',
    };
    return _PaymentCard(
      title: label,
      children: [
        Text(
          emptyLegPaymentAmount(payment.amountRequestedMinor, payment.currency),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        Text(
          '${payment.createdAt == null ? 'Fecha no disponible' : emptyLegDate(payment.createdAt, 'UTC')} · $status',
          style: const TextStyle(
            color: EmptyLegDesignTokens.textSecondary,
            fontSize: 12,
          ),
        ),
        for (final refund in payment.refunds)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    switch (refund.status) {
                      'succeeded' => 'Devolución completada',
                      'pending' || 'processing' => 'Devolución en proceso',
                      _ => 'Devolución',
                    },
                    style: const TextStyle(
                      color: EmptyLegDesignTokens.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ),
                Text(
                  emptyLegPaymentAmount(refund.amountMinor, refund.currency),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

String emptyLegBookingStatusLabel(String status) => switch (status) {
  'held' => 'Apartado temporal',
  'confirmed' => 'Reservación confirmada',
  'expired' => 'Apartado vencido',
  'cancelled' => 'Apartado cancelado',
  _ => 'Estado actualizado',
};

String emptyLegFinancialStatusLabel(String status) => switch (status) {
  'unpaid' => 'Pendiente de pago',
  'processing' => 'Pago en procesamiento',
  'partially_paid' => 'Anticipo recibido',
  'paid' => 'Liquidado',
  'refund_pending' => 'Reembolso en proceso',
  'partially_refunded' => 'Reembolso parcial',
  'refunded' => 'Reembolsado',
  'review_required' => 'Pago en revisión',
  _ => 'Estado actualizado',
};

String? emptyLegPaymentUnavailableMessage(
  List<String> reasons, {
  required bool paymentsEnabled,
  required bool sheetConfigured,
}) {
  if (reasons.contains('contract_signature_required')) {
    return 'Para realizar la liquidación de tu vuelo, primero debes leer y firmar el contrato.';
  }
  if (reasons.contains('stripe_test_secret_required') ||
      reasons.contains('stripe_test_publishable_key_required') ||
      reasons.contains('stripe_webhook_secret_required') ||
      reasons.contains('stripe_live_secret_required') ||
      reasons.contains('stripe_live_publishable_key_required')) {
    return 'La configuración de pagos de este entorno todavía no está disponible.';
  }
  if (reasons.any((reason) => reason.startsWith('stripe_')) ||
      (paymentsEnabled && !sheetConfigured)) {
    return 'El pago en línea no está disponible por el momento. Inténtalo más tarde.';
  }
  if (!paymentsEnabled) {
    return 'Los pagos en línea están temporalmente deshabilitados.';
  }
  if (reasons.contains('test_payments_disabled')) {
    return 'Los pagos de prueba están temporalmente deshabilitados para esta reservación.';
  }
  if (reasons.contains('approved_terms_unavailable')) {
    return 'El apartado no está disponible porque todavía no hay términos aprobados para esta reservación.';
  }
  if (reasons.contains('terms_acceptance_required')) {
    return 'Lee y acepta los términos aprobados para continuar con el apartado.';
  }
  if (reasons.contains('bookings_disabled')) {
    return 'Las reservaciones están temporalmente deshabilitadas.';
  }
  if (reasons.contains('hold_expired') ||
      reasons.contains('balance_deadline_passed')) {
    return 'El plazo para realizar este pago terminó.';
  }
  if (reasons.contains('passengers_incomplete')) {
    return 'Completa los datos de los pasajeros para continuar.';
  }
  if (reasons.contains('payment_attempt_in_progress')) {
    return 'Hay un pago en proceso. Actualiza su estado antes de continuar.';
  }
  if (reasons.contains('financial_review_required')) {
    return 'Este pago está en revisión. No inicies otro intento.';
  }
  if (reasons.contains('publication_unavailable')) {
    return 'Este vuelo ya no está disponible para pago.';
  }
  if (reasons.contains('amount_below_or_above_stripe_limit')) {
    return 'El importe autorizado no se puede procesar en línea.';
  }
  if (reasons.isEmpty) return 'No hay pagos pendientes para esta reservación.';
  return 'No hay una opción de pago disponible para el estado actual de tu reservación.';
}

String _emptyLegContractReason(List<String> reasons) {
  if (reasons.contains('approved_template_unavailable')) {
    return 'La plantilla contractual aprobada aún no está disponible.';
  }
  if (reasons.contains('test_booking_contracts_disabled')) {
    return 'La documentación de prueba todavía no está disponible. Vuelve a consultar en un momento.';
  }
  if (reasons.contains('demo_database_identity_unverified')) {
    return 'La documentación de prueba todavía no está disponible. Vuelve a consultar en un momento.';
  }
  if (reasons.contains('test_financial_scope_unverified')) {
    return 'La documentación de prueba todavía no está disponible. Vuelve a consultar en un momento.';
  }
  if (reasons.contains('test_signature_disabled')) {
    return 'La firma no está habilitada para esta reservación de prueba.';
  }
  if (reasons.contains('docusign_test_unavailable')) {
    return 'La firma electrónica de prueba no está configurada.';
  }
  if (reasons.contains('docusign_live_unavailable')) {
    return 'La firma electrónica no está disponible para esta reservación.';
  }
  if (reasons.contains('docusign_test_webhook_unavailable')) {
    return 'La confirmación de firma electrónica no está disponible por el momento.';
  }
  if (reasons.contains('docusign_live_webhook_unavailable')) {
    return 'La confirmación de firma electrónica no está disponible por el momento.';
  }
  if (reasons.contains('document_integrity_invalid')) {
    return 'El documento requiere revisión antes de abrirlo o firmarlo.';
  }
  if (reasons.contains('booking_not_confirmed')) {
    return 'La reservación todavía no cumple las condiciones para generar el contrato.';
  }
  if (reasons.contains('deposit_not_confirmed')) {
    return 'Laravel aún no confirma el anticipo necesario para preparar el contrato.';
  }
  if (reasons.contains('payment_scope_mismatch')) {
    return 'El pago requiere una revisión antes de preparar el contrato.';
  }
  return 'Laravel todavía no autoriza una acción contractual. Actualiza el estado para consultar cambios.';
}

class _TestPaymentBanner extends StatelessWidget {
  const _TestPaymentBanner();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    decoration: BoxDecoration(
      color: EmptyLegDesignTokens.warning.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(EmptyLegDesignTokens.radiusSmall),
      border: Border.all(
        color: EmptyLegDesignTokens.warning.withValues(alpha: .5),
      ),
    ),
    child: const Row(
      children: [
        Icon(
          Icons.science_outlined,
          size: 18,
          color: EmptyLegDesignTokens.warning,
        ),
        SizedBox(width: 8),
        Expanded(
          child: Text(
            'MODO DE PRUEBA — No se realizará un cargo real.',
            style: TextStyle(
              color: EmptyLegDesignTokens.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );
}

String emptyLegPaymentStatusLabel(String status) => switch (status) {
  'creating' => 'Preparando',
  'pending' => 'Pendiente',
  'requires_action' => 'Confirma el pago para completar tu reservación.',
  'processing' => 'En procesamiento',
  'succeeded' => 'Confirmado',
  'failed' => 'No completado',
  'cancelled' => 'Cancelado',
  _ => 'En revisión',
};

String emptyLegRefundStatusLabel(String status) => switch (status) {
  'pending' || 'requested' => 'Pendiente',
  'processing' => 'En proceso',
  'succeeded' || 'completed' => 'Completado',
  'failed' => 'No completado',
  'cancelled' || 'canceled' => 'Cancelado',
  'review_required' => 'Pendiente de revisión',
  _ => 'Estado actualizado',
};

class _PaymentCard extends StatelessWidget {
  const _PaymentCard({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => EmptyLegPanel(
    child: Padding(
      padding: const EdgeInsets.all(2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    ),
  );
}

class _PaymentRow extends StatelessWidget {
  const _PaymentRow(this.label, this.value, {this.valueColor});
  final String label, value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(fontWeight: FontWeight.w600, color: valueColor),
          ),
        ),
      ],
    ),
  );
}

class _PaymentNotice extends StatelessWidget {
  const _PaymentNotice({required this.text, this.onRetry});
  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => EmptyLegPanel(
    padding: const EdgeInsets.all(14),
    child: Padding(
      padding: const EdgeInsets.all(2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline_rounded,
                color: context.clientPalette.accent,
              ),
              const SizedBox(width: 9),
              Expanded(child: Text(text)),
            ],
          ),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              child: const Text('Consultar de nuevo'),
            ),
        ],
      ),
    ),
  );
}
