import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/client_workflow_status.dart';
import '../../../models/aeropuerto.dart';
import '../../../providers/proveedor_reservaciones.dart';
import 'pantalla_concierge_cliente.dart';

class ClientBookingConfirmationScreen extends StatelessWidget {
  const ClientBookingConfirmationScreen({
    super.key,
    required this.request,
    required this.onOpenTrips,
    this.showBackButton = true,
  });

  final Map<String, dynamic> request;
  final VoidCallback onOpenTrips;
  final bool showBackButton;

  static const _background = Color(0xFF0B1521);
  static const _gold = Color(0xFFD6B35F);

  @override
  Widget build(BuildContext context) {
    final paymentConfirmed = _isPaymentConfirmed(request);
    final airportCatalog = _airportCatalog(context);
    final segments = _segments(request, airportCatalog);
    final workflowStage = resolveClientWorkflowStage(request);
    final progressIndex = _timelineProgressIndex(
      workflowStage,
      paymentConfirmed,
    );
    final confirmationSubtitle = _confirmationSubtitle(
      workflowStage,
      paymentConfirmed,
    );

    return Scaffold(
      backgroundColor: _background,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final availableExtra =
                (constraints.maxHeight - 697)
                    .clamp(0.0, double.infinity)
                    .toDouble();
            final adaptiveGap =
                (availableExtra / 12).clamp(0.0, 12.0).toDouble();
            final stepHeight =
                30.0 +
                ((availableExtra - adaptiveGap * 6) / 7)
                    .clamp(0.0, 4.0)
                    .toDouble();
            double gap(double minimum) => minimum + adaptiveGap;

            return SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _ConfirmationHeader(showBackButton: showBackButton),
                      SizedBox(height: gap(24)),
                      Row(
                        children: [
                          const _SuccessEmblem(),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  paymentConfirmed
                                      ? 'Pago confirmado'
                                      : 'Solicitud enviada',
                                  style: const TextStyle(
                                    color: Color(0xFFF5F7FA),
                                    fontSize: 24,
                                    height: 1.08,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -.35,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  confirmationSubtitle,
                                  style: const TextStyle(
                                    color: _gold,
                                    fontSize: 13,
                                    height: 1.15,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: gap(20)),
                      _FlightSummaryCard(
                        segments: segments,
                        passengerCount: _passengerCount(request),
                        dateLabel: _flightDateSummary(segments),
                      ),
                      SizedBox(height: gap(18)),
                      _ConfirmationTimeline(
                        progressIndex: progressIndex,
                        stepHeight: stepHeight,
                      ),
                      SizedBox(height: gap(16)),
                      const _NotificationNote(),
                      SizedBox(height: gap(20)),
                      _PremiumActionButton(
                        label: 'Ver mis vuelos',
                        icon: Icons.flight_takeoff_rounded,
                        onTap: onOpenTrips,
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 48,
                        child: TextButton.icon(
                          onPressed:
                              () => Navigator.of(context).push<void>(
                                MaterialPageRoute<void>(
                                  builder:
                                      (_) => ClientConciergeScreen(
                                        request: request,
                                      ),
                                ),
                              ),
                          icon: const Icon(
                            Icons.headset_mic_outlined,
                            size: 17,
                          ),
                          label: const Text('Contactar Concierge'),
                          style: TextButton.styleFrom(
                            foregroundColor: _gold,
                            textStyle: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  int _timelineProgressIndex(String stage, bool paymentConfirmed) {
    switch (stage) {
      case 'draft':
      case 'quoted':
      case 'package_selected':
        return 0;
      case 'reserved':
        return 1;
      case 'provider_pending':
        return 2;
      case 'provider_accepted':
      case 'contract_pending':
        return 4;
      case 'contract_signed':
      case 'payment_pending':
        return 5;
      case 'payment_confirmed':
        return 6;
      case 'flight_confirmed':
      case 'tracking_live':
      case 'completed':
        return 7;
      case 'rejected':
      case 'cancelled':
        return 0;
      default:
        return paymentConfirmed ? 6 : 0;
    }
  }

  String _confirmationSubtitle(String stage, bool paymentConfirmed) {
    if (paymentConfirmed) return 'Pago validado correctamente';
    switch (stage) {
      case 'reserved':
        return 'Solicitud enviada correctamente';
      case 'provider_pending':
        return 'Proveedor notificado correctamente';
      case 'provider_accepted':
        return 'Proveedor confirmó disponibilidad';
      case 'flight_confirmed':
      case 'tracking_live':
        return 'Operación confirmada';
      case 'completed':
        return 'Vuelo completado';
      case 'rejected':
      case 'cancelled':
        return 'El estado de tu solicitud se actualizó';
      default:
        return 'Solicitud registrada correctamente';
    }
  }

  String _passengerCount(Map<String, dynamic> request) {
    final passengers =
        request['passengers'] ??
        request['passenger_count'] ??
        request['capacity'] ??
        1;
    return passengers.toString();
  }

  String _flightDateSummary(List<_FlightSegmentViewData> segments) {
    final dates = segments.map((segment) => segment.dateLabel).toSet().toList();
    if (dates.isEmpty) return 'Fecha por confirmar';
    return dates.join(' · ');
  }

  List<Airport> _airportCatalog(BuildContext context) {
    try {
      return context.read<ReservationProvider>().airports;
    } on ProviderNotFoundException {
      return const [];
    }
  }

  List<_FlightSegmentViewData> _segments(
    Map<String, dynamic> request,
    List<Airport> airportCatalog,
  ) {
    final sources = <dynamic>[
      request['legs'],
      request['segments'],
      request['routes'],
    ];

    for (final source in sources) {
      final segments = _segmentsFromList(source, airportCatalog);
      if (segments.isNotEmpty) return segments;
    }

    final requirements = request['requirements'];
    if (requirements is List) {
      final segments = <_FlightSegmentViewData>[];
      final primary = _segmentFromMap({
        'origin':
            request['origin'] ??
            request['base_airport'] ??
            request['origin_icao'],
        'destination': request['destination'] ?? request['destination_icao'],
        'origin_airport': request['origin_airport'],
        'destination_airport': request['destination_airport'],
        'origin_city': request['origin_city'],
        'destination_city': request['destination_city'],
        'origin_name': request['origin_name'],
        'destination_name': request['destination_name'],
        'departure_datetime':
            request['departure_datetime'] ??
            _joinDateAndTime(
              request['departure_date'] ??
                  request['date'] ??
                  request['start_date'] ??
                  request['flight_date'],
              request['departure_time'] ??
                  request['time'] ??
                  request['start_time'] ??
                  request['flight_time'],
            ),
      }, airportCatalog);
      if (primary != null) {
        segments.add(primary);
      }
      for (final item in requirements.whereType<Map>()) {
        final segment = _segmentFromMap(
          Map<String, dynamic>.from(item),
          airportCatalog,
        );
        if (segment != null) {
          segments.add(segment);
        }
      }
      if (segments.isNotEmpty) return segments;
    }

    final originRaw =
        request['origin'] ?? request['base_airport'] ?? request['origin_icao'];
    final destinationRaw =
        request['destination'] ?? request['destination_icao'];
    return [
      _FlightSegmentViewData(
        origin: _airportInfo(request, 'origin', originRaw, airportCatalog),
        destination: _airportInfo(
          request,
          'destination',
          destinationRaw,
          airportCatalog,
        ),
        dateLabel: _shortDate(
          request['departure_datetime'] ??
              _joinDateAndTime(
                request['departure_date'] ??
                    request['date'] ??
                    request['start_date'] ??
                    request['flight_date'],
                request['departure_time'] ??
                    request['time'] ??
                    request['start_time'] ??
                    request['flight_time'],
              ),
        ),
      ),
    ];
  }

  List<_FlightSegmentViewData> _segmentsFromList(
    dynamic source,
    List<Airport> airportCatalog,
  ) {
    if (source is! List) return const [];
    return source
        .whereType<Map>()
        .map(
          (item) =>
              _segmentFromMap(Map<String, dynamic>.from(item), airportCatalog),
        )
        .whereType<_FlightSegmentViewData>()
        .toList();
  }

  _FlightSegmentViewData? _segmentFromMap(
    Map<String, dynamic> item,
    List<Airport> airportCatalog,
  ) {
    final originRaw = item['origin'] ?? item['from'] ?? item['origin_icao'];
    final destinationRaw =
        item['destination'] ?? item['to'] ?? item['destination_icao'];
    if (originRaw == null || destinationRaw == null) return null;

    final departure =
        _firstNonEmpty(item, const ['departure_datetime', 'start_datetime']) ??
        _joinDateAndTime(item['date'], item['time']);

    return _FlightSegmentViewData(
      origin: _airportInfo(item, 'origin', originRaw, airportCatalog),
      destination: _airportInfo(
        item,
        'destination',
        destinationRaw,
        airportCatalog,
      ),
      dateLabel: _shortDate(departure),
    );
  }

  _AirportViewData _airportInfo(
    Map<String, dynamic> item,
    String prefix,
    dynamic raw,
    List<Airport> airportCatalog,
  ) {
    final airportValue = raw is Map ? raw : item['${prefix}_airport'];
    final airport =
        airportValue is Map
            ? Map<String, dynamic>.from(airportValue)
            : const <String, dynamic>{};
    String? firstValue(Iterable<dynamic> values) {
      for (final value in values) {
        final text = value?.toString().trim() ?? '';
        if (text.isNotEmpty && text.toLowerCase() != 'null') return text;
      }
      return null;
    }

    final code = firstValue([
      airport['icao'],
      airport['iata'],
      airport['code'],
      airport['airport_code'],
      airport['ident'],
      item['${prefix}_icao'],
      item['${prefix}_iata'],
      item['${prefix}_code'],
      item['${prefix}_airport_code'],
      raw is String ? raw : null,
    ]);
    final city = firstValue([
      airport['city'],
      airport['city_name'],
      airport['municipality'],
      airport['locality'],
      item['${prefix}_city'],
      item['${prefix}_municipality'],
    ]);
    final displayCode = code ?? '—';
    Airport? catalogAirport;
    for (final candidate in airportCatalog) {
      final iata = candidate.iata?.trim().toUpperCase();
      final icao = candidate.icao?.trim().toUpperCase();
      if (displayCode.toUpperCase() == iata ||
          displayCode.toUpperCase() == icao) {
        catalogAirport = candidate;
        break;
      }
    }
    final catalogCity = catalogAirport?.city.trim();
    final catalogName = catalogAirport?.name.trim();
    final airportName = firstValue([
      airport['name'],
      airport['airport_name'],
      item['${prefix}_name'],
      item['${prefix}_airport_name'],
      item['${prefix}_airport'] is String ? item['${prefix}_airport'] : null,
    ]);
    return _AirportViewData(
      code: displayCode.toUpperCase(),
      city:
          city != null && city.toLowerCase() != displayCode.toLowerCase()
              ? city
              : catalogCity != null && catalogCity.isNotEmpty
              ? catalogCity
              : airportName != null && airportName.isNotEmpty
              ? airportName
              : catalogName != null && catalogName.isNotEmpty
              ? catalogName
              : 'Ciudad por confirmar',
    );
  }

  String? _firstNonEmpty(Map<String, dynamic> item, List<String> keys) {
    for (final key in keys) {
      final value = item[key]?.toString().trim() ?? '';
      if (value.isNotEmpty && value.toLowerCase() != 'null') {
        return value;
      }
    }
    return null;
  }

  String? _joinDateAndTime(dynamic rawDate, dynamic rawTime) {
    final date = rawDate?.toString().trim() ?? '';
    final time = rawTime?.toString().trim() ?? '';
    if (date.isEmpty) return null;
    if (time.isEmpty) return date;
    return '${date}T$time';
  }

  String _shortDate(dynamic value) {
    final raw = value?.toString().trim() ?? '';
    if (raw.isEmpty) return 'Fecha por confirmar';
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return raw;
    const months = [
      'ene',
      'feb',
      'mar',
      'abr',
      'may',
      'jun',
      'jul',
      'ago',
      'sep',
      'oct',
      'nov',
      'dic',
    ];
    return '${parsed.day} ${months[parsed.month - 1]} ${parsed.year}';
  }

  bool _isPaymentConfirmed(Map<String, dynamic> request) {
    final workflow =
        request['workflow_status']?.toString().trim().toLowerCase() ?? '';
    final status = request['status']?.toString().trim().toLowerCase() ?? '';
    final paymentStatus =
        request['payment_status']?.toString().trim().toLowerCase() ?? '';

    return workflow.contains('pago confirmado') ||
        workflow.contains('payment_confirmed') ||
        paymentStatus == 'paid' ||
        paymentStatus == 'pagado' ||
        status == 'payment_confirmed' ||
        status == 'paid';
  }
}

class _FlightSegmentViewData {
  const _FlightSegmentViewData({
    required this.origin,
    required this.destination,
    required this.dateLabel,
  });

  final _AirportViewData origin;
  final _AirportViewData destination;
  final String dateLabel;
}

class _AirportViewData {
  const _AirportViewData({required this.code, required this.city});

  final String code;
  final String city;
}

class _ConfirmationHeader extends StatelessWidget {
  const _ConfirmationHeader({required this.showBackButton});

  final bool showBackButton;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          if (showBackButton) ...[
            IconButton(
              tooltip: 'Volver',
              onPressed: () => Navigator.maybePop(context),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              icon: const Icon(
                Icons.arrow_back_rounded,
                color: Colors.white,
                size: 20,
              ),
            ),
            const SizedBox(width: 4),
          ],
          const _ConfirmationBrand(),
        ],
      ),
    );
  }
}

class _ConfirmationBrand extends StatelessWidget {
  const _ConfirmationBrand();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ColorFiltered(
          colorFilter: const ColorFilter.mode(
            Color(0xFFD6B35F),
            BlendMode.srcIn,
          ),
          child: Image.asset('assets/LOGOINTERNO.png', width: 30, height: 28),
        ),
        const SizedBox(width: 6),
        const Text(
          'RED SKY  GROUP',
          style: TextStyle(
            color: Color(0xFFD6B35F),
            fontSize: 10,
            height: 1,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.1,
          ),
        ),
      ],
    );
  }
}

class _SuccessEmblem extends StatelessWidget {
  const _SuccessEmblem();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF143A30),
        border: Border.all(color: const Color(0xFF55C88B), width: 1),
      ),
      child: const Icon(
        Icons.check_rounded,
        color: Color(0xFF55C88B),
        size: 25,
      ),
    );
  }
}

