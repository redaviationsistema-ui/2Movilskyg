import 'dart:ui';

import 'package:flutter/material.dart';

import 'client_payment_shared_widgets.dart';

class ClientFlightPaymentView extends StatelessWidget {
  const ClientFlightPaymentView({
    super.key,
    required this.showBackButton,
    required this.hasCustomBack,
    required this.onBack,
    required this.request,
    required this.route,
    required this.passengerCount,
    required this.aircraftLabel,
    required this.departureLabel,
    required this.paymentBreakdown,
    required this.checkoutDescription,
    required this.checkoutStatus,
    required this.reservationPaymentConfirmed,
    required this.waitingForReservationCheckoutReturn,
    required this.submitting,
    required this.paymentMethod,
    required this.inlineMessage,
    required this.messageColor,
    required this.emailController,
    required this.cardPaymentPanel,
    required this.linkPaymentPanel,
    this.financialSummary = const SizedBox.shrink(),
    required this.onSelectCard,
    required this.onSelectLink,
    required this.showTripsShortcut,
    required this.onOpenTrips,
    required this.ctaLabel,
    required this.onPrimaryAction,
    required this.isPrimaryEnabled,
    required this.isLoading,
    this.presentationTitle = 'Pago seguro',
    this.presentationStatus = 'Actualizando estado',
    this.presentationMessage = '',
    this.onRefreshStatus,
  });

  final bool showBackButton;
  final bool hasCustomBack;
  final VoidCallback onBack;
  final Map<String, dynamic> request;
  final String route;
  final String passengerCount;
  final String aircraftLabel;
  final String departureLabel;
  final List<PaymentBreakdownItem> paymentBreakdown;
  final String checkoutDescription;
  final String checkoutStatus;
  final bool reservationPaymentConfirmed;
  final bool waitingForReservationCheckoutReturn;
  final bool submitting;
  final String paymentMethod;
  final String inlineMessage;
  final Color messageColor;
  final TextEditingController emailController;
  final Widget cardPaymentPanel;
  final Widget linkPaymentPanel;
  final Widget financialSummary;
  final VoidCallback onSelectCard;
  final VoidCallback onSelectLink;
  final bool showTripsShortcut;
  final VoidCallback onOpenTrips;
  final String ctaLabel;
  final VoidCallback? onPrimaryAction;
  final bool isPrimaryEnabled;
  final bool isLoading;
  final String presentationTitle;
  final String presentationStatus;
  final String presentationMessage;
  final VoidCallback? onRefreshStatus;

  static const _background = Color(0xFF07111D);

  @override
  Widget build(BuildContext context) {
    final passengerLabel =
        '$passengerCount ${passengerCount == '1' ? 'pasajero' : 'pasajeros'}';

    return Scaffold(
      backgroundColor: _background,
      bottomNavigationBar: _PremiumPaymentFooter(
        ctaLabel: ctaLabel,
        enabled: isPrimaryEnabled,
        loading: isLoading,
        onPressed: onPrimaryAction,
      ),
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: _PaymentHeader(
                  showBack: showBackButton || hasCustomBack,
                  onBack: onBack,
                  title: presentationTitle,
                  status: presentationStatus,
                  message: presentationMessage,
                  onRefresh: onRefreshStatus,
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  _CharterTripSummaryCard(
                    request: request,
                    route: route,
                    aircraftLabel: aircraftLabel,
                    passengerLabel: passengerLabel,
                    departureLabel: departureLabel,
                  ),
                  const SizedBox(height: 20),
                  financialSummary,
                  const SizedBox(height: 20),
                  _StripeSecurityCard(
                    confirmed: reservationPaymentConfirmed,
                    busy: waitingForReservationCheckoutReturn || submitting,
                  ),
                  const SizedBox(height: 16),
                  _ContactInformationRow(
                    controller: emailController,
                    showTripsShortcut: showTripsShortcut,
                    onOpenTrips: onOpenTrips,
                  ),
                  if (inlineMessage.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _PaymentInlineMessage(
                      message: inlineMessage,
                      color: messageColor,
                    ),
                  ],
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PaymentHeader extends StatelessWidget {
  const _PaymentHeader({
    required this.showBack,
    required this.onBack,
    required this.title,
    required this.status,
    required this.message,
    required this.onRefresh,
  });

  final bool showBack;
  final VoidCallback onBack;
  final String title;
  final String status;
  final String message;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final normalizedStatus = status.toLowerCase();
    final badgeColor =
        normalizedStatus.contains('completado') ||
                normalizedStatus.contains('confirmado')
            ? const Color(0xFF69D6A0)
            : normalizedStatus.contains('no completado') ||
                normalizedStatus.contains('cancelado')
            ? const Color(0xFFEF7777)
            : normalizedStatus.contains('actualizando')
            ? const Color(0xFF98A6B8)
            : const Color(0xFFD5B66D);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (showBack) ...[
              InkWell(
                onTap: onBack,
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF101C2D),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: .09),
                    ),
                  ),
                  child: const Icon(
                    Icons.arrow_back_rounded,
                    color: Colors.white,
                    size: 21,
                  ),
                ),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 27,
                  height: 1,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.6,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: badgeColor.withValues(alpha: .09),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: badgeColor.withValues(alpha: .34)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.verified_user_outlined,
                    color: badgeColor,
                    size: 15,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    status,
                    style: TextStyle(
                      color: badgeColor,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (message.isNotEmpty) ...[
          const SizedBox(height: 9),
          Text(
            message,
            style: const TextStyle(color: Color(0xFF98A6B8), fontSize: 12),
          ),
        ],
        if (onRefresh != null)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: onRefresh,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Actualizar información'),
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFC9AA65),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ),
      ],
    );
  }
}

