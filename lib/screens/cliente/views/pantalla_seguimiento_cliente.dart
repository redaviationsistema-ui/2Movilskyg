import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/cliente_api.dart';
import '../../../models/client_operation_tracking.dart';
import '../../../models/flight_brief.dart';
import '../../../core/media_utils.dart';
import '../presentation/tracking_presentation.dart';

typedef OperationTrackingLoader =
    Future<ClientOperationTracking> Function(String operationId);

class ClientTrackingScreen extends StatefulWidget {
  const ClientTrackingScreen({
    super.key,
    this.operationId,
    this.loader,
    this.flightRequest,
    this.aircraftName = '',
    this.aircraftImageUrl = '',
  });

  final String? operationId;
  final OperationTrackingLoader? loader;
  final Map<String, dynamic>? flightRequest;
  final String aircraftName;
  final String aircraftImageUrl;

  @override
  State<ClientTrackingScreen> createState() => _ClientTrackingScreenState();
}

class _ClientTrackingScreenState extends State<ClientTrackingScreen>
    with WidgetsBindingObserver {
  static const _refreshInterval = Duration(seconds: 20);

  Timer? _refreshTimer;
  ClientOperationTracking? _tracking;
  Object? _error;
  String? _refreshMessage;
  bool _loading = true;
  bool _showAllHistory = false;
  String? _activeOperationId;
  int _requestVersion = 0;

  OperationTrackingLoader get _loader =>
      widget.loader ?? ApiClient.instance.getOperationTracking;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startRefreshTimer();
    _load();
  }

  @override
  void didUpdateWidget(covariant ClientTrackingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.operationId == widget.operationId) return;
    _requestVersion++;
    _tracking = null;
    _error = null;
    _refreshMessage = null;
    _loading = true;
    _showAllHistory = false;
    _startRefreshTimer();
    _load();
  }

  void _startRefreshTimer() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(
      _refreshInterval,
      (_) => _load(refresh: true),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load(refresh: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool refresh = false}) async {
    final operationId = widget.operationId?.trim() ?? '';
    if (operationId.isEmpty) {
      _refreshTimer?.cancel();
      if (mounted) {
        setState(() {
          _loading = false;
          _error = const ApiException(
            'Selecciona un vuelo para consultar su seguimiento.',
          );
        });
      }
      return;
    }
    if (_activeOperationId == operationId) return;

    final version = ++_requestVersion;
    _activeOperationId = operationId;
    if (!refresh && mounted) {
      setState(() {
        _loading = _tracking == null;
        _error = null;
      });
    }
    try {
      final tracking = await _loader(operationId);
      if (tracking.operationId != operationId) {
        throw const ApiException(
          'La operación recibida no corresponde al vuelo seleccionado.',
        );
      }
      if (!mounted || version != _requestVersion) return;
      setState(() {
        _tracking = tracking;
        _loading = false;
        _error = null;
        _refreshMessage = null;
      });
      if (ClientTrackingStatus.fromValue(tracking.status).terminal) {
        _refreshTimer?.cancel();
      } else if (_refreshTimer?.isActive != true) {
        _startRefreshTimer();
      }
    } catch (error) {
      if (!mounted || version != _requestVersion) return;
      setState(() {
        _loading = false;
        if (error is ApiException &&
            const [401, 403, 404].contains(error.statusCode)) {
          _tracking = null;
          _refreshTimer?.cancel();
        }
        if (_tracking == null) {
          _error = error;
        } else {
          _refreshMessage = 'No pudimos actualizar el seguimiento.';
        }
      });
    } finally {
      if (_activeOperationId == operationId) _activeOperationId = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tracking = _tracking;
    final events =
        tracking == null
            ? const <ClientOperationTimelineEvent>[]
            : trackingVisibleEvents(tracking);
    final status =
        tracking == null
            ? null
            : TrackingStatusPresentation.fromTracking(
              tracking,
              visibleEvents: events,
            );
    final groups = groupConsecutiveTrackingEvents(events);
    final visibleGroups =
        _showAllHistory ? groups : groups.take(3).toList(growable: false);
    final hasHistoryOverflow = groups.length > 3;
    final contextMatches = _matchesOperation(
      widget.flightRequest,
      widget.operationId,
    );
    final flightRequest = contextMatches ? widget.flightRequest : null;
    final releaseAircraft = trackingReleaseAircraftLabel(events);
    final aircraftName =
        releaseAircraft.isNotEmpty
            ? releaseAircraft
            : contextMatches
            ? widget.aircraftName
            : '';
    String normalizedAircraft(String value) =>
        value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final aircraftMatches =
        releaseAircraft.isEmpty ||
        normalizedAircraft(releaseAircraft) ==
            normalizedAircraft(widget.aircraftName);

    return Scaffold(
      backgroundColor: _trackingBg,
      appBar: AppBar(
        backgroundColor: _trackingBg,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        elevation: 0,
        toolbarHeight:
            MediaQuery.textScalerOf(context).scale(1) > 1.4 ? 88 : 64,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Mi vuelo',
              maxLines: 2,
              style: TextStyle(
                color: Color.fromARGB(255, 243, 243, 243),
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (tracking?.operationId.isNotEmpty == true)
              Text(
                'OPERACIÓN #${tracking!.operationId}',
                style: const TextStyle(
                  color: _trackingGold,
                  fontSize: 10,
                  letterSpacing: 1,
                ),
              ),
          ],
        ),
      ),
      body:
          _loading && tracking == null
              ? const _TrackingLoading()
              : _error != null && tracking == null
              ? _TrackingError(
                onRetry: _load,
                message:
                    (widget.operationId?.trim().isEmpty ?? true)
                        ? 'Selecciona un vuelo desde Reservas para consultar su seguimiento.'
                        : _error is ApiException &&
                            const [
                              401,
                              403,
                              404,
                            ].contains((_error as ApiException).statusCode)
                        ? 'Esta operación no está disponible. Puedes regresar a Reservas para seleccionar otro vuelo.'
                        : 'No pudimos cargar el seguimiento de tu vuelo.',
              )
              : SafeArea(
                top: false,
                child: RefreshIndicator(
                  onRefresh: () => _load(refresh: true),
                  color: _trackingGold,
                  child: ListView.builder(
                    key: const ValueKey('operation-tracking-list'),
                    physics: const AlwaysScrollableScrollPhysics(
                      parent: BouncingScrollPhysics(),
                    ),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                    itemCount:
                        1 + visibleGroups.length + (hasHistoryOverflow ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (_refreshMessage != null) ...[
                              _TrackingWarning(message: _refreshMessage!),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton(
                                  onPressed: () => _load(refresh: true),
                                  child: const Text('Reintentar'),
                                ),
                              ),
                            ],
                            if (status != null)
                              _TrackingHero(
                                status: status,
                                imageUrl:
                                    contextMatches && aircraftMatches
                                        ? widget.aircraftImageUrl
                                        : '',
                              ),
                            if (status != null) ...[
                              const SizedBox(height: 12),
                              _TrackingProgress(
                                stage: trackingProgressStage(
                                  tracking!,
                                  visibleEvents: events,
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                            _TrackingFlightSummary(
                              request: flightRequest,
                              aircraftName: aircraftName,
                            ),
                            const SizedBox(height: 18),
                            const Text(
                              'ACTIVIDAD DEL VUELO',
                              style: TextStyle(
                                color: _trackingWhite,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            if (events.isEmpty)
                              Container(
                                width: double.infinity,
                                padding: EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: _trackingCard,
                                  borderRadius: BorderRadius.all(
                                    Radius.circular(16),
                                  ),
                                ),
                                child: Text(
                                  'Todavía no hay actualizaciones operativas disponibles.',
                                  style: TextStyle(color: _trackingMuted),
                                ),
                              ),
                          ],
                        );
                      }
                      final groupIndex = index - 1;
                      if (groupIndex == visibleGroups.length &&
                          hasHistoryOverflow) {
                        return Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed:
                                () => setState(
                                  () => _showAllHistory = !_showAllHistory,
                                ),
                            icon: Icon(
                              _showAllHistory
                                  ? Icons.expand_less_rounded
                                  : Icons.expand_more_rounded,
                            ),
                            label: Text(
                              _showAllHistory
                                  ? 'Mostrar menos'
                                  : 'Ver todo el historial',
                            ),
                            style: TextButton.styleFrom(
                              foregroundColor: _trackingGold,
                              minimumSize: const Size(48, 48),
                            ),
                          ),
                        );
                      }
                      return _TimelineEventGroup(
                        group: visibleGroups[groupIndex],
                        isLast: groupIndex == visibleGroups.length - 1,
                        previousStatus:
                            groupIndex > 0
                                ? visibleGroups[groupIndex - 1].latest.status
                                : null,
                      );
                    },
                  ),
                ),
              ),
    );
  }
}