class _FlightSummaryCard extends StatelessWidget {
  const _FlightSummaryCard({
    required this.segments,
    required this.passengerCount,
    required this.dateLabel,
  });

  final List<_FlightSegmentViewData> segments;
  final String passengerCount;
  final String dateLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF111F2E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF223243), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var index = 0; index < segments.length; index++) ...[
            _AirportRouteRow(segment: segments[index]),
            if (index != segments.length - 1) ...[
              const SizedBox(height: 7),
              const Divider(height: 1, color: Color(0xFF223243)),
              const SizedBox(height: 7),
            ],
          ],
          const SizedBox(height: 8),
          const Divider(height: 1, color: Color(0xFF223243)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                flex: 5,
                child: _TicketMeta(
                  icon: Icons.calendar_today_rounded,
                  label: dateLabel,
                  scaleToFit: true,
                ),
              ),
              Expanded(
                flex: 4,
                child: _TicketMeta(
                  icon: Icons.person_outline_rounded,
                  label:
                      '$passengerCount ${passengerCount == '1' ? 'pasajero' : 'pasajeros'}',
                ),
              ),
              Expanded(
                flex: 3,
                child: _TicketMeta(
                  icon: Icons.route_rounded,
                  label:
                      '${segments.length} ${segments.length == 1 ? 'tramo' : 'tramos'}',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AirportRouteRow extends StatelessWidget {
  const _AirportRouteRow({required this.segment});

  final _FlightSegmentViewData segment;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: _AirportLabel(airport: segment.origin)),
        SizedBox(
          width: 54,
          height: 30,
          child: Stack(
            alignment: Alignment.center,
            children: [
              const Divider(color: Color(0xFF526375), thickness: 1),
              Container(
                padding: const EdgeInsets.all(4),
                color: const Color(0xFF111F2E),
                child: const Icon(
                  Icons.flight_rounded,
                  color: Color(0xFFD6B35F),
                  size: 18,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _AirportLabel(airport: segment.destination, alignRight: true),
        ),
      ],
    );
  }
}

class _AirportLabel extends StatelessWidget {
  const _AirportLabel({required this.airport, this.alignRight = false});

  final _AirportViewData airport;
  final bool alignRight;

  @override
  Widget build(BuildContext context) {
    final alignment =
        alignRight ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    return Column(
      crossAxisAlignment: alignment,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          airport.code,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Color(0xFFF5F7FA),
            fontSize: 23,
            height: 1,
            fontWeight: FontWeight.w700,
            letterSpacing: .4,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          airport.city,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: alignRight ? TextAlign.right : TextAlign.left,
          style: const TextStyle(
            color: Color(0xFF94A3B8),
            fontSize: 11,
            height: 1.1,
          ),
        ),
      ],
    );
  }
}