class _CharterTripSummaryCard extends StatefulWidget {
  const _CharterTripSummaryCard({
    required this.request,
    required this.route,
    required this.aircraftLabel,
    required this.passengerLabel,
    required this.departureLabel,
  });

  final Map<String, dynamic> request;
  final String route;
  final String aircraftLabel;
  final String passengerLabel;
  final String departureLabel;

  @override
  State<_CharterTripSummaryCard> createState() =>
      _CharterTripSummaryCardState();
}

class _CharterTripSummaryCardState extends State<_CharterTripSummaryCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final itinerary = _PaymentItinerary.fromRequest(widget.request);
    final requestData = _paymentAsMap(widget.request['data']);
    final reservation = _paymentAsMap(widget.request['reservation']);
    final visible =
        itinerary.segments.length > 2 && !_expanded
            ? itinerary.segments.take(2).toList()
            : itinerary.segments;
    final passengers = _paymentFirst(
      [widget.request, requestData, reservation],
      const ['passengers', 'passenger_count', 'pax'],
    );
    final imageUrl = _paymentFirst(
      [
        widget.request,
        requestData,
        reservation,
        _paymentAsMap(widget.request['aircraft']),
        _paymentAsMap(widget.request['aircraft_snapshot']),
      ],
      const ['aircraft_image_url', 'image_url', 'imageUrl', 'photo_url'],
    );
    final aircraft =
        itinerary.aircraft.isNotEmpty
            ? itinerary.aircraft
            : widget.aircraftLabel;

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF131F2F),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF293748)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 100,
            child: Stack(
              fit: StackFit.expand,
              children: [
                imageUrl.isEmpty
                    ? Image.asset(
                      'assets/login/image.jpg',
                      fit: BoxFit.cover,
                      alignment: Alignment.centerRight,
                    )
                    : Image.network(
                      imageUrl,
                      fit: BoxFit.cover,
                      alignment: Alignment.centerRight,
                      errorBuilder:
                          (_, _, _) => Image.asset(
                            'assets/login/image.jpg',
                            fit: BoxFit.cover,
                            alignment: Alignment.centerRight,
                          ),
                    ),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Color(0xFF131F2F),
                        Color(0xE6131F2F),
                        Color(0x66131F2F),
                      ],
                      stops: [0, .62, 1],
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(15),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Text(
                        'VUELO CHÁRTER',
                        style: TextStyle(
                          color: Color(0xFFC9AA65),
                          fontSize: 10,
                          letterSpacing: 1,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 5),
                      const Text(
                        'Tu viaje privado',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Color(0xFFF8FAFC),
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        itinerary.label,
                        style: const TextStyle(
                          color: Color(0xFFC9AA65),
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (aircraft.isNotEmpty)
                      Flexible(
                        child: Text(
                          aircraft,
                          textAlign: TextAlign.end,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF98A6B8),
                            fontSize: 11,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                for (var index = 0; index < visible.length; index++) ...[
                  if (index > 0) const SizedBox(height: 7),
                  _PaymentSegmentTile(
                    segment: visible[index],
                    number: index + 1,
                    mode: itinerary.mode,
                    passengerLabel:
                        passengers.isEmpty
                            ? widget.passengerLabel
                            : '$passengers ${passengers == '1' ? 'pasajero' : 'pasajeros'}',
                    fallbackAircraft: aircraft,
                  ),
                ],
                if (itinerary.segments.isEmpty) ...[
                  Text(
                    widget.route.replaceAll('->', '→'),
                    style: const TextStyle(
                      color: Color(0xFFF8FAFC),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    widget.departureLabel,
                    style: const TextStyle(
                      color: Color(0xFF98A6B8),
                      fontSize: 12,
                    ),
                  ),
                ],
                if (itinerary.segments.length > 2)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setState(() => _expanded = !_expanded),
                      icon: Icon(
                        _expanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 18,
                      ),
                      label: Text(
                        _expanded ? 'Mostrar menos' : 'Ver itinerario completo',
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFFC9AA65),
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PaymentSegmentTile extends StatelessWidget {
  const _PaymentSegmentTile({
    required this.segment,
    required this.number,
    required this.mode,
    required this.passengerLabel,
    required this.fallbackAircraft,
  });

  final _PaymentItinerarySegment segment;
  final int number;
  final String mode;
  final String passengerLabel;
  final String fallbackAircraft;

  @override
  Widget build(BuildContext context) {
    final heading =
        mode == 'round_trip'
            ? (number == 1 ? 'Vuelo de ida' : 'Vuelo de regreso')
            : mode == 'one_way'
            ? 'Vuelo sencillo'
            : 'Tramo $number';
    final origin =
        segment.originCode.isNotEmpty ? segment.originCode : segment.originCity;
    final destination =
        segment.destinationCode.isNotEmpty
            ? segment.destinationCode
            : segment.destinationCity;
    final route = [
      origin,
      destination,
    ].where((item) => item.isNotEmpty).join('  →  ');
    final cities = [
      segment.originCity,
      segment.destinationCity,
    ].where((item) => item.isNotEmpty).join('  ·  ');
    final dateTime = [
      segment.date,
      segment.time,
    ].where((item) => item.isNotEmpty).join(' · ');
    final aircraft =
        segment.aircraft.isNotEmpty ? segment.aircraft : fallbackAircraft;
    final passengers =
        segment.passengers.isNotEmpty
            ? '${segment.passengers} ${segment.passengers == '1' ? 'pasajero' : 'pasajeros'}'
            : passengerLabel;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF182637),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            heading,
            style: const TextStyle(
              color: Color(0xFFF8FAFC),
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (route.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              route,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Color(0xFFF8FAFC),
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
          if (cities.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              cities,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFF98A6B8), fontSize: 11),
            ),
          ],
          if (dateTime.isNotEmpty ||
              aircraft.isNotEmpty ||
              passengers.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              [
                dateTime,
                if (aircraft.isNotEmpty) aircraft,
                if (passengers.isNotEmpty) passengers,
              ].join('  ·  '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFF98A6B8), fontSize: 10.5),
            ),
          ],
          if (segment.arrivalTime.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              'Llegada ${segment.arrivalTime}',
              style: const TextStyle(color: Color(0xFF98A6B8), fontSize: 10.5),
            ),
          ],
        ],
      ),
    );
  }
}

