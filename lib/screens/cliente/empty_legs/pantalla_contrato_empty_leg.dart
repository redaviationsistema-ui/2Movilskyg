import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/app_theme.dart';
import '../../../core/empty_leg_contract_payment_gate.dart';
import '../../../models/empty_legs/empty_leg_booking.dart';
import '../../../models/empty_legs/empty_leg_contract.dart';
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
      ).showSnackBar(SnackBar(content: Text(failure.toString())));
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
                          _ContractStateCard(
                            state: state,
                            canSettle: canSettle,
                            settlementAmountMinor:
                                authorizedBalance?.amountMinor,
                            settlementCurrency: paymentAvailability?.currency,
                            loading: provider.loading,
                            generating: provider.generating,
                            downloading: _downloading,
                            error: provider.error,
                            message: provider.message,
                            onRefresh: _refreshContractAndPayments,
                            onGenerate:
                                () => provider.generate(widget.bookingId),
                            onPayment: _openPayment,
                            onView: () => _download(signed: false),
                            onViewSigned: () => _download(signed: true),
                            onSign: _sign,
                          ),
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
    final depositConfirmed =
        financial == 'partially_paid' ||
        settled ||
        (booking?.financial?.paidMinor ?? 0) > 0;
    final stages = [depositConfirmed, contractDone, settled];
    final activeIndex =
        !depositConfirmed
            ? 0
            : !contractDone
            ? 1
            : !settled
            ? 2
            : -1;
    const labels = ['Apartado (50%)', 'Contrato', 'Liquidación (50%)'];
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
                      Icon(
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
                      const SizedBox(height: 4),
                      Text(
                        labels[index],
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
    final origin =
        value.leg?.origin?.city ?? value.leg?.origin?.name ?? 'Origen';
    final destination =
        value.leg?.destination?.city ??
        value.leg?.destination?.name ??
        'Destino';
    return _ContractPanel(
      title: 'Tu reservación',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$origin → $destination',
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          const SizedBox(height: 7),
          Text(
            'Reserva #${value.id} · ${value.quantity} ${value.quantity == 1 ? 'lugar' : 'lugares'}',
          ),
          if (value.leg?.aircraft?.model case final String model) Text(model),
        ],
      ),
    );
  }
}

class _ContractStateCard extends StatelessWidget {
  const _ContractStateCard({
    required this.state,
    required this.canSettle,
    required this.settlementAmountMinor,
    required this.settlementCurrency,
    required this.loading,
    required this.generating,
    required this.downloading,
    required this.error,
    required this.message,
    required this.onRefresh,
    required this.onGenerate,
    required this.onPayment,
    required this.onView,
    required this.onViewSigned,
    required this.onSign,
  });

  final EmptyLegContractState? state;
  final bool canSettle;
  final int? settlementAmountMinor;
  final String? settlementCurrency;
  final bool loading, generating, downloading;
  final String? error, message;
  final VoidCallback onRefresh, onGenerate, onPayment, onView, onViewSigned;
  final VoidCallback onSign;

  @override
  Widget build(BuildContext context) {
    final value = state;
    final templatePending = value?.templatePending == true;
    final text =
        value == null
            ? (error ?? 'Consulta el estado de la documentación de tu viaje.')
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
    return _ContractPanel(
      title: 'Documentación contractual',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
          if (value?.contract?.templateVersion case final String version) ...[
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
            Text(error!, style: const TextStyle(color: Color(0xFFFFC27A))),
          ],
          if (value?.reasons.isNotEmpty == true) ...[
            const SizedBox(height: 8),
            Text(
              _contractReason([...value!.reasons, ...value.signingReasons]),
              style: const TextStyle(color: ClientThemeColors.muted),
            ),
          ],
          if (message != null) ...[
            const SizedBox(height: 8),
            Text(message!, style: const TextStyle(color: Color(0xFF8BD8A8))),
          ],
          const SizedBox(height: 12),
          if (canSettle)
            FilledButton.tonalIcon(
              onPressed: onPayment,
              icon: const Icon(Icons.payments_outlined),
              label: Text(
                settlementAmountMinor != null && settlementCurrency != null
                    ? 'Pagar liquidación · ${emptyLegMoney(settlementAmountMinor, settlementCurrency)}'
                    : 'Pagar liquidación (50%)',
              ),
            ),
          if (value?.actions.generate == true)
            FilledButton.icon(
              onPressed: generating ? null : onGenerate,
              icon:
                  generating
                      ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                      : const Icon(Icons.description_outlined),
              label: Text(
                generating ? 'Preparando documento…' : 'Generar contrato',
              ),
            ),
          if (value?.actions.viewDocument == true &&
              value?.snapshotIntegrity == true)
            FilledButton.icon(
              onPressed: downloading ? null : onView,
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: Text(downloading ? 'Abriendo…' : 'Ver contrato'),
            ),
          if (value?.actions.downloadSignedDocument == true &&
              value?.snapshotIntegrity == true)
            FilledButton.icon(
              onPressed: downloading ? null : onViewSigned,
              icon: const Icon(Icons.download_rounded),
              label: Text(
                downloading ? 'Abriendo…' : 'Descargar contrato firmado',
              ),
            ),
          if (value?.actions.sign == true)
            FilledButton.icon(
              onPressed: onSign,
              icon: const Icon(Icons.draw_outlined),
              label: const Text('Firmar mediante DocuSign'),
            ),
          if (!canSettle &&
              value?.actions.generate != true &&
              value?.actions.viewDocument != true &&
              value?.actions.downloadSignedDocument != true)
            TextButton.icon(
              onPressed: loading ? null : onRefresh,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Consultar estado'),
            ),
          if (templatePending)
            TextButton.icon(
              onPressed: loading ? null : onRefresh,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Actualizar disponibilidad del contrato'),
            ),
        ],
      ),
    );
  }
}

String _contractReason(List<String> reasons) {
  if (reasons.contains('approved_template_unavailable')) {
    return 'La plantilla contractual aprobada aún no está disponible.';
  }
  if (reasons.contains('test_booking_contracts_disabled')) {
    return 'Laravel no permite generar contratos para esta reservación de prueba.';
  }
  if (reasons.contains('test_signature_disabled')) {
    return 'Laravel no permite firmar este contrato de prueba.';
  }
  if (reasons.contains('docusign_test_unavailable')) {
    return 'La conexión de firma electrónica de prueba aún no está configurada.';
  }
  if (reasons.contains('docusign_live_unavailable')) {
    return 'La firma electrónica LIVE no está configurada para esta reservación.';
  }
  if (reasons.contains('docusign_test_webhook_unavailable')) {
    return 'Laravel no tiene configurado el webhook seguro de DocuSign TEST.';
  }
  if (reasons.contains('docusign_live_webhook_unavailable')) {
    return 'Laravel no tiene configurado el webhook seguro de DocuSign LIVE.';
  }
  if (reasons.contains('document_integrity_invalid')) {
    return 'La integridad del documento requiere revisión. No lo abras ni lo firmes.';
  }
  if (reasons.contains('deposit_not_confirmed')) {
    return 'Laravel aún no confirma el anticipo.';
  }
  return 'Laravel todavía no habilita una acción contractual. Actualiza el estado para volver a consultar.';
}

class _ContractDate extends StatelessWidget {
  const _ContractDate({required this.label, required this.date});
  final String label;
  final DateTime date;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(
      '$label · ${date.toLocal().toString().substring(0, 16)}',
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
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: ClientThemeColors.darkCard,
      border: Border.all(color: ClientThemeColors.border),
      borderRadius: BorderRadius.circular(18),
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
