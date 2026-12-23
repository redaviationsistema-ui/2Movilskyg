import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  bool _lastObservedFullyPaid = false;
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
    if (state.availability?.financialStatus == 'paid') {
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
    final wasPaid =
        current?.bookingId == widget.bookingId &&
        current?.financialStatus == 'paid' &&
        current!.outstandingMinor <= 0;
    await payments.pay(widget.bookingId, purpose);
    if (_valid && !wasPaid) await _observePaymentState(payments);
  }

  Future<void> _observePaymentState(EmptyLegPaymentProvider payments) async {
    final current = payments.availability;
    if (current?.bookingId != widget.bookingId) return;
    final fullyPaid =
        current?.financialStatus == 'paid' && current!.outstandingMinor <= 0;
    if (_observedBookingId != widget.bookingId) {
      _observedBookingId = widget.bookingId;
      _lastObservedFullyPaid = fullyPaid;
      return;
    }
    final justSettled = !_lastObservedFullyPaid && fullyPaid;
    _lastObservedFullyPaid = fullyPaid;
    if (justSettled) await _openContractAfterSettlement();
  }

  Future<void> _openContractAfterSettlement() async {
    if (_autoContractNavigationStarted || !_valid) return;
    final contracts = context.read<EmptyLegContractProvider>();
    final messenger = ScaffoldMessenger.of(context);
    await contracts.refresh(widget.bookingId);
    if (!_valid) return;
    final contract = contracts.state;
    final authorized =
        contract?.actions.generate == true ||
        contract?.actions.viewDocument == true ||
        contract?.signed == true;
    if (!authorized) return;
    _autoContractNavigationStarted = true;
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'Tu viaje está totalmente pagado. Abriremos la documentación.',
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
    final isDepositReceived =
        availability?.financialStatus == 'partially_paid' &&
        availability!.paidMinor > 0 &&
        availability.outstandingMinor > 0;
    final isProcessing =
        availability?.financialStatus == 'processing' ||
        (active != null &&
            const {
              'creating',
              'pending',
              'processing',
            }.contains(active.status));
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
          title: const Text('Pago de tu viaje'),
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
                              bookingStatus: availability.bookingStatus,
                              contractComplete:
                                  contractState?.bookingId ==
                                      widget.bookingId &&
                                  (contractState?.signed == true ||
                                      contractState?.signedDocumentAvailable ==
                                          true),
                            ),
                            if (bookingSnapshot != null)
                              _ItineraryCard(
                                booking: bookingSnapshot,
                                onCopyFolio: () async {
                                  final folio = bookingSnapshot.folio;
                                  if (folio == null || folio.isEmpty) return;
                                  await Clipboard.setData(
                                    ClipboardData(text: folio),
                                  );
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Folio copiado'),
                                      duration: Duration(seconds: 2),
                                    ),
                                  );
                                },
                              ),
                            _PaymentStatusCard(
                              financialStatus: availability.financialStatus,
                              bookingStatus: availability.bookingStatus,
                              isFullyPaid: isFullyPaid,
                              isDepositReceived: isDepositReceived,
                              isProcessing: isProcessing,
                              holdExpired: holdExpired,
                              balanceDueAt: availability.balanceDueAt,
                              expiresAt: availability.expiresAt,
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
                                paymentUnavailableMessage != null)
                              _PaymentNotice(text: paymentUnavailableMessage),
                            if (isFullyPaid)
                              _ContractNextStepCard(
                                bookingId: widget.bookingId,
                                account: widget.account,
                                booking: bookingSnapshot,
                                onOpen: _openContract,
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
                          _PaymentHistoryCard(
                            history: state.history,
                            error: state.historyErrorMessage,
                            busy: state.busy,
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

String _purposeLabel(String purpose) => switch (purpose) {
  'deposit' => 'Pagar anticipo',
  'full' => 'Pagar total',
  'balance' => 'Liquidar saldo',
  _ => 'Pago',
};

class _JourneyProgress extends StatelessWidget {
  const _JourneyProgress({
    required this.financialStatus,
    required this.bookingStatus,
    required this.contractComplete,
  });

  final String financialStatus;
  final String bookingStatus;
  final bool contractComplete;

  @override
  Widget build(BuildContext context) {
    final reserved = const {
      'held',
      'confirmed',
      'completed',
    }.contains(bookingStatus);
    final deposit = const {'partially_paid', 'paid'}.contains(financialStatus);
    final settled = financialStatus == 'paid';
    final complete = [reserved, deposit, settled, contractComplete];
    const labels = ['Apartado', 'Anticipo', 'Liquidación', 'Contrato'];
    final doneCount = complete.where((step) => step).length;
    return _PaymentCard(
      title: 'Tu viaje',
      children: [
        Row(
          children: [
            for (var i = 0; i < labels.length; i++)
              Expanded(
                child: Column(
                  children: [
                    Container(
                      width: 26,
                      height: 26,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color:
                            complete[i]
                                ? const Color(0xFF2E8B57)
                                : ClientThemeColors.darkCardSoft,
                        border: Border.all(
                          color:
                              complete[i]
                                  ? const Color(0xFF65C98C)
                                  : ClientThemeColors.border,
                        ),
                      ),
                      child: Icon(
                        complete[i] ? Icons.check_rounded : Icons.circle,
                        size: complete[i] ? 16 : 7,
                        color:
                            complete[i]
                                ? Colors.white
                                : ClientThemeColors.muted,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      labels[i],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: complete[i] ? FontWeight.w700 : null,
                        color:
                            complete[i]
                                ? ClientThemeColors.text
                                : ClientThemeColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 9),
        LinearProgressIndicator(
          value: doneCount / 4,
          minHeight: 4,
          backgroundColor: ClientThemeColors.darkCardSoft,
          valueColor: const AlwaysStoppedAnimation(ClientThemeColors.accent),
          borderRadius: BorderRadius.circular(4),
        ),
      ],
    );
  }
}

class _ItineraryCard extends StatelessWidget {
  const _ItineraryCard({required this.booking, required this.onCopyFolio});

  final EmptyLegBooking booking;
  final VoidCallback onCopyFolio;

  @override
  Widget build(BuildContext context) {
    final origin =
        booking.leg?.origin?.city ?? booking.leg?.origin?.name ?? 'Origen';
    final destination =
        booking.leg?.destination?.city ??
        booking.leg?.destination?.name ??
        'Destino';
    final departure = booking.leg?.departure;
    final folio = booking.folio?.trim();
    final shortFolio =
        folio == null || folio.isEmpty
            ? booking.id.toString()
            : folio.length > 12
            ? '${folio.substring(0, 8)}…${folio.substring(folio.length - 3)}'
            : folio;
    return _PaymentCard(
      title: 'Tu vuelo',
      children: [
        Text(
          '$origin → $destination',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 5),
        Wrap(
          spacing: 14,
          runSpacing: 4,
          children: [
            if (departure != null)
              _CompactDetail(
                icon: Icons.schedule_rounded,
                text: DateFormat(
                  'd MMM · HH:mm',
                  'es_MX',
                ).format(departure.toLocal()),
              ),
            _CompactDetail(
              icon: Icons.flight_takeoff_rounded,
              text: booking.leg?.aircraft?.model ?? 'Aeronave por confirmar',
            ),
            _CompactDetail(
              icon: Icons.people_alt_outlined,
              text:
                  '${booking.quantity} ${booking.quantity == 1 ? 'pasajero' : 'pasajeros'}',
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                'Folio · $shortFolio',
                style: const TextStyle(color: ClientThemeColors.muted),
              ),
            ),
            IconButton(
              onPressed: onCopyFolio,
              tooltip: 'Copiar folio completo',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.copy_rounded, size: 18),
            ),
          ],
        ),
      ],
    );
  }
}

class _CompactDetail extends StatelessWidget {
  const _CompactDetail({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 15, color: ClientThemeColors.accent),
      const SizedBox(width: 4),
      Text(text, style: const TextStyle(color: ClientThemeColors.muted)),
    ],
  );
}

class _PaymentStatusCard extends StatelessWidget {
  const _PaymentStatusCard({
    required this.financialStatus,
    required this.bookingStatus,
    required this.isFullyPaid,
    required this.isDepositReceived,
    required this.isProcessing,
    required this.holdExpired,
    required this.balanceDueAt,
    required this.expiresAt,
  });

  final String financialStatus, bookingStatus;
  final bool isFullyPaid, isDepositReceived, isProcessing, holdExpired;
  final DateTime? balanceDueAt, expiresAt;

  @override
  Widget build(BuildContext context) {
    final Color iconColor;
    final IconData icon;
    final String title;
    final String message;
    if (isFullyPaid) {
      iconColor = const Color(0xFF65C98C);
      icon = Icons.check_circle_rounded;
      title = '¡Tu viaje está totalmente pagado!';
      message = 'Tu reservación está confirmada. No tienes pagos pendientes.';
    } else if (isDepositReceived) {
      iconColor = const Color(0xFF65C98C);
      icon = Icons.check_circle_rounded;
      title = '¡Tu reservación está confirmada!';
      message = 'Hemos recibido tu anticipo.';
    } else if (isProcessing) {
      iconColor = ClientThemeColors.accent;
      icon = Icons.hourglass_top_rounded;
      title = 'Tu pago está en procesamiento';
      message = 'Estamos esperando la confirmación del servidor.';
    } else if (holdExpired || bookingStatus == 'expired') {
      iconColor = ClientThemeColors.muted;
      icon = Icons.event_busy_rounded;
      title = 'El apartado venció';
      message = 'Consulta con el equipo si todavía puedes continuar.';
    } else if (bookingStatus == 'cancelled') {
      iconColor = ClientThemeColors.muted;
      icon = Icons.event_busy_rounded;
      title = 'Reservación cancelada';
      message = 'Puedes revisar cualquier movimiento en el historial.';
    } else if (financialStatus == 'review_required') {
      iconColor = ClientThemeColors.accent;
      icon = Icons.support_agent_rounded;
      title = 'Tu pago está en revisión';
      message = 'No realices otro pago mientras revisamos el movimiento.';
    } else if (financialStatus == 'refunded') {
      iconColor = ClientThemeColors.muted;
      icon = Icons.currency_exchange_rounded;
      title = 'El pago fue reembolsado';
      message = 'Consulta el detalle del reembolso en el historial.';
    } else if (financialStatus == 'partially_refunded') {
      iconColor = ClientThemeColors.accent;
      icon = Icons.currency_exchange_rounded;
      title = 'Se procesó un reembolso parcial';
      message = 'Revisa el saldo actualizado y el detalle en el historial.';
    } else if (financialStatus == 'refund_pending') {
      iconColor = ClientThemeColors.accent;
      icon = Icons.hourglass_top_rounded;
      title = 'Tu reembolso está en proceso';
      message = 'Puedes consultar sus actualizaciones en el historial.';
    } else if (bookingStatus == 'confirmed') {
      iconColor = const Color(0xFF65C98C);
      icon = Icons.check_circle_rounded;
      title = 'Reservación confirmada';
      message = 'Consulta el saldo pendiente para ver el siguiente paso.';
    } else {
      iconColor = ClientThemeColors.accent;
      icon = Icons.lock_clock_rounded;
      title = 'Apartado temporal';
      message = 'Realiza tu anticipo para confirmar tu reservación.';
    }
    final dueAt = isFullyPaid ? null : balanceDueAt ?? expiresAt;
    return _PaymentCard(
      title: 'Estado actual',
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: iconColor, size: 25),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(message),
                  if (bookingStatus == 'held' &&
                      expiresAt != null &&
                      !holdExpired) ...[
                    const SizedBox(height: 4),
                    Text(
                      emptyLegTimeRemaining(expiresAt!, DateTime.now()),
                      style: const TextStyle(color: ClientThemeColors.muted),
                    ),
                  ] else if (dueAt != null && !isFullyPaid) ...[
                    const SizedBox(height: 4),
                    Text(
                      '${isDepositReceived ? 'Liquida antes del' : 'Apartado vigente hasta'} ${DateFormat('d MMM y · HH:mm', 'es_MX').format(dueAt.toLocal())}',
                      style: const TextStyle(color: ClientThemeColors.muted),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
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
  'deposit' => 'Pagar anticipo',
  'balance' => 'Liquidar saldo',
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
  });

  final int bookingId;
  final String account;
  final EmptyLegBooking? booking;
  final VoidCallback onOpen;

  @override
  State<_ContractNextStepCard> createState() => _ContractNextStepCardState();
}

class _ContractNextStepCardState extends State<_ContractNextStepCard> {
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
      final text =
          state?.signed == true
              ? 'Tu documentación está completa.'
              : state?.templatePending == true
              ? 'Tu viaje está totalmente pagado. La documentación contractual todavía no está disponible.'
              : state?.actions.viewDocument == true
              ? 'Tu contrato está disponible para consulta.'
              : state?.actions.generate == true
              ? 'Tu viaje está totalmente pagado. Continúa con la documentación.'
              : 'Tu viaje está totalmente pagado. Consulta el estado de la documentación.';
      return _PaymentCard(
        title: 'Siguiente paso · documentación',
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
          const SizedBox(height: 9),
          FilledButton.tonalIcon(
            onPressed: widget.onOpen,
            icon: const Icon(Icons.description_outlined),
            label: Text(
              state?.actions.generate == true ||
                      state?.actions.viewDocument == true
                  ? 'Continuar a documentación'
                  : 'Consultar estado contractual',
            ),
          ),
        ],
      );
    },
  );
}

class _PaymentHistoryCard extends StatelessWidget {
  const _PaymentHistoryCard({
    required this.history,
    required this.error,
    required this.busy,
  });
  final EmptyLegPaymentHistory? history;
  final String? error;
  final bool busy;

  @override
  Widget build(BuildContext context) => _PaymentCard(
    title: 'Movimientos',
    children: [
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.zero,
        title: Text(
          'Historial de pagos y devoluciones${history == null ? '' : ' · ${history!.payments.length}'}',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        children: [
          if (error != null)
            Text(error!)
          else if (history == null && busy)
            const LinearProgressIndicator()
          else if (history?.payments.isEmpty ?? true)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('Todavía no hay movimientos.'),
              ),
            )
          else
            for (final payment in history!.payments)
              _PaymentHistoryRow(payment: payment),
        ],
      ),
    ],
  );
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

class _PaymentHistoryRow extends StatelessWidget {
  const _PaymentHistoryRow({required this.payment});
  final EmptyLegPaymentAttempt payment;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${_purposeLabel(payment.purpose)} · ${emptyLegPaymentStatusLabel(payment.status)}',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        Text(
          '${emptyLegPaymentAmount(payment.amountRequestedMinor, payment.currency)} · ${payment.createdAt == null ? '' : DateFormat('d MMM y · HH:mm', 'es_MX').format(payment.createdAt!.toLocal())}',
        ),
        for (final refund in payment.refunds)
          Text(
            'Reembolso · ${emptyLegRefundStatusLabel(refund.status)} · ${emptyLegPaymentAmount(refund.amountMinor, refund.currency)}',
          ),
      ],
    ),
  );
}