class _PaymentItinerarySegment {
  const _PaymentItinerarySegment({
    this.originCode = '',
    this.originCity = '',
    this.destinationCode = '',
    this.destinationCity = '',
    this.date = '',
    this.time = '',
    this.arrivalTime = '',
    this.aircraft = '',
    this.passengers = '',
  });
  final String originCode;
  final String originCity;
  final String destinationCode;
  final String destinationCity;
  final String date;
  final String time;
  final String arrivalTime;
  final String aircraft;
  final String passengers;
  String get identity =>
      '$originCode|$originCity|$destinationCode|$destinationCity|$date|$time'
          .toLowerCase();

  _PaymentItinerarySegment reversed({
    required String date,
    required String time,
    required String aircraft,
  }) => _PaymentItinerarySegment(
    originCode: destinationCode,
    originCity: destinationCity,
    destinationCode: originCode,
    destinationCity: originCity,
    date: date,
    time: time,
    aircraft: aircraft,
    passengers: passengers,
  );

  factory _PaymentItinerarySegment.fromMap(Map<String, dynamic> map) {
    String value(List<String> keys) => _paymentFirst([map], keys);
    (String, String) airport(String prefix) {
      final airportMap = _paymentAsMap(map['${prefix}_airport'] ?? map[prefix]);
      final code = value([
        '${prefix}_icao',
        '${prefix}_icao_code',
        '${prefix}_airport_icao',
        '${prefix}_airport_code',
        '${prefix}_code',
      ]);
      final city = value(['${prefix}_city', '${prefix}_airport_city']);
      final raw = map[prefix];
      final airportCode =
          code.isNotEmpty
              ? code
              : _paymentFirst(
                [airportMap],
                const ['icao_code', 'icao', 'code'],
              );
      final airportCity =
          city.isNotEmpty
              ? city
              : _paymentFirst([airportMap], const ['city', 'name', 'location']);
      if (raw is String && RegExp(r'^[A-Za-z0-9]{3,4}$').hasMatch(raw.trim())) {
        return (airportCode.isEmpty ? raw.trim() : airportCode, airportCity);
      }
      return (
        airportCode,
        airportCity.isNotEmpty
            ? airportCity
            : raw is String
            ? raw.trim()
            : '',
      );
    }

    final origin = airport('origin');
    final destination = airport('destination');
    final rawDateTime = value([
      'departure_datetime',
      'departure_at',
      'start_datetime',
      'date',
    ]);
    final parsed = _paymentSplitDateTime(rawDateTime);
    final time =
        parsed.$2.isNotEmpty
            ? parsed.$2
            : value(['departure_time', 'time', 'start_time']);
    final arrivalRaw = value([
      'arrival_datetime',
      'arrival_at',
      'estimated_arrival_datetime',
    ]);
    final arrival = _paymentSplitDateTime(arrivalRaw);
    return _PaymentItinerarySegment(
      originCode: origin.$1,
      originCity: origin.$2,
      destinationCode: destination.$1,
      destinationCity: destination.$2,
      date: parsed.$1,
      time: time,
      arrivalTime:
          arrival.$2.isNotEmpty
              ? arrival.$2
              : value(['arrival_time', 'estimated_arrival_time']),
      aircraft: value([
        'aircraft_name',
        'aircraft_model',
        'assigned_aircraft_model',
        'aircraft_type',
      ]),
      passengers: value(['passengers', 'passenger_count', 'pax']),
    );
  }
}