class _TrackingLoading extends StatelessWidget {
  const _TrackingLoading();

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      children: const [
        _SkeletonBlock(height: 150, radius: 16),
        SizedBox(height: 12),
        _SkeletonBlock(height: 112, radius: 16),
        SizedBox(height: 12),
        _SkeletonBlock(height: 210, radius: 16),
      ],
    ),
  );
}

class _SkeletonBlock extends StatelessWidget {
  const _SkeletonBlock({required this.height, required this.radius});
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    decoration: BoxDecoration(
      color: _trackingCard,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: const Color(0x12FFFFFF)),
    ),
  );
}

class _TrackingError extends StatelessWidget {
  const _TrackingError({required this.onRetry, required this.message});
  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.cloud_off_rounded,
            color: Color(0xFF9FB9CB),
            size: 42,
          ),
          const SizedBox(height: 14),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(color: Color(0xFFF5F8FA)),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: onRetry,
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF10314A),
              foregroundColor: Colors.white,
            ),
            child: const Text('Reintentar'),
          ),
        ],
      ),
    ),
  );
}

class _TrackingWarning extends StatelessWidget {
  const _TrackingWarning({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFF3B311B),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Text(
      message,
      style: const TextStyle(
        color: Color(0xFFFFD56A),
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class _TrackingHero extends StatelessWidget {
  const _TrackingHero({required this.status, required this.imageUrl});
  final TrackingStatusPresentation status;
  final String imageUrl;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(16),
    child: Stack(
      children: [
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF20364A), _trackingCard],
              ),
            ),
          ),
        ),
        if (resolveMediaUrl(imageUrl).isNotEmpty)
          Positioned.fill(
            child: Image.network(
              resolveMediaUrl(imageUrl),
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => const SizedBox(),
            ),
          ),
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [Color(0x55203145), Color(0xE6142536)],
              ),
            ),
          ),
        ),
        Container(
          constraints: const BoxConstraints(minHeight: 150),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('ESTADO ACTUAL', style: _trackingEyebrow),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 7),
                    child: Icon(Icons.circle, size: 9, color: _trackingGold),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      status.title,
                      style: const TextStyle(
                        color: _trackingWhite,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        height: 1.12,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                status.title == 'Listo para operar'
                    ? 'Liberación operativa confirmada. Pendiente de despegue'
                    : status.description,
                style: const TextStyle(
                  color: _trackingMuted,
                  fontSize: 13,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _TrackingProgress extends StatelessWidget {
  const _TrackingProgress({required this.stage});
  final int? stage;

  @override
  Widget build(BuildContext context) {
    const labels = ['Liberado', 'Embarque', 'En vuelo', 'Llegada'];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: _trackingCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _trackingBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('PROGRESO DEL VUELO', style: _trackingEyebrow),
          const SizedBox(height: 12),
          Row(
            children: [
              for (var i = 0; i < labels.length; i++) ...[
                _TrackingStep(
                  label: labels[i],
                  completed: stage != null && i < stage!,
                  active: stage == i,
                ),
                if (i < labels.length - 1)
                  Expanded(
                    child: Container(
                      height: 1,
                      margin: const EdgeInsets.only(
                        left: 5,
                        right: 5,
                        bottom: 17,
                      ),
                      color:
                          stage != null && stage! > i
                              ? _trackingGold
                              : _trackingBorder,
                    ),
                  ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _TrackingStep extends StatelessWidget {
  const _TrackingStep({
    required this.label,
    required this.completed,
    required this.active,
  });
  final String label;
  final bool completed;
  final bool active;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 50,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          completed
              ? Icons.check_circle
              : active
              ? Icons.radio_button_checked
              : Icons.circle_outlined,
          color: completed || active ? _trackingGold : _trackingMuted,
          size: 20,
        ),
        const SizedBox(height: 7),
        Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 2,
          softWrap: true,
          style: TextStyle(
            color: completed || active ? _trackingWhite : _trackingMuted,
            fontSize: 10,
            fontWeight: completed || active ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ],
    ),
  );
}

class _TrackingFlightSummary extends StatelessWidget {
  const _TrackingFlightSummary({
    required this.request,
    required this.aircraftName,
  });
  final Map<String, dynamic>? request;
  final String aircraftName;

  @override
  Widget build(BuildContext context) {
    final data = request ?? const <String, dynamic>{};
    final legs = FlightBrief.legsFromPayload(data);
    final first = legs.firstOrNull;
    final origin =
        first?.origin.code ??
        _textField(data, ['origin_icao', 'origin', 'source_origin', 'from']);
    final destination =
        first?.destination.code ??
        _textField(data, [
          'destination_icao',
          'destination',
          'source_destination',
          'to',
        ]);
    final originCity = first?.origin.city ?? _textField(data, ['origin_city']);
    final destinationCity =
        first?.destination.city ?? _textField(data, ['destination_city']);
    final departure =
        first?.departureAt ??
        DateTime.tryParse(
          _textField(data, [
            'departure_datetime',
            'departure_at',
            'start_datetime',
          ]),
        );
    final passengers = _textField(data, [
      'passengers',
      'passenger_count',
      'pax',
    ]);
    final passengerCount = int.tryParse(passengers);
    final model =
        aircraftName.isNotEmpty
            ? aircraftName
            : _textField(data, [
              'assigned_aircraft_model',
              'aircraft_model',
              'aircraft_name',
            ]);

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _trackingCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _trackingBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'ITINERARIO',
                  style: TextStyle(
                    color: _trackingWhite,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (legs.isNotEmpty)
                Text(
                  '${legs.length} ${legs.length == 1 ? 'tramo' : 'tramos'}',
                  style: const TextStyle(color: _trackingMuted, fontSize: 12),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (origin.isNotEmpty || destination.isNotEmpty)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _TrackingAirport(code: origin, city: originCity),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  child: Icon(
                    Icons.flight_rounded,
                    color: _trackingGold,
                    size: 20,
                  ),
                ),
                Expanded(
                  child: _TrackingAirport(
                    code: destination,
                    city: destinationCity,
                    alignRight: true,
                  ),
                ),
              ],
            )
          else
            const Text(
              'Información del itinerario por confirmar.',
              style: TextStyle(color: _trackingMuted, fontSize: 13),
            ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 14,
            runSpacing: 14,
            children: [
              _TrackingFact(
                icon: Icons.schedule_rounded,
                label: 'SALIDA',
                value:
                    departure == null ? 'Por confirmar' : _dateLabel(departure),
              ),
              _TrackingFact(
                icon: Icons.people_outline_rounded,
                label: 'PASAJEROS',
                value:
                    passengerCount != null && passengerCount > 0
                        ? '$passengerCount pax'
                        : 'Por confirmar',
              ),
              _TrackingFact(
                icon: Icons.flight_outlined,
                label: 'AERONAVE',
                value: model.isEmpty ? 'Por confirmar' : model,
              ),
              if (legs.isNotEmpty)
                _TrackingFact(
                  icon: Icons.alt_route_rounded,
                  label: 'TRAMOS',
                  value: '${legs.length}',
                ),
            ],
          ),
          if (legs.length > 1)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 4),
              shape: const Border(),
              collapsedShape: const Border(),
              minTileHeight: 48,
              iconColor: _trackingGold,
              collapsedIconColor: _trackingGold,
              title: const Text(
                'Ver itinerario completo',
                style: TextStyle(color: _trackingMuted, fontSize: 13),
              ),
              children: [
                for (var index = 1; index < legs.length; index++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${index + 1}'.padLeft(2, '0'),
                          style: const TextStyle(
                            color: _trackingGold,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${legs[index].origin.code} → ${legs[index].destination.code}',
                                style: const TextStyle(
                                  color: _trackingWhite,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (legs[index].origin.city.isNotEmpty ||
                                  legs[index].destination.city.isNotEmpty)
                                Text(
                                  '${legs[index].origin.city} · ${legs[index].destination.city}',
                                  style: const TextStyle(
                                    color: _trackingMuted,
                                    fontSize: 12,
                                  ),
                                ),
                              Text(
                                legs[index].departureAt == null
                                    ? 'Salida por confirmar'
                                    : _dateLabel(legs[index].departureAt!),
                                style: const TextStyle(
                                  color: _trackingMuted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _TrackingAirport extends StatelessWidget {
  const _TrackingAirport({
    required this.code,
    required this.city,
    this.alignRight = false,
  });
  final String code;
  final String city;
  final bool alignRight;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment:
        alignRight ? CrossAxisAlignment.end : CrossAxisAlignment.start,
    children: [
      Text(
        code.isEmpty ? 'Por confirmar' : code,
        style: const TextStyle(
          color: _trackingWhite,
          fontSize: 20,
          fontWeight: FontWeight.w700,
        ),
      ),
      if (city.isNotEmpty)
        Text(
          city,
          maxLines: 2,
          textAlign: alignRight ? TextAlign.right : TextAlign.left,
          style: const TextStyle(color: _trackingMuted, fontSize: 12),
        ),
    ],
  );
}

class _TrackingFact extends StatelessWidget {
  const _TrackingFact({
    required this.icon,
    required this.label,
    required this.value,
  });
  final IconData icon;
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 220),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: _trackingGold, size: 16),
        const SizedBox(width: 7),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: _trackingEyebrow),
              const SizedBox(height: 4),
              Text(
                value,
                softWrap: true,
                style: const TextStyle(color: _trackingWhite, fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _TimelineEventGroup extends StatelessWidget {
  const _TimelineEventGroup({
    required this.group,
    required this.isLast,
    required this.previousStatus,
  });
  final TrackingEventGroup group;
  final bool isLast;
  final String? previousStatus;

  @override
  Widget build(BuildContext context) {
    final event = group.latest;
    final status = event.status.trim().toLowerCase();
    final changed =
        previousStatus == null ||
        previousStatus!.trim().toLowerCase() != status;
    final dotColor = changed ? _trackingGold : _trackingMuted;
    final description = _activityDescription(event);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 18,
              child: Column(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    margin: const EdgeInsets.only(top: 5),
                    decoration: BoxDecoration(
                      color: changed ? dotColor : Colors.transparent,
                      shape: BoxShape.circle,
                      border: Border.all(color: dotColor, width: 1.5),
                    ),
                  ),
                  if (!isLast)
                    Expanded(
                      child: Container(
                        width: 1,
                        margin: const EdgeInsets.only(top: 5),
                        color: _trackingBorder,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.fromLTRB(12, 11, 10, 10),
                decoration: BoxDecoration(
                  color: _trackingCard,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _trackingBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (event.createdAt != null)
                      Text(
                        _dateLabel(event.createdAt!),
                        style: const TextStyle(
                          color: _trackingMuted,
                          fontSize: 11,
                        ),
                      ),
                    const SizedBox(height: 4),
                    Text(
                      trackingEventTitle(event),
                      style: const TextStyle(
                        color: _trackingWhite,
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        height: 1.25,
                      ),
                    ),
                    if (description.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        description,
                        style: const TextStyle(
                          color: _trackingMuted,
                          height: 1.35,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    if (group.count > 1) ...[
                      const SizedBox(height: 2),
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        childrenPadding: const EdgeInsets.only(bottom: 4),
                        shape: const Border(),
                        collapsedShape: const Border(),
                        minTileHeight: 44,
                        iconColor: _trackingGold,
                        collapsedIconColor: _trackingGold,
                        title: Text(
                          '${group.count} actualizaciones similares',
                          style: const TextStyle(
                            color: _trackingGold,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        children: [
                          for (final original in group.events)
                            _OriginalTrackingEvent(event: original),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OriginalTrackingEvent extends StatelessWidget {
  const _OriginalTrackingEvent({required this.event});
  final ClientOperationTimelineEvent event;

  @override
  Widget build(BuildContext context) {
    final description = _activityDescription(event);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.only(top: 8),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: _trackingBorder)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (event.createdAt != null)
            Text(
              _dateLabel(event.createdAt!),
              style: const TextStyle(color: _trackingMuted, fontSize: 11),
            ),
          Text(
            trackingEventTitle(event),
            style: const TextStyle(
              color: _trackingWhite,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (description.isNotEmpty)
            Text(
              description,
              style: const TextStyle(
                color: _trackingMuted,
                fontSize: 11,
                height: 1.35,
              ),
            ),
        ],
      ),
    );
  }
}

String _activityDescription(ClientOperationTimelineEvent event) => event
    .description
    .split('|')
    .map((part) => part.trim())
    .where((part) {
      final colon = part.indexOf(':');
      if (colon < 0) return part.isNotEmpty;
      final key = part.substring(0, colon).trim().toLowerCase();
      return key != 'estado' && key != 'workflow' && key != 'aeronave';
    })
    .map((part) {
      final colon = part.indexOf(':');
      if (colon < 0) return part;
      return '${part.substring(0, colon).trim()}: ${part.substring(colon + 1).trim()}';
    })
    .where((part) => part.isNotEmpty)
    .join(' · ');

// Kept for the existing Flight Brief drawer; the same conservative vocabulary
// is used on both entry points without changing the backend's status codes.
class ClientTrackingStatus {
  const ClientTrackingStatus(
    this.title,
    this.description, {
    this.terminal = false,
  });
  final String title;
  final String description;
  final bool terminal;
  factory ClientTrackingStatus.fromValue(String value) {
    final status = TrackingStatusPresentation.fromValue(value);
    return ClientTrackingStatus(
      status.title,
      status.description,
      terminal: status.terminal,
    );
  }
}

bool _matchesOperation(Map<String, dynamic>? request, String? operationId) {
  if (request == null || operationId == null || operationId.trim().isEmpty) {
    return false;
  }
  final operation = request['operation'];
  final reservation = request['reservation'];
  final nestedOperation = reservation is Map ? reservation['operation'] : null;
  final ids = [
    request['operation_id'],
    operation is Map ? operation['id'] : null,
    reservation is Map ? reservation['operation_id'] : null,
    nestedOperation is Map ? nestedOperation['id'] : null,
  ];
  final resolved =
      ids
          .where((value) => value != null && value.toString().trim().isNotEmpty)
          .firstOrNull;
  return resolved?.toString().trim() == operationId.trim();
}

String _textField(Map<String, dynamic> data, List<String> fields) {
  for (final field in fields) {
    final value = data[field];
    if (value is String && value.trim().isNotEmpty) return value.trim();
    if (value is num) return value.toString();
  }
  return '';
}

String _dateLabel(DateTime value) =>
    DateFormat('dd MMM yyyy · HH:mm', 'es_MX').format(value.toLocal());
const _trackingBg = Color(0xFF0B1624);
const _trackingCard = Color(0xFF142535);
const _trackingGold = Color(0xFFC8AE76);
const _trackingWhite = Color(0xFFF5F7FA);
const _trackingMuted = Color(0xFF94A3B8);
const _trackingBorder = Color(0xFF243648);
const _trackingEyebrow = TextStyle(
  color: _trackingMuted,
  fontSize: 10,
  fontWeight: FontWeight.w700,
  letterSpacing: 1,
);
