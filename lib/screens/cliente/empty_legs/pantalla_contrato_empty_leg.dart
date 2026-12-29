import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/app_theme.dart';
import '../../../core/cliente_api.dart';
import '../../../core/empty_leg_contract_payment_gate.dart';
import '../../../models/empty_legs/empty_leg_booking.dart';
import '../../../models/empty_legs/empty_leg_contract.dart';
import '../../../models/empty_legs/empty_leg_payment.dart';
import '../../../providers/proveedor_contratos_empty_legs.dart';
import '../../../providers/proveedor_pagos_empty_legs.dart';
import '../tema_cliente.dart';
import 'empty_leg_format.dart';
import 'empty_leg_components.dart';
import 'pantalla_pago_empty_leg.dart';

class EmptyLegContractScreen extends StatefulWidget {
  const EmptyLegContractScreen({
    super.key,
    required this.bookingId,
    required this.account,
    this.booking,
  });

  final int bookingId;
  final String account;
  final EmptyLegBooking? booking;

  @override
  State<EmptyLegContractScreen> createState() => _EmptyLegContractScreenState();
}

class _EmptyLegContractScreenState extends State<EmptyLegContractScreen>
    with WidgetsBindingObserver {
  bool _downloading = false;

  bool get _valid =>
      mounted &&
      context.read<EmptyLegPaymentProvider>().account == widget.account;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_valid) {
        unawaited(_refreshContractAndPayments());
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _valid) {
      unawaited(_refreshContractAndPayments());
    }
  }

  Future<void> _refreshContractAndPayments() async {
    if (!_valid) return;
    await Future.wait([
      context.read<EmptyLegContractProvider>().refresh(widget.bookingId),
      context.read<EmptyLegPaymentProvider>().refresh(widget.bookingId),
    ]);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _download({required bool signed}) async {
    final contracts = context.read<EmptyLegContractProvider>();
    final state = contracts.state;
    if (!_valid || state?.bookingId != widget.bookingId) return;
    final messenger = ScaffoldMessenger.of(context);
    final authorized =
        signed
            ? state!.actions.downloadSignedDocument
            : state!.actions.viewDocument;
    if (!authorized || _downloading) return;
    setState(() => _downloading = true);
    try {
      final bytes = await contracts.downloadDocument(
        widget.bookingId,
        signed: signed,
      );
      if (!_valid) return;
      final directory = await getApplicationDocumentsDirectory();
      final privateDirectory = Directory(
        path.join(directory.path, 'empty-leg-contracts'),
      );
      await privateDirectory.create(recursive: true);
      final version = state.contract?.documentVersion ?? 1;
      final file = File(
        path.join(
          privateDirectory.path,
          'booking-${widget.bookingId}-v$version${signed ? '-firmado' : ''}.pdf',
        ),
      );
      await file.writeAsBytes(bytes, flush: true);
      if (!_valid) return;
      final result = await OpenFilex.open(file.path);
      if (!_valid) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            result.type == ResultType.done
                ? (signed ? 'Documento firmado abierto.' : 'Contrato abierto.')
                : 'Documento descargado en el almacenamiento privado de la aplicación.',
          ),
        ),
      );
    } catch (_) {
      if (!_valid) return;
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'No fue posible abrir el documento. Puedes volver a consultar su estado.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _sign() async {
    if (!_valid) return;
    final contracts = context.read<EmptyLegContractProvider>();
    try {
      final signature = await contracts.startSignature(widget.bookingId);
      if (!mounted || !_valid) return;
      if (signature.waitingForRepresentative) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'El representante autorizado debe firmar primero. Actualiza el estado después de su firma.',
            ),
          ),
        );
        return;
      }
      final uri = signature.uri;
      if (uri == null) {
        throw const FormatException('Laravel no autorizó abrir la firma.');
      }
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo abrir la firma segura.')),
        );
      }
      // The app-resume callback refreshes Laravel; the return URL is never treated as proof.
    } catch (failure) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_contractFailureMessage(failure))));
    }
  }

  void _returnToBooking() {
    final navigator = Navigator.of(context);
    var foundBooking = false;
    navigator.popUntil((route) {
      if (route.settings.name == '/cliente/empty-legs/reserva-detalle') {
        foundBooking = true;
        return true;
      }
      return route.isFirst;
    });
    if (!foundBooking && navigator.canPop()) navigator.pop();
  }

  Future<void> _openPayment() async {
    if (!_valid) return;
    final contracts = context.read<EmptyLegContractProvider>();
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        settings: const RouteSettings(name: '/cliente/empty-legs/pago'),
        builder:
            (_) => EmptyLegPaymentScreen(
              bookingId: widget.bookingId,
              account: widget.account,
            ),
      ),
    );
    if (_valid) await contracts.refresh(widget.bookingId);
  }

  @override
  Widget build(BuildContext context) {
    final valid =
        context.select<EmptyLegPaymentProvider, String?>(
          (payments) => payments.account,
        ) ==
        widget.account;
    final provider = context.watch<EmptyLegContractProvider>();
    final payments = context.watch<EmptyLegPaymentProvider>();
    final state =
        provider.state?.bookingId == widget.bookingId ? provider.state : null;
    final paymentAvailability =
        payments.availabilityFresh &&
                payments.availability?.bookingId == widget.bookingId
            ? payments.availability
            : null;
    final authorizedBalance = paymentAvailability?.actions['balance'];
    final canSettle = emptyLegContractAllowsSettlement(
      contractSigned: state?.signed == true,
      availabilityFresh: payments.availabilityFresh,
      bookingId: widget.bookingId,
      availability: payments.availability,
    );
    return Theme(
      data: AppTheme.darkTheme.copyWith(
        scaffoldBackgroundColor: ClientThemeColors.bg,
      ),
      child: Scaffold(
        backgroundColor: ClientThemeColors.bg,
        appBar: AppBar(
          title: const Text('Documentos del viaje'),
          actions: [
            IconButton(
              tooltip: 'Consultar estado',
              onPressed:
                  !valid || provider.loading || provider.generating
                      ? null
                      : _refreshContractAndPayments,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: EmptyLegGradientBody(
          child:
              !valid
                  ? const Center(
                    child: Text(
                      'Inicia sesión para consultar tu documentación.',
                    ),
                  )
                  : SafeArea(
                    top: false,
                    child: RefreshIndicator(
                      onRefresh: _refreshContractAndPayments,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                        children: [
                          _ContractProgress(
                            booking: widget.booking,
                            state: state,
                          ),
                          _ContractFlightSummary(booking: widget.booking),
                          EmptyLegContractStatusCard(
                            state: state,
                            loading: provider.loading,
                            generating: provider.generating,
                            downloading: _downloading,
                            error: provider.error,
                            message: provider.message,
                            onRefresh: _refreshContractAndPayments,
                            onGenerate:
                                () => provider.generate(widget.bookingId),
                            onView: () => _download(signed: false),
                            onViewSigned: () => _download(signed: true),
                            onSign: _sign,
                          ),
                          if (widget.booking != null)
                            _ContractFinancialSummary(
                              booking: widget.booking!,
                              availability: paymentAvailability,
                              canSettle: canSettle,
                              settlementAmountMinor:
                                  authorizedBalance?.amountMinor,
                              onPayment: _openPayment,
                            ),
                          if (state?.documentSnapshot case final snapshot?)
                            _ContractSnapshotSummary(snapshot: snapshot),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: _returnToBooking,
                            icon: const Icon(Icons.arrow_back_rounded),
                            label: const Text('Regresar a mi reservación'),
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

class _ContractProgress extends StatelessWidget {
  const _ContractProgress({required this.booking, required this.state});
  final EmptyLegBooking? booking;
  final EmptyLegContractState? state;

  @override
  Widget build(BuildContext context) {
    final financial = booking?.financial?.status;
    final settled = financial == 'paid' || financial == 'settled';
    final contractDone = state?.signed == true;
    final depositAmount = booking?.amounts.deposit ?? 0;
    final depositConfirmed =
        booking != null &&
        (financial == 'partially_paid' ||
            settled ||
            (booking?.financial?.paidMinor ?? 0) >= depositAmount);
    final depositPercent = booking?.amounts.depositPercent;
    final stages = [depositConfirmed, contractDone, settled];
    final activeIndex =
        !depositConfirmed
            ? 0
            : !contractDone
            ? 1
            : !settled
            ? 2
            : -1;
    final labels = ['Anticipo', 'Contrato', 'Liquidación'];
    return _ContractPanel(
      title: 'Progreso del viaje',
      child: Column(
        children: [
          Row(
            children: [
              for (var index = 0; index < stages.length; index++)
                Expanded(
                  child: Column(
                    children: [
                      Semantics(
                        label:
                            '${labels[index]}: ${stages[index]
                                ? 'completado'
                                : activeIndex == index
                                ? 'en curso'
                                : 'pendiente'}',
                        child: Icon(
                          stages[index]
                              ? Icons.check_circle_rounded
                              : activeIndex == index
                              ? Icons.radio_button_checked_rounded
                              : Icons.circle_outlined,
                          color:
                              stages[index]
                                  ? const Color(0xFF56C98B)
                                  : activeIndex == index
                                  ? ClientThemeColors.accent
                                  : ClientThemeColors.muted,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        index == 0 && depositPercent != null
                            ? '${labels[index]} $depositPercent%'
                            : labels[index],
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight:
                              activeIndex == index
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                          color:
                              activeIndex == index
                                  ? ClientThemeColors.accent
                                  : null,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          LinearProgressIndicator(
            value: stages.where((done) => done).length / stages.length,
            backgroundColor: ClientThemeColors.darkCardSoft,
            color: ClientThemeColors.accent,
            minHeight: 4,
            borderRadius: BorderRadius.circular(4),
          ),
        ],
      ),
    );
  }
}

class _ContractFlightSummary extends StatelessWidget {
  const _ContractFlightSummary({required this.booking});
  final EmptyLegBooking? booking;

  @override
  Widget build(BuildContext context) {
    final value = booking;
    if (value == null) return const SizedBox.shrink();
    final leg = value.leg;
    final origin = leg?.origin?.city ?? leg?.origin?.name ?? 'Origen';
    final destination =
        leg?.destination?.city ?? leg?.destination?.name ?? 'Destino';
    final originCode = leg?.origin?.iata ?? leg?.origin?.icao;
    final destinationCode = leg?.destination?.iata ?? leg?.destination?.icao;
    return _ContractPanel(
      title: 'Tu viaje',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: _AirportSummary(city: origin, code: originCode)),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(
                  Icons.flight_rounded,
                  color: ClientThemeColors.accent,
                ),
              ),
              Expanded(
                child: _AirportSummary(
                  city: destination,
                  code: destinationCode,
                  alignEnd: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Salida · ${emptyLegDate(leg?.departure, leg?.originTimezone ?? leg?.origin?.timezone)}',
            style: const TextStyle(color: ClientThemeColors.muted),
          ),
          Text(
            'Llegada · ${emptyLegDate(leg?.arrival, leg?.destinationTimezone ?? leg?.destination?.timezone)}',
            style: const TextStyle(color: ClientThemeColors.muted),
          ),
          const SizedBox(height: 6),
          Text(
            '${emptyLegDuration(leg?.duration)} · ${value.quantity} ${value.quantity == 1 ? 'pasajero' : 'pasajeros'}',
          ),
          Text(
            'Folio · ${value.folio?.trim().isNotEmpty == true ? value.folio : 'No disponible'}',
            style: const TextStyle(color: ClientThemeColors.muted),
          ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 4),
            title: const Text('Detalles de la reservación'),
            initiallyExpanded: false,
            children: [
              if (leg?.aircraft?.model case final String model)
                _ContractDetailRow(label: 'Aeronave', value: model),
              if (leg?.aircraft?.registration case final String registration)
                _ContractDetailRow(label: 'Matrícula', value: registration),
              if (leg?.operatorName case final String operatorName)
                _ContractDetailRow(label: 'Operador', value: operatorName),
              _ContractDetailRow(
                label: 'Zona de origen',
                value:
                    leg?.originTimezone ??
                    leg?.origin?.timezone ??
                    'No disponible',
              ),
              _ContractDetailRow(
                label: 'Zona de destino',
                value:
                    leg?.destinationTimezone ??
                    leg?.destination?.timezone ??
                    'No disponible',
              ),
              if (value.passengers.isNotEmpty) ...[
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Pasajeros autorizados',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                for (final passenger in value.passengers)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text('${passenger.position}. ${passenger.fullName}'),
                  ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _AirportSummary extends StatelessWidget {
  const _AirportSummary({required this.city, this.code, this.alignEnd = false});
  final String city;
  final String? code;
  final bool alignEnd;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment:
        alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
    children: [
      Text(
        city,
        textAlign: alignEnd ? TextAlign.end : TextAlign.start,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
      ),
      if (code?.isNotEmpty == true)
        Text(
          code!,
          style: const TextStyle(
            color: ClientThemeColors.accent,
            fontWeight: FontWeight.w700,
            letterSpacing: 1,
          ),
        ),
    ],
  );
}

class _ContractFinancialSummary extends StatelessWidget {
  const _ContractFinancialSummary({
    required this.booking,
    required this.availability,
    required this.canSettle,
    required this.settlementAmountMinor,
    required this.onPayment,
  });

  final EmptyLegBooking booking;
  final EmptyLegPaymentAvailability? availability;
  final bool canSettle;
  final int? settlementAmountMinor;
  final VoidCallback onPayment;

  @override
  Widget build(BuildContext context) {
    final currency = availability?.currency ?? booking.amounts.currency;
    final total = availability?.totalMinor ?? booking.amounts.total;
    final deposit = availability?.depositMinor ?? booking.amounts.deposit;
    final paid = availability?.paidMinor ?? booking.financial?.paidMinor ?? 0;
    final balance =
        availability?.outstandingMinor ??
        booking.financial?.outstandingMinor ??
        booking.amounts.balance;
    final dueAt = availability?.balanceDueAt ?? booking.financial?.balanceDueAt;
    final status = availability?.financialStatus ?? booking.financial?.status;
    final progress = total <= 0 ? 0.0 : (paid / total).clamp(0.0, 1.0);

    return _ContractPanel(
      title: 'Resumen de pago',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ContractDetailRow(
            label: 'Total',
            value: emptyLegMoney(total, currency),
          ),
          _ContractDetailRow(
            label: 'Pagado',
            value: emptyLegMoney(paid, currency),
          ),
          _ContractDetailRow(
            label: 'Saldo pendiente',
            value: emptyLegMoney(balance, currency),
          ),
          const SizedBox(height: 7),
          Semantics(
            label: 'Pago realizado: ${(progress * 100).round()} por ciento',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 7,
                backgroundColor: ClientThemeColors.darkCardSoft,
                color: ClientThemeColors.accent,
              ),
            ),
          ),
          const SizedBox(height: 8),
          _ContractDetailRow(
            label: 'Estado',
            value: _paymentStatusLabel(status),
          ),
          if (availability?.unavailableReasons.isNotEmpty == true)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 4),
              title: const Text('Detalles para pagar el saldo'),
              children: [
                Text(
                  _contractReason(availability!.unavailableReasons),
                  style: const TextStyle(color: ClientThemeColors.muted),
                ),
              ],
            ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: const EdgeInsets.only(bottom: 4),
            title: const Text('Ver desglose del pago'),
            children: [
              _ContractDetailRow(
                label: 'Precio por asiento',
                value: emptyLegMoney(booking.amounts.unit, currency),
              ),
              _ContractDetailRow(
                label: 'Asientos reservados',
                value: booking.quantity.toString(),
              ),
              _ContractDetailRow(
                label: 'Anticipo · ${booking.amounts.depositPercent}%',
                value: emptyLegMoney(deposit, currency),
              ),
              _ContractDetailRow(
                label: 'Fecha límite',
                value: emptyLegDate(dueAt, null),
              ),
            ],
          ),
          if (canSettle) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: onPayment,
              icon: const Icon(Icons.payments_outlined),
              label: Text(
                settlementAmountMinor != null
                    ? 'Pagar saldo · ${emptyLegMoney(settlementAmountMinor, currency)}'
                    : 'Pagar saldo pendiente',
              ),
            ),
          ],
          if (availability == null)
            const Text(
              'Importes mostrados desde la reservación consultada. Actualiza para confirmar disponibilidad de pago.',
              style: TextStyle(color: ClientThemeColors.muted, fontSize: 12),
            ),
        ],
      ),
    );
  }
}

String _paymentStatusLabel(String? status) => switch (status) {
  'paid' || 'settled' => 'Liquidado',
  'partially_paid' => 'Anticipo recibido',
  'pending' => 'Pendiente',
  'overdue' => 'Vencido',
  'refunded' => 'Reembolsado',
  null || '' => 'No disponible',
  _ => 'En revisión',
};

class _ContractSnapshotSummary extends StatelessWidget {
  const _ContractSnapshotSummary({required this.snapshot});

  final Map<String, dynamic> snapshot;

  @override
  Widget build(BuildContext context) {
    final document = _snapshotMap(snapshot['document']);
    final company = _snapshotMap(snapshot['company']);
    final client = _snapshotMap(snapshot['client']);
    final booking = _snapshotMap(snapshot['booking']);
    final aircraft = _snapshotMap(snapshot['aircraft']);
    final provider = _snapshotMap(snapshot['provider']);
    final economics = _snapshotMap(snapshot['economics']);
    final requiredRoles =
        snapshot['signature'] is Map
            ? (_snapshotMap(snapshot['signature'])['required_roles'] as List? ??
                const [])
            : const [];
    final passengers =
        snapshot['passengers'] is List
            ? (snapshot['passengers'] as List).whereType<Map>().toList()
            : const <Map>[];

    return _ContractPanel(
      title: 'Detalles del contrato emitido',
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 4),
        title: const Text('Consultar datos del documento'),
        children: [
          _ContractDetailRow(
            label: 'Contrato',
            value: _snapshotText(document['contract_code']),
          ),
          _ContractDetailRow(
            label: 'Plantilla',
            value: _snapshotText(document['template_version']),
          ),
          _ContractDetailRow(
            label: 'Generado',
            value: _snapshotDate(document['generated_at']),
          ),
          _ContractDetailRow(
            label: 'Prestador contractual',
            value: _snapshotText(company['legal_name']),
          ),
          _ContractDetailRow(
            label: 'Representante autorizado',
            value: _snapshotText(company['signer_name']),
          ),
          _ContractDetailRow(
            label: 'Orden de firma',
            value: requiredRoles.map((role) => role.toString()).join(' → '),
          ),
          _ContractDetailRow(
            label: 'Cliente',
            value: _snapshotText(client['name']),
          ),
          _ContractDetailRow(
            label: 'Folio de reservación',
            value: _snapshotText(booking['folio']),
          ),
          _ContractDetailRow(
            label: 'Aeronave y matrícula',
            value:
                '${_snapshotText(aircraft['model'])} · ${_snapshotText(aircraft['registration'])}',
          ),
          _ContractDetailRow(
            label: 'Operador',
            value: _snapshotText(provider['name']),
          ),
          _ContractDetailRow(
            label: 'Total contractual',
            value: _snapshotText(economics['total_display']),
          ),
          _ContractDetailRow(
            label: 'Pagado / saldo',
            value:
                '${_snapshotText(economics['paid_display'])} / ${_snapshotText(economics['balance_display'])}',
          ),
          if (passengers.isNotEmpty) ...[
            const SizedBox(height: 6),
            const Text('Pasajeros incluidos en el snapshot'),
            for (final passenger in passengers)
              Text(
                '${_snapshotText(passenger['position'])}. ${_snapshotText(passenger['name'])}',
              ),
          ],
        ],
      ),
    );
  }
}

class _ContractDetailRow extends StatelessWidget {
  const _ContractDetailRow({required this.label, required this.value});
  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Wrap(
            spacing: 8,
            runSpacing: 2,
            children: [
              Text(
                label,
                style: const TextStyle(color: ClientThemeColors.muted),
              ),
              Text(value),
            ],
          ),
        ),
      ],
    ),
  );
}

Map<String, dynamic> _snapshotMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : const <String, dynamic>{};

String _snapshotText(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? 'No disponible' : text;
}

String _snapshotDate(Object? value) {
  final parsed = value is String ? DateTime.tryParse(value) : null;
  return parsed == null ? 'No disponible' : emptyLegDate(parsed, null);
}

class EmptyLegContractStatusCard extends StatelessWidget {
  const EmptyLegContractStatusCard({
    super.key,
    required this.state,
    required this.loading,
    required this.generating,
    required this.downloading,
    required this.error,
    required this.message,
    required this.onRefresh,
    required this.onGenerate,
    required this.onView,
    required this.onViewSigned,
    required this.onSign,
  });

  final EmptyLegContractState? state;
  final bool loading, generating, downloading;
  final String? error, message;
  final VoidCallback onRefresh, onGenerate, onView, onViewSigned;
  final VoidCallback onSign;

  @override
  Widget build(BuildContext context) {
    final value = state;
    final templatePending = value?.templatePending == true;
    final text =
        value == null
            ? (error != null
                ? 'No se pudo consultar el estado. Intenta actualizarlo de nuevo.'
                : 'Consulta el estado de la documentación de tu viaje.')
            : value.signed
            ? 'Tu documentación está completa.'
            : templatePending
            ? 'Tu anticipo está confirmado. Estamos preparando la documentación contractual de tu viaje.'
            : value.generationStatus == 'pending' ||
                value.generationStatus == 'generating'
            ? 'Tu contrato está en preparación.'
            : switch (value.status) {
              'available_to_generate' =>
                'La documentación está lista para prepararse.',
              'generating' ||
              'generation_pending' => 'Tu contrato está en preparación.',
              'document_available' =>
                'Tu contrato está disponible para consulta.',
              'pending_requirements' =>
                'Estamos validando los requisitos de la documentación.',
              'cancelled' =>
                'La documentación no está disponible para una reservación cancelada o reembolsada.',
              'generation_failed' =>
                'No pudimos preparar el documento. Puedes volver a consultar su estado.',
              _ =>
                'Estamos consultando el estado de la documentación de tu viaje.',
            };
    final signerStatus =
        value?.representativePending == true
            ? 'Pendiente de firma del representante.'
            : value?.clientPending == true
            ? 'Pendiente de firma del cliente.'
            : value?.signed == true
            ? 'Contrato firmado y verificado por Laravel.'
            : null;
    final representativeCompleted =
        value?.signer('representative')?.completed == true;
    final clientCompleted = value?.signer('client')?.completed == true;
    final integrityValid = value?.snapshotIntegrity != false;
    final primaryLabel =
        downloading
            ? 'Abriendo documento…'
            : generating
            ? 'Preparando contrato…'
            : value?.actions.downloadSignedDocument == true && integrityValid
            ? 'Descargar contrato firmado'
            : value?.representativePending == true
            ? 'Consultar firma del representante'
            : value?.actions.sign == true
            ? 'Firmar con DocuSign'
            : value?.actions.viewDocument == true && integrityValid
            ? 'Revisar documento'
            : value?.actions.generate == true &&
                value?.automaticGeneration != true
            ? 'Generar contrato'
            : value?.automaticGeneration == true &&
                value?.eligible == true &&
                value?.documentAvailable != true
            ? 'Contrato en preparación'
            : 'Actualizar disponibilidad';
    final VoidCallback primaryAction =
        value?.actions.downloadSignedDocument == true && integrityValid
            ? onViewSigned
            : value?.representativePending == true
            ? onRefresh
            : value?.actions.sign == true
            ? onSign
            : value?.actions.viewDocument == true && integrityValid
            ? onView
            : value?.actions.generate == true &&
                value?.automaticGeneration != true
            ? onGenerate
            : onRefresh;
    final primaryEnabled = !loading && !generating && !downloading;
    return _ContractPanel(
      title: 'Documentación contractual',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (value?.synthetic == true || value?.commerciallyValid == false)
            const Padding(
              padding: EdgeInsets.only(bottom: 9),
              child: Text(
                'CONTRATO TEST · RESERVACIÓN SINTÉTICA · SIN VALIDEZ COMERCIAL',
                style: TextStyle(
                  color: Color(0xFFFFC27A),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          if (loading && value == null) const LinearProgressIndicator(),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                value?.signed == true
                    ? Icons.verified_rounded
                    : Icons.description_outlined,
                color:
                    value?.signed == true
                        ? const Color(0xFF56C98B)
                        : ClientThemeColors.accent,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  text,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          if ((value?.contract?.templateVersion ?? value?.template.version)
              case final String version) ...[
            const SizedBox(height: 7),
            Text(
              'Versión contractual · $version',
              style: const TextStyle(
                color: ClientThemeColors.muted,
                fontSize: 12,
              ),
            ),
          ],
          if (value?.generatedAt case final DateTime generated)
            _ContractDate(label: 'Generado', date: generated),
          if (signerStatus != null) ...[
            const SizedBox(height: 8),
            Text(
              signerStatus,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
          if (value?.signers.isNotEmpty == true)
            Text(
              'Representante ${representativeCompleted ? 'firmó' : 'pendiente'} · Cliente ${clientCompleted ? 'firmó' : 'pendiente'}',
              style: const TextStyle(
                color: ClientThemeColors.muted,
                fontSize: 12,
              ),
            ),
          if (value?.signedAt case final DateTime signed)
            _ContractDate(label: 'Firmado', date: signed),
          if (value?.snapshotIntegrity == false)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'La integridad del snapshot requiere revisión. No abras ni firmes este documento.',
                style: TextStyle(color: Color(0xFFFFC27A)),
              ),
            ),
          if (error != null && value != null) ...[
            const SizedBox(height: 8),
            const Text(
              'No se pudo actualizar el estado. Intenta de nuevo.',
              style: TextStyle(color: Color(0xFFFFC27A)),
            ),
          ],
          if (value?.reasons.isNotEmpty == true ||
              value?.signingReasons.isNotEmpty == true) ...[
            const SizedBox(height: 8),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 4),
              title: Text(
                value?.documentAvailable == true
                    ? 'Ver información de estado'
                    : 'Ver requisitos pendientes',
              ),
              children: [
                Text(
                  _contractReason([
                    ...?value?.reasons,
                    ...?value?.signingReasons,
                  ]),
                  style: const TextStyle(color: ClientThemeColors.muted),
                ),
              ],
            ),
          ],
          if (message != null) ...[
            const SizedBox(height: 8),
            Text(message!, style: const TextStyle(color: Color(0xFF8BD8A8))),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: primaryEnabled ? primaryAction : null,
            icon:
                downloading || generating || loading
                    ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                    : Icon(
                      value?.actions.sign == true &&
                              !value!.representativePending
                          ? Icons.draw_outlined
                          : value?.actions.downloadSignedDocument == true
                          ? Icons.download_rounded
                          : value?.actions.viewDocument == true
                          ? Icons.picture_as_pdf_outlined
                          : value?.actions.generate == true
                          ? Icons.description_outlined
                          : Icons.refresh_rounded,
                    ),
            label: Text(primaryLabel),
          ),
        ],
      ),
    );
  }
}

String _contractReason(List<String> reasons) {
  const messages = <String, String>{
    'approved_template_unavailable':
        'No hay una plantilla aprobada, íntegra y activa para este ambiente.',
    'test_booking_contracts_disabled':
        'La documentación de prueba todavía no está disponible. Vuelve a consultar en un momento.',
    'demo_database_identity_unverified':
        'La documentación de prueba todavía no está disponible. Vuelve a consultar en un momento.',
    'test_financial_scope_unverified':
        'La documentación de prueba todavía no está disponible. Vuelve a consultar en un momento.',
    'booking_not_confirmed': 'La reservación aún no está confirmada.',
    'passengers_incomplete':
        'Falta completar los nombres de los pasajeros reservados.',
    'deposit_not_confirmed': 'Laravel aún no confirma el anticipo requerido.',
    'payment_scope_mismatch':
        'El pago requiere una revisión antes de preparar el contrato.',
    'refund_or_financial_review':
        'La reservación tiene un reembolso o una revisión financiera pendiente.',
    'financial_review_open':
        'Una excepción financiera requiere revisión antes de continuar.',
    'document_integrity_invalid':
        'La integridad del documento requiere revisión. No lo abras ni lo firmes.',
    'docusign_test_unavailable':
        'La firma electrónica no está disponible para esta reservación.',
    'docusign_live_unavailable':
        'La firma electrónica no está disponible para esta reservación.',
    'docusign_test_webhook_unavailable':
        'La confirmación de firma electrónica no está disponible por el momento.',
    'docusign_live_webhook_unavailable':
        'La confirmación de firma electrónica no está disponible por el momento.',
    'balance_deadline_passed':
        'Venció el plazo de liquidación; Laravel no autoriza pagar el saldo.',
    'contract_signature_required':
        'El saldo requiere que Laravel verifique todas las firmas del contrato.',
    'approved_terms_unavailable':
        'No hay términos aprobados y activos para iniciar el pago requerido.',
    'terms_acceptance_required':
        'Debes aceptar los términos vigentes antes de iniciar el pago.',
    'financial_review_required':
        'El estado financiero requiere revisión y no permite iniciar pagos.',
    'payment_attempt_in_progress':
        'Hay un intento de pago en proceso. Actualiza su estado antes de reintentar.',
    'demo_live_payment_forbidden':
        'El ambiente de demostración bloquea pagos comerciales LIVE.',
    'payments_disabled':
        'Los pagos Empty Legs están deshabilitados por Laravel.',
    'live_payments_not_enabled': 'Los pagos LIVE están deshabilitados.',
    'test_payments_disabled': 'Los pagos TEST están deshabilitados.',
    'bookings_disabled': 'Las reservaciones Empty Legs están deshabilitadas.',
    'balance_policy_not_configured':
        'Laravel no tiene una regla de vencimiento de saldo válida.',
    'payment_migrations_missing':
        'La base no tiene disponible toda la estructura de pagos requerida.',
    'aircraft_protection_unavailable':
        'La protección de disponibilidad de la aeronave no está lista.',
  };
  final readable = <String>{
    for (final reason in reasons)
      if (messages[reason] != null) messages[reason]!,
  };
  if (readable.isEmpty) {
    return 'Laravel mantiene esta acción bloqueada. Actualiza el estado para consultar el motivo vigente.';
  }
  return readable.join('\n');
}

String _contractFailureMessage(Object failure) {
  if (failure is ApiException) {
    final code = failure.payload?['code']?.toString();
    if (code != null && code.isNotEmpty) {
      return _contractReason([code]);
    }
    return failure.message;
  }
  return 'Laravel no pudo iniciar la firma. Actualiza el estado antes de reintentar.';
}

class _ContractDate extends StatelessWidget {
  const _ContractDate({required this.label, required this.date});
  final String label;
  final DateTime date;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(
      '$label · ${emptyLegDate(date, null)}',
      style: const TextStyle(color: ClientThemeColors.muted, fontSize: 12),
    ),
  );
}

class _ContractPanel extends StatelessWidget {
  const _ContractPanel({required this.title, required this.child});
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: EmptyLegDesignTokens.surface,
      border: Border.all(color: EmptyLegDesignTokens.separator),
      borderRadius: BorderRadius.circular(EmptyLegDesignTokens.radiusMedium),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 11),
        child,
      ],
    ),
  );
}