class _PaymentItinerary {
  const _PaymentItinerary(this.segments, this.mode, this.aircraft);
  final List<_PaymentItinerarySegment> segments;
  final String mode;
  final String aircraft;
  String get label => switch (mode) {
    'round_trip' => 'Viaje redondo',
    'multi_leg' => 'Vuelo multidestino',
    _ => 'Vuelo sencillo',
  };

  factory _PaymentItinerary.fromRequest(Map<String, dynamic> request) {
    final data = _paymentAsMap(request['data']);
    final reservation = _paymentAsMap(request['reservation']);
    final dataReservation = _paymentAsMap(data['reservation']);
    final flightRequest = _paymentAsMap(request['flight_request']);
    final dataFlightRequest = _paymentAsMap(data['flight_request']);
    final sources = [
      request,
      data,
      reservation,
      dataReservation,
      flightRequest,
      dataFlightRequest,
    ];
    List<dynamic> raw = const [];
    for (final source in sources) {
      for (final key in const [
        'legs',
        'itinerary_segments',
        'flight_segments',
        'segments',
      ]) {
        if (source[key] is List && (source[key] as List).isNotEmpty) {
          raw = source[key] as List;
          break;
        }
      }
      if (raw.isNotEmpty) break;
    }
    final segments = <_PaymentItinerarySegment>[];
    final root = sources.firstWhere(
      (source) =>
          source.containsKey('origin') ||
          source.containsKey('origin_icao') ||
          source.containsKey('origin_airport_icao') ||
          source.containsKey('departure_datetime'),
      orElse: () => request,
    );
    List<dynamic> requirements = const [];
    for (final source in sources) {
      if (source['requirements'] is List &&
          (source['requirements'] as List).isNotEmpty) {
        requirements = source['requirements'] as List;
        break;
      }
    }
    final records = raw.isNotEmpty ? raw : [root, ...requirements];
    for (final item in records) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final type =
          _paymentFirst(
            [map],
            const [
              'segment_type',
              'leg_type',
              'flight_purpose',
              'purpose',
              'movement_type',
            ],
          ).toLowerCase();
      if (map['is_repositioning'] == true ||
          map['is_positioning'] == true ||
          map['is_ferry'] == true ||
          type.contains('reposition') ||
          type.contains('positioning') ||
          type.contains('ferry') ||
          type.contains('reposicion')) {
        continue;
      }
      final segment = _PaymentItinerarySegment.fromMap(map);
      if ((segment.originCode.isNotEmpty ||
              segment.destinationCode.isNotEmpty ||
              segment.originCity.isNotEmpty ||
              segment.destinationCity.isNotEmpty) &&
          !segments.any((value) => value.identity == segment.identity)) {
        segments.add(segment);
      }
    }
    final tripType = _paymentFirst(sources, const [
      'trip_type',
      'tripType',
      'journey_type',
    ]).toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final mode = switch (tripType) {
      'roundtrip' || 'round' || 'return' => 'round_trip',
      'multileg' || 'multicity' || 'multiway' => 'multi_leg',
      'oneway' || 'single' || 'singleleg' => 'one_way',
      _ =>
        segments.length > 2
            ? 'multi_leg'
            : segments.length == 2 &&
                segments.first.originCode == segments.last.destinationCode &&
                segments.first.destinationCode == segments.last.originCode
            ? 'round_trip'
            : segments.length > 1
            ? 'multi_leg'
            : 'one_way',
    };
    if (mode == 'round_trip' && segments.length == 1) {
      final returnDateTime = _paymentFirst(sources, const [
        'return_datetime',
        'return_departure_datetime',
        'return_at',
      ]);
      final returnDate = _paymentFirst(sources, const ['return_date']);
      final returnTime = _paymentFirst(sources, const ['return_time']);
      final parts = _paymentSplitDateTime(
        returnDateTime.isNotEmpty ? returnDateTime : returnDate,
      );
      final returnDateParts = _paymentSplitDateTime(returnDate);
      final date = returnDateTime.isNotEmpty ? parts.$1 : returnDateParts.$1;
      final time =
          returnDateTime.isNotEmpty
              ? (parts.$2.isNotEmpty ? parts.$2 : returnTime)
              : returnTime.isNotEmpty
              ? returnTime
              : returnDateParts.$2;
      if (date.isNotEmpty || time.isNotEmpty) {
        final outbound = segments.single;
        segments.add(
          outbound.reversed(
            date: date,
            time: time,
            aircraft: _paymentFirst(sources, const [
              'return_aircraft_name',
              'return_aircraft_model',
            ]),
          ),
        );
      }
    }
    final aircraft = _paymentFirst(sources, const [
      'aircraft_name',
      'aircraft_model',
      'assigned_aircraft_model',
      'aircraft_type',
    ]);
    return _PaymentItinerary(List.unmodifiable(segments), mode, aircraft);
  }
}