class _TicketMeta extends StatelessWidget {
  const _TicketMeta({
    required this.icon,
    required this.label,
    this.scaleToFit = false,
  });

  final IconData icon;
  final String label;
  final bool scaleToFit;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: const Color(0xFF94A3B8), size: 14),
        const SizedBox(width: 4),
        Expanded(
          child:
              scaleToFit
                  ? FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      label,
                      maxLines: 1,
                      softWrap: false,
                      style: _style,
                    ),
                  )
                  : Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _style,
                  ),
        ),
      ],
    );
  }

  static const _style = TextStyle(
    color: Color(0xFFCBD5E1),
    fontSize: 10,
    fontWeight: FontWeight.w500,
  );
}

class _ConfirmationTimeline extends StatelessWidget {
  const _ConfirmationTimeline({
    required this.progressIndex,
    required this.stepHeight,
  });

  final int progressIndex;
  final double stepHeight;

  @override
  Widget build(BuildContext context) {
    const labels = [
      'Solicitud enviada',
      'Proveedor notificado',
      'Revisión operativa',
      'Confirmación',
      'Contrato',
      'Pago',
      'Vuelo listo',
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF111F2E),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF223243)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Seguimiento',
                style: TextStyle(
                  color: Color(0xFFF5F7FA),
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '$progressIndex de 7 completadas',
                style: const TextStyle(
                  color: Color(0xFF94A3B8),
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              for (var index = 0; index < labels.length; index++)
                Expanded(
                  child: Container(
                    height: 4,
                    margin: EdgeInsets.only(
                      right: index == labels.length - 1 ? 0 : 4,
                    ),
                    decoration: BoxDecoration(
                      color:
                          index < progressIndex
                              ? const Color(0xFF55C88B)
                              : index == progressIndex &&
                                  progressIndex < labels.length
                              ? const Color(0xFFD6B35F)
                              : const Color(0xFF334155),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 5),
          for (var index = 0; index < labels.length; index++)
            _TimelineStep(
              label: labels[index],
              complete: index < progressIndex,
              current: index == progressIndex && progressIndex < labels.length,
              isLast: index == labels.length - 1,
              connectorComplete: index + 1 < progressIndex,
              connectorCurrent: index + 1 == progressIndex,
              height: stepHeight,
            ),
        ],
      ),
    );
  }
}

