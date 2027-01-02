import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/client_workflow_status.dart';
import '../../../core/cliente_api.dart';
import '../../../services/notification_payload_router.dart';
import '../../../services/servicio_notificaciones.dart';
import '../tema_cliente.dart';
import 'pantalla_historial_cliente.dart';

class ClientCharterRequestDetailScreen extends StatefulWidget {
  const ClientCharterRequestDetailScreen({
    super.key,
    required this.flightRequestId,
    this.initialRequest,
  });

  final String flightRequestId;
  final Map<String, dynamic>? initialRequest;

  @override
  State<ClientCharterRequestDetailScreen> createState() =>
      _ClientCharterRequestDetailScreenState();
}

class _ClientCharterRequestDetailScreenState
    extends State<ClientCharterRequestDetailScreen> {
  StreamSubscription<Map<String, dynamic>>? _pushSubscription;
  Map<String, dynamic>? _request;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _request = widget.initialRequest;
    _pushSubscription = PushNotificationsService.receivedMessages.listen(
      _refreshForMatchingCharterPush,
    );
    _loadRequest();
  }

  @override
  void dispose() {
    _pushSubscription?.cancel();
    super.dispose();
  }

  void _refreshForMatchingCharterPush(Map<String, dynamic> data) {
    final intent = parseClientNotificationIntent(data);
    if (intent?.target == ClientNotificationTarget.charterFlightRequest &&
        intent?.recordId.toString() == widget.flightRequestId) {
      unawaited(_loadRequest(showLoading: false));
    }
  }

  Future<void> _loadRequest({bool showLoading = true}) async {
    if (showLoading && mounted) setState(() => _loading = true);
    try {
      final request = await ApiClient.instance.getClientFlightRequest(
        widget.flightRequestId,
      );
      if (!mounted) return;
      setState(() {
        _request = request;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  void _returnToFlights() {
    Navigator.of(context).pushReplacement<void, void>(
      MaterialPageRoute<void>(
        builder: (_) => const ClientHistoryScreen(showBackButton: false),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final request = _request;
    final stage = request == null ? '' : resolveClientWorkflowStage(request);
    final status =
        request == null
            ? ''
            : stage == 'provider_accepted'
            ? 'Aceptado por el proveedor'
            : resolveClientWorkflowLabel(
              request,
              fallback:
                  request['workflow_status_label']?.toString() ??
                  request['status_label']?.toString() ??
                  'Solicitud en proceso',
            );

    return Scaffold(
      backgroundColor: ClientThemeColors.bg,
      appBar: AppBar(
        backgroundColor: ClientThemeColors.bg,
        foregroundColor: ClientThemeColors.text,
        title: const Text('Solicitud Chárter'),
      ),
      body: SafeArea(
        top: false,
        child:
            _loading && request == null
                ? const Center(
                  child: CircularProgressIndicator(
                    color: ClientThemeColors.accent,
                  ),
                )
                : _error != null && request == null
                ? _RequestUnavailable(onReturn: _returnToFlights)
                : request == null
                ? _RequestUnavailable(onReturn: _returnToFlights)
                : RefreshIndicator(
                  color: ClientThemeColors.accent,
                  onRefresh: () => _loadRequest(showLoading: false),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: ClientThemeColors.surface,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: ClientThemeColors.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              status,
                              style: const TextStyle(
                                color: ClientThemeColors.accent,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                Expanded(
                                  child: _AirportBlock(
                                    label: 'ORIGEN',
                                    value: _airport(request['origin']),
                                  ),
                                ),
                                const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 12),
                                  child: Icon(
                                    Icons.flight,
                                    color: ClientThemeColors.accent,
                                  ),
                                ),
                                Expanded(
                                  child: _AirportBlock(
                                    label: 'DESTINO',
                                    value: _airport(request['destination']),
                                    alignEnd: true,
                                  ),
                                ),
                              ],
                            ),
                            const Divider(
                              height: 28,
                              color: ClientThemeColors.border,
                            ),
                            _DetailRow(
                              label: 'Fecha',
                              value:
                                  _firstText(request, const [
                                    'departure_datetime',
                                    'departure_date',
                                    'date',
                                  ]) ??
                                  'Por confirmar',
                            ),
                            const SizedBox(height: 12),
                            _DetailRow(
                              label: 'Pasajeros',
                              value:
                                  _firstText(request, const [
                                    'passengers',
                                    'pax',
                                  ]) ??
                                  'Por confirmar',
                            ),
                            const SizedBox(height: 12),
                            _DetailRow(
                              label: 'Solicitud',
                              value: '#${widget.flightRequestId}',
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'La información y el estado se consultan desde tu solicitud. La aceptación del proveedor no confirma el pago ni el vuelo.',
                        style: TextStyle(
                          color: ClientThemeColors.muted.withValues(alpha: .8),
                          fontSize: 13,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
      ),
    );
  }

  String _airport(dynamic value) {
    if (value is Map) {
      for (final key in const [
        'city',
        'name',
        'label',
        'icao',
        'iata',
        'code',
      ]) {
        final text = value[key]?.toString().trim() ?? '';
        if (text.isNotEmpty) return text;
      }
    }
    return value?.toString().trim().isNotEmpty == true
        ? value.toString().trim()
        : 'Por confirmar';
  }

  String? _firstText(Map<String, dynamic> data, List<String> keys) {
    for (final key in keys) {
      final value = data[key]?.toString().trim() ?? '';
      if (value.isNotEmpty) return value;
    }
    return null;
  }
}

class _AirportBlock extends StatelessWidget {
  const _AirportBlock({
    required this.label,
    required this.value,
    this.alignEnd = false,
  });

  final String label;
  final String value;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment:
        alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: TextStyle(
          color: ClientThemeColors.muted.withValues(alpha: .72),
          fontSize: 10,
          letterSpacing: 1.1,
        ),
      ),
      const SizedBox(height: 5),
      Text(
        value,
        textAlign: alignEnd ? TextAlign.end : TextAlign.start,
        style: const TextStyle(
          color: ClientThemeColors.text,
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
      ),
    ],
  );
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(
        label,
        style: TextStyle(
          color: ClientThemeColors.muted.withValues(alpha: .78),
          fontSize: 13,
        ),
      ),
      const SizedBox(width: 16),
      Flexible(
        child: Text(
          value,
          textAlign: TextAlign.end,
          style: const TextStyle(
            color: ClientThemeColors.text,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    ],
  );
}

class _RequestUnavailable extends StatelessWidget {
  const _RequestUnavailable({required this.onReturn});

  final VoidCallback onReturn;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.lock_outline,
            color: ClientThemeColors.accent,
            size: 42,
          ),
          const SizedBox(height: 16),
          const Text(
            'No pudimos abrir esta solicitud con tu cuenta. Consulta tus vuelos Chárter para ver las solicitudes disponibles.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: ClientThemeColors.text,
              fontSize: 15,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: onReturn,
            style: FilledButton.styleFrom(
              backgroundColor: ClientThemeColors.accent,
              foregroundColor: ClientThemeColors.textOnAccent,
            ),
            child: const Text('Volver a Mis vuelos Chárter'),
          ),
        ],
      ),
    ),
  );
}