Map<String, dynamic> _paymentAsMap(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : const {};

String _paymentFirst(List<Map<String, dynamic>> sources, List<String> keys) {
  for (final source in sources) {
    for (final key in keys) {
      final value = source[key];
      if (value is Map) {
        for (final nestedKey in const [
          'name',
          'city',
          'model',
          'icao_code',
          'icao',
          'code',
        ]) {
          final nested = value[nestedKey]?.toString().trim() ?? '';
          if (nested.isNotEmpty && nested.toLowerCase() != 'null') {
            return nested;
          }
        }
      } else {
        final text = value?.toString().trim() ?? '';
        if (text.isNotEmpty && text.toLowerCase() != 'null') return text;
      }
    }
  }
  return '';
}

(String, String) _paymentSplitDateTime(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return ('', '');
  final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(value);
  var date = value.split(RegExp(r'[T ]')).first;
  if (match != null) {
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
    final month = int.tryParse(match.group(2)!);
    final day = int.tryParse(match.group(3)!);
    final year = match.group(1)!;
    if (month != null && month >= 1 && month <= 12 && day != null) {
      date = '$day ${months[month - 1]} $year';
    }
  }
  final time =
      RegExp(r'(?:T|\s)(\d{1,2}:\d{2})').firstMatch(value)?.group(1) ?? '';
  return (date, time);
}

class _StripeSecurityCard extends StatelessWidget {
  const _StripeSecurityCard({required this.confirmed, required this.busy});

  final bool confirmed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final statusColor =
        confirmed ? const Color(0xFF69D6A0) : const Color(0xFFC9AA65);
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: const Color(0xFF131F2F),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: statusColor.withValues(alpha: .18)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: statusColor.withValues(alpha: .1),
            ),
            child:
                busy
                    ? const Padding(
                      padding: EdgeInsets.all(10),
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Color(0xFF30D158),
                      ),
                    )
                    : Icon(
                      confirmed
                          ? Icons.check_circle_rounded
                          : Icons.shield_outlined,
                      color: statusColor,
                      size: 20,
                    ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Tu pago está protegido',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 3),
                const Text(
                  'El procesamiento se realiza de forma segura mediante Stripe.',
                  style: TextStyle(color: Color(0xFF98A6B8), fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ContactInformationRow extends StatelessWidget {
  const _ContactInformationRow({
    required this.controller,
    required this.showTripsShortcut,
    required this.onOpenTrips,
  });

  final TextEditingController controller;
  final bool showTripsShortcut;
  final VoidCallback onOpenTrips;

  Future<void> _editEmail(BuildContext context) async {
    final updatedEmail = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder:
          (sheetContext) => Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
            ),
            child: Container(
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 24),
              decoration: const BoxDecoration(
                color: Color(0xFF101C2D),
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: _EditEmailSheet(initialValue: controller.text),
            ),
          ),
    );
    if (updatedEmail != null) {
      controller.text = updatedEmail;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: const Color(0xFF101C2D),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: .08)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.mail_outline_rounded,
            color: Color(0xFFD8B15D),
            size: 21,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Correo',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: .48),
                    fontSize: 10,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  controller.text.trim().isEmpty
                      ? 'Correo por confirmar'
                      : controller.text.trim(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          if (showTripsShortcut)
            TextButton(onPressed: onOpenTrips, child: const Text('Mis vuelos'))
          else
            TextButton(
              onPressed: () => _editEmail(context),
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFFD8B15D),
              ),
              child: const Text(
                'Editar',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
        ],
      ),
    );
  }
}