class _TimelineStep extends StatelessWidget {
  const _TimelineStep({
    required this.label,
    required this.complete,
    required this.current,
    required this.isLast,
    required this.connectorComplete,
    required this.connectorCurrent,
    required this.height,
  });

  final String label;
  final bool complete;
  final bool current;
  final bool isLast;
  final bool connectorComplete;
  final bool connectorCurrent;
  final double height;

  @override
  Widget build(BuildContext context) {
    final color =
        complete
            ? const Color(0xFF55C88B)
            : current
            ? const Color(0xFFD6B35F)
            : const Color(0xFF64748B);

    return SizedBox(
      height: height,
      child: Row(
        children: [
          SizedBox(
            width: 20,
            child: Column(
              children: [
                Icon(
                  complete
                      ? Icons.check_circle_rounded
                      : current
                      ? Icons.radio_button_checked_rounded
                      : Icons.circle_outlined,
                  color: color,
                  size: 17,
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 1,
                      color:
                          connectorComplete
                              ? const Color(0xFF55C88B).withValues(alpha: .72)
                              : connectorCurrent
                              ? const Color(0xFFD6B35F).withValues(alpha: .72)
                              : const Color(0xFF334155),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color:
                    complete || current
                        ? const Color(0xFFF5F7FA)
                        : const Color(0xFF94A3B8),
                fontSize: 13,
                height: 1,
                fontWeight: current ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
          if (current)
            Text(
              'En proceso',
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
        ],
      ),
    );
  }
}

class _NotificationNote extends StatelessWidget {
  const _NotificationNote();

  @override
  Widget build(BuildContext context) {
    return const Row(
      children: [
        Icon(
          Icons.notifications_none_rounded,
          color: Color(0xFFD6B35F),
          size: 16,
        ),
        SizedBox(width: 7),
        Expanded(
          child: Text(
            'Te notificaremos cuando exista una actualización de tu solicitud',
            style: TextStyle(
              color: Color(0xFF94A3B8),
              fontSize: 12,
              height: 1.2,
            ),
          ),
        ),
      ],
    );
  }
}

class _PremiumActionButton extends StatelessWidget {
  const _PremiumActionButton({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: Material(
        color: const Color(0xFFD6B35F),
        borderRadius: BorderRadius.circular(13),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(13),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: const Color(0xFF0B1521), size: 19),
              const SizedBox(width: 9),
              Text(
                label,
                style: const TextStyle(
                  color: Color(0xFF0B1521),
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 8),
              const Icon(
                Icons.arrow_forward_rounded,
                color: Color(0xFF0B1521),
                size: 17,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
