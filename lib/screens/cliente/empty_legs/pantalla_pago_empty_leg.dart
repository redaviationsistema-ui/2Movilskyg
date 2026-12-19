import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../models/empty_legs/empty_leg_payment.dart';
import '../../../core/app_theme.dart';
import '../../../providers/proveedor_autenticacion.dart';
import '../../../providers/proveedor_pagos_empty_legs.dart';
import '../tema_cliente.dart';
import 'empty_leg_components.dart';

String emptyLegPaymentAmount(int minor, String currency) {
  final whole = minor ~/ 100;
  final cents = (minor % 100).abs().toString().padLeft(2, '0');
  final formatted = NumberFormat.decimalPattern('es_MX').format(whole);
  return '$currency $formatted.$cents';
}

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
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  bool get _valid =>
      mounted && context.read<AuthProvider>().user?.id == widget.account;

  Future<void> _refresh() async {
    if (!_valid) return;
    final state = context.read<EmptyLegPaymentProvider>();
    await state.refresh(widget.bookingId);
    final active = state.currentPayment;
    if (_valid && active != null && active.isActive) {
      await state.reconcile(widget.bookingId, active.id);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  @override
  void dispose() {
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
    final availability = state.availability;
    final active = state.currentPayment ?? availability?.activeAttempt;
    final canPay = authAccount == widget.account;
    final theme = AppTheme.darkTheme;

    return Theme(
      data: theme.copyWith(
        appBarTheme: theme.appBarTheme.copyWith(
          backgroundColor: ClientThemeColors.bg,
          foregroundColor: ClientThemeColors.text,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
        scaffoldBackgroundColor: ClientThemeColors.bg,
      ),
      child: Scaffold(
        backgroundColor: ClientThemeColors.bg,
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
                  : RefreshIndicator(
                    onRefresh: _refresh,
                    child: ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        if (state.busy && availability == null) ...[
                          const EmptyLegSkeleton(),
                          const SizedBox(height: 12),
                          const EmptyLegSkeleton(),
                        ] else if (state.busy)
                          const LinearProgressIndicator(),
                        if (state.errorMessage case final String error)
                          _PaymentNotice(
                            text: error,
                            onRetry: state.busy ? null : _refresh,
                          ),
                        if (state.statusMessage case final String message)
                          _PaymentNotice(text: message),
                        if (state.bookingSnapshot case final booking?)
                          _PaymentCard(
                            title: 'Resumen de tu viaje',
                            children: [
                              _PaymentRow(
                                'Ruta',
                                '${booking.leg?.origin?.city ?? booking.leg?.origin?.name ?? '—'} → ${booking.leg?.destination?.city ?? booking.leg?.destination?.name ?? '—'}',
                              ),
                              if (booking.leg?.departure case final departure?)
                                _PaymentRow(
                                  'Fecha',
                                  DateFormat(
                                    'd MMM y · HH:mm',
                                    'es_MX',
                                  ).format(departure.toLocal()),
                                ),
                              _PaymentRow(
                                'Aeronave',
                                booking.leg?.aircraft?.model ?? '—',
                              ),
                              _PaymentRow(
                                'Pasajeros',
                                booking.quantity.toString(),
                              ),
                              _PaymentRow(
                                'Precio por pasajero',
                                emptyLegPaymentAmount(
                                  booking.amounts.unit,
                                  booking.amounts.currency,
                                ),
                              ),
                              _PaymentRow(
                                'Anticipo requerido · ${booking.amounts.depositPercent}%',
                                emptyLegPaymentAmount(
                                  booking.amounts.deposit,
                                  booking.amounts.currency,
                                ),
                              ),
                            ],
                          ),
                        if (availability != null && !state.paymentsEnabled)
                          const _PaymentNotice(
                            text:
                                'El pago en línea no está disponible por el momento.',
                          ),
                        if (availability != null &&
                            state.paymentsEnabled &&
                            !state.paymentSheetConfigured)
                          const _PaymentNotice(
                            text:
                                'El pago de prueba no está configurado para este entorno.',
                          ),
                        if (availability != null) ...[
                          _PaymentCard(
                            title: 'Resumen financiero',
                            children: [
                              EmptyLegStatusBadge(
                                label: availability.bookingStatus,
                              ),
                              const SizedBox(height: 12),
                            ],
                          ),
                          _PaymentCard(
                            title: 'Resumen de reservación',
                            children: [
                              _PaymentRow('Estado', availability.bookingStatus),
                              _PaymentRow(
                                'Estado financiero',
                                availability.financialStatus,
                              ),
                              _PaymentRow(
                                'Total pactado',
                                emptyLegPaymentAmount(
                                  availability.totalMinor,
                                  availability.currency,
                                ),
                              ),
                              _PaymentRow(
                                'Recibido',
                                emptyLegPaymentAmount(
                                  availability.paidMinor,
                                  availability.currency,
                                ),
                              ),
                              _PaymentRow(
                                'Devuelto',
                                emptyLegPaymentAmount(
                                  availability.refundedMinor,
                                  availability.currency,
                                ),
                              ),
                              _PaymentRow(
                                'Saldo pendiente',
                                emptyLegPaymentAmount(
                                  availability.outstandingMinor,
                                  availability.currency,
                                ),
                              ),
                              if (availability.expiresAt != null)
                                _PaymentRow(
                                  'Vigencia del apartado',
                                  DateFormat(
                                    'd MMM y · HH:mm',
                                    'es_MX',
                                  ).format(availability.expiresAt!.toLocal()),
                                ),
                              if (availability.balanceDueAt != null)
                                _PaymentRow(
                                  'Fecha límite del saldo',
                                  DateFormat('d MMM y · HH:mm', 'es_MX').format(
                                    availability.balanceDueAt!.toLocal(),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (!availability.passengersComplete)
                            const _PaymentNotice(
                              text:
                                  'Completa los datos de los pasajeros desde el detalle de la reservación antes de pagar.',
                            ),
                          if (availability.actions.isNotEmpty && active == null)
                            _PaymentCard(
                              title: 'Método de pago · Stripe',
                              children: [
                                const Text(
                                  'Elige un importe autorizado por el servidor. Stripe mostrará los métodos disponibles para esta cuenta.',
                                ),
                                for (final entry
                                    in availability.actions.entries)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: FilledButton.icon(
                                      style: FilledButton.styleFrom(
                                        backgroundColor:
                                            ClientThemeColors.accent,
                                        foregroundColor:
                                            ClientThemeColors.textOnAccent,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 14,
                                        ),
                                      ),
                                      onPressed:
                                          state.busy ||
                                                  !availability
                                                      .passengersComplete ||
                                                  !state.paymentSheetConfigured
                                              ? null
                                              : () => state.pay(
                                                widget.bookingId,
                                                entry.key,
                                              ),
                                      icon: const Icon(
                                        Icons.lock_outline_rounded,
                                      ),
                                      label: Text(
                                        'Pagar ${emptyLegPaymentAmount(entry.value.amountMinor, availability.currency)} · ${_purposeLabel(entry.key)}',
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          if (availability.actions.isEmpty && active == null)
                            _PaymentCard(
                              title: 'Pago no disponible',
                              children: [
                                for (final reason
                                    in availability.unavailableReasons)
                                  Text(_reasonLabel(reason)),
                              ],
                            ),
                        ],
                        if (active != null) ...[
                          const SizedBox(height: 12),
                          _PaymentCard(
                            title: 'Intento pendiente',
                            children: [
                              _PaymentRow(
                                'Tipo',
                                _purposeLabel(active.purpose),
                              ),
                              _PaymentRow(
                                'Estado',
                                _statusLabel(active.status),
                              ),
                              _PaymentRow(
                                'Importe solicitado',
                                emptyLegPaymentAmount(
                                  active.amountRequestedMinor,
                                  active.currency,
                                ),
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
                              if (active.isActive)
                                FilledButton.tonal(
                                  onPressed:
                                      state.busy
                                          ? null
                                          : () => state.reconcile(
                                            widget.bookingId,
                                            active.id,
                                          ),
                                  child: const Text(
                                    'Verificar con el servidor',
                                  ),
                                ),
                              if (active.isActive &&
                                  state.recoverableActiveAttempt &&
                                  state.paymentsEnabled)
                                OutlinedButton(
                                  onPressed:
                                      state.busy
                                          ? null
                                          : () => state.pay(
                                            widget.bookingId,
                                            active.purpose,
                                          ),
                                  child: const Text('Continuar este intento'),
                                ),
                              if (active.status == 'requires_action' &&
                                  !state.recoverableActiveAttempt &&
                                  state.canRecoverPayment)
                                OutlinedButton(
                                  onPressed:
                                      state.busy
                                          ? null
                                          : () => state.recoverActiveAttempt(
                                            widget.bookingId,
                                          ),
                                  child: const Text(
                                    'Recuperar intento de pago',
                                  ),
                                ),
                            ],
                          ),
                        ],
                        if (state.confirmedBooking case final booking?) ...[
                          const SizedBox(height: 12),
                          _PaymentCard(
                            title: 'Reservación confirmada',
                            children: [
                              Text('Folio · ${booking.folio ?? booking.id}'),
                              Text('Estado · ${booking.status.label}'),
                              _PaymentRow(
                                'Lugares',
                                booking.quantity.toString(),
                              ),
                              _PaymentRow(
                                'Total',
                                emptyLegPaymentAmount(
                                  booking.amounts.total,
                                  booking.amounts.currency,
                                ),
                              ),
                              if (booking.financial != null)
                                _PaymentRow(
                                  'Saldo pendiente',
                                  emptyLegPaymentAmount(
                                    booking.financial!.outstandingMinor,
                                    booking.amounts.currency,
                                  ),
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 12),
                        _PaymentCard(
                          title: 'Historial de pagos y devoluciones',
                          children: [
                            if (state.historyErrorMessage
                                case final String historyError)
                              Text(historyError)
                            else if (state.history != null &&
                                state.history!.payments.isEmpty)
                              const Text(
                                'Todavía no has realizado ningún pago.',
                              ),
                            if (state.history == null &&
                                state.historyErrorMessage == null &&
                                state.busy)
                              const LinearProgressIndicator(),
                            for (final payment
                                in state.history?.payments ?? const [])
                              _PaymentHistoryRow(payment: payment),
                          ],
                        ),
                      ],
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

String _statusLabel(String status) => switch (status) {
  'creating' => 'Preparando',
  'pending' => 'Pendiente',
  'requires_action' => 'Requiere autenticación o acción',
  'processing' => 'En procesamiento',
  'succeeded' => 'Recibido por Stripe',
  'failed' => 'No completado',
  'cancelled' => 'Cancelado',
  _ => 'En revisión',
};

String _refundStatusLabel(String status) => switch (status) {
  'pending' || 'requested' => 'Pendiente',
  'processing' => 'En proceso',
  'succeeded' || 'completed' => 'Completado',
  'failed' => 'No completado',
  'cancelled' || 'canceled' => 'Cancelado',
  'review_required' => 'Pendiente de revisión',
  _ => 'Estado actualizado',
};

String _reasonLabel(String reason) => switch (reason) {
  'payments_disabled' || 'production_payments_blocked' =>
    'Los pagos no están habilitados en este ambiente.',
  'passengers_incomplete' => 'Completa los pasajeros para continuar.',
  'payment_attempt_in_progress' =>
    'Hay un intento pendiente que debe resolverse primero.',
  'hold_expired' => 'El plazo del apartado terminó.',
  'balance_deadline_passed' => 'La fecha límite del saldo terminó.',
  'financial_review_required' => 'El estado financiero requiere revisión.',
  'publication_unavailable' => 'El vuelo ya no está disponible.',
  'amount_below_or_above_stripe_limit' =>
    'El importe no está dentro del límite aceptado.',
  _ => 'El servidor no autorizó iniciar este pago.',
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
  const _PaymentRow(this.label, this.value);
  final String label, value;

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
            style: const TextStyle(fontWeight: FontWeight.w600),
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
          '${_purposeLabel(payment.purpose)} · ${_statusLabel(payment.status)}',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        Text(
          '${emptyLegPaymentAmount(payment.amountRequestedMinor, payment.currency)} · ${payment.createdAt == null ? '' : DateFormat('d MMM y · HH:mm', 'es_MX').format(payment.createdAt!.toLocal())}',
        ),
        for (final refund in payment.refunds)
          Text(
            'Reembolso · ${_refundStatusLabel(refund.status)} · ${emptyLegPaymentAmount(refund.amountMinor, refund.currency)}',
          ),
      ],
    ),
  );
}