class _EditEmailSheet extends StatefulWidget {
  const _EditEmailSheet({required this.initialValue});

  final String initialValue;

  @override
  State<_EditEmailSheet> createState() => _EditEmailSheetState();
}

class _EditEmailSheetState extends State<_EditEmailSheet> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white24,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'Correo de contacto',
            style: TextStyle(
              color: Colors.white,
              fontSize: 21,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: TextInputType.emailAddress,
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              filled: true,
              fillColor: const Color(0xFF07111D),
              hintText: 'correo@empresa.com',
              hintStyle: const TextStyle(color: Colors.white38),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: Colors.white12),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: Color(0xFFD8B15D)),
              ),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () {
                Navigator.pop(context, _controller.text.trim());
              },
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
                backgroundColor: const Color(0xFFD8B15D),
                foregroundColor: const Color(0xFF07111D),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: const Text(
                'Guardar',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PaymentInlineMessage extends StatelessWidget {
  const _PaymentInlineMessage({required this.message, required this.color});

  final String message;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: .22)),
      ),
      child: Text(
        message,
        style: TextStyle(
          color: color,
          fontSize: 12,
          height: 1.35,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _PremiumPaymentFooter extends StatelessWidget {
  const _PremiumPaymentFooter({
    required this.ctaLabel,
    required this.enabled,
    required this.loading,
    required this.onPressed,
  });

  final String ctaLabel;
  final bool enabled;
  final bool loading;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 34, sigmaY: 34),
        child: SafeArea(
          top: false,
          child: Container(
            padding: const EdgeInsets.fromLTRB(18, 11, 18, 12),
            decoration: BoxDecoration(
              color: const Color(0xFF0A1523).withValues(alpha: .94),
              border: Border(
                top: BorderSide(color: Colors.white.withValues(alpha: .08)),
              ),
            ),
            child: Semantics(
              button: true,
              enabled: enabled && !loading,
              label: ctaLabel,
              child: GestureDetector(
                onTap: enabled && !loading ? onPressed : null,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  height: 56,
                  decoration: BoxDecoration(
                    gradient:
                        enabled
                            ? const LinearGradient(
                              colors: [Color(0xFFF0D184), Color(0xFFD8AA45)],
                            )
                            : null,
                    color: enabled ? null : const Color(0xFF273242),
                    borderRadius: BorderRadius.circular(18),
                    boxShadow:
                        enabled
                            ? [
                              BoxShadow(
                                color: const Color(
                                  0xFFD8B15D,
                                ).withValues(alpha: .16),
                                blurRadius: 20,
                                offset: const Offset(0, 8),
                              ),
                            ]
                            : null,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (loading)
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Color(0xFF07111D),
                          ),
                        )
                      else
                        Icon(
                          Icons.lock_rounded,
                          color:
                              enabled
                                  ? const Color(0xFF07111D)
                                  : Colors.white38,
                          size: 19,
                        ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          ctaLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color:
                                enabled
                                    ? const Color(0xFF07111D)
                                    : Colors.white38,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
