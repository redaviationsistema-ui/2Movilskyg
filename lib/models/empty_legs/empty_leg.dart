typedef _Json = Map<String, dynamic>;

class EmptyLeg {
  const EmptyLeg({
    required this.id,
    this.aircraft,
    this.origin,
    this.destination,
    this.departure,
    this.arrival,
    this.departureLocal,
    this.arrivalLocal,
    this.originTimezone,
    this.destinationTimezone,
    this.publication,
    this.operatorName,
  });

  final int id;
  final EmptyLegAircraft? aircraft;
  final EmptyLegAirport? origin;
  final EmptyLegAirport? destination;
  final DateTime? departure;
  final DateTime? arrival;
  final String? departureLocal, arrivalLocal;
  final String? originTimezone, destinationTimezone;
  final EmptyLegPublication? publication;
  final String? operatorName;

  static EmptyLeg? fromJson(Object? value) {
    if (value is! _Json) return null;
    final id = _integer(value['id']);
    if (id == null || id < 1) return null;
    return EmptyLeg(
      id: id,
      aircraft: EmptyLegAircraft.fromJson(value['aircraft']),
      origin: EmptyLegAirport.fromJson(value['origin_airport']),
      destination: EmptyLegAirport.fromJson(value['destination_airport']),
      departure: _instant(value['departure_at']),
      arrival: _instant(value['arrival_at']),
      departureLocal: _text(value['departure_local']),
      arrivalLocal: _text(value['arrival_local']),
      originTimezone: _text(value['origin_timezone']),
      destinationTimezone: _text(value['destination_timezone']),
      publication: EmptyLegPublication.fromJson(value['publication']),
      operatorName:
          value['provider'] is _Json
              ? _text((value['provider'] as _Json)['name'])
              : null,
    );
  }

  Duration? get duration {
    final start = departure;
    final end = arrival;
    return start != null && end != null && end.isAfter(start)
        ? end.difference(start)
        : null;
  }
}

class EmptyLegAircraft {
  const EmptyLegAircraft({
    this.id,
    this.model,
    this.registration,
    this.category,
    this.capacity,
  });
  final int? id;
  final String? model, registration;
  final String? category;
  final int? capacity;

  static EmptyLegAircraft? fromJson(Object? value) {
    if (value is! _Json) return null;
    return EmptyLegAircraft(
      id: _integer(value['id']),
      model: _text(value['model']),
      registration: _text(value['registration']),
      category: _text(value['category']),
      capacity: _integer(value['capacity']),
    );
  }
}

class EmptyLegAirport {
  const EmptyLegAirport({
    this.id,
    this.name,
    this.city,
    this.country,
    this.iata,
    this.icao,
    this.timezone,
  });
  final int? id;
  final String? name;
  final String? city;
  final String? country;
  final String? iata;
  final String? icao;
  final String? timezone;

  String get label {
    final parts = [city ?? name, iata ?? icao].whereType<String>();
    return parts.isEmpty ? 'Aeropuerto sin datos' : parts.join(' · ');
  }

  static EmptyLegAirport? fromJson(Object? value) {
    if (value is! _Json) return null;
    return EmptyLegAirport(
      id: _integer(value['id']),
      name: _text(value['name']),
      city: _text(value['city']),
      country: _text(value['country']),
      iata: _text(value['iata']),
      icao: _text(value['icao']),
      timezone: _text(value['timezone']),
    );
  }
}

class EmptyLegPublication {
  const EmptyLegPublication({
    this.status,
    this.offeredSeats,
    this.priceMinor,
    this.currency,
    this.depositPercent,
    this.deadline,
    this.publishedAt,
    this.availabilityStatus,
    this.inventory = const EmptyLegInventory(),
  });
  final String? status;
  final int? offeredSeats;
  final int? priceMinor;
  final String? currency;
  final int? depositPercent;
  final DateTime? deadline;
  final DateTime? publishedAt;
  final String? availabilityStatus;
  final EmptyLegInventory inventory;

  bool canBookAt(DateTime now) {
    final deadlineAt = deadline;
    return inventory.canBook &&
        inventory.available != null &&
        inventory.available! > 0 &&
        deadlineAt != null &&
        deadlineAt.isAfter(now.toUtc()) &&
        (availabilityStatus == null || availabilityStatus == 'available');
  }

  String availabilityLabel({int? availableSeats, DateTime? now}) {
    final state =
        availabilityStatus ??
        (availableSeats == null
            ? 'unknown'
            : !inventory.canBook
            ? (availableSeats > 0 ? 'bookings_disabled' : 'unknown')
            : availableSeats == 0
            ? 'sold_out'
            : 'available');
    final seats = availableSeats ?? inventory.available;
    if (state == 'cancelled') return 'Cancelado';
    if (state == 'off_sale') return 'Fuera de venta';
    if (deadline == null) return 'Disponibilidad no confirmada';
    if (state == 'closed' ||
        (deadline != null &&
            !deadline!.isAfter((now ?? DateTime.now().toUtc()).toUtc()))) {
      return 'Reservaciones cerradas';
    }
    return switch (state) {
      'available' =>
        seats == null ? 'Disponibilidad no confirmada' : '$seats disponibles',
      'sold_out' => 'Agotado',
      'bookings_disabled' => 'Apartados no habilitados',
      'booking_unavailable' => 'Reservaciones no disponibles',
      'closed' => 'Reservaciones cerradas',
      'cancelled' => 'Cancelado',
      'off_sale' => 'Fuera de venta',
      _ => 'Disponibilidad no confirmada',
    };
  }

  int? get estimatedDeposit {
    final price = priceMinor;
    final percent = depositPercent;
    if (price == null ||
        price < 0 ||
        percent == null ||
        percent < 0 ||
        percent > 100) {
      return null;
    }
    // Work on the quotient and the remainder to keep integer rounding exact.
    return price ~/ 100 * percent + (price % 100 * percent + 50) ~/ 100;
  }

  static EmptyLegPublication? fromJson(Object? value) {
    if (value is! _Json) return null;
    return EmptyLegPublication(
      status: _text(value['status']),
      offeredSeats: _integer(value['offered_seats']),
      priceMinor: _integer(value['price_per_seat_minor']),
      currency: _text(value['currency']),
      depositPercent: _integer(value['deposit_percent']),
      deadline: _instant(value['booking_deadline_at']),
      publishedAt: _instant(value['published_at']),
      availabilityStatus: _text(value['availability_status']),
      inventory: EmptyLegInventory.fromJson(value),
    );
  }
}

class EmptyLegInventory {
  const EmptyLegInventory({
    this.held,
    this.confirmed,
    this.available,
    this.canBook = false,
  });

  factory EmptyLegInventory.fromJson(Map<String, dynamic> json) =>
      EmptyLegInventory(
        held: _integer(json['held_seats']),
        confirmed: _integer(json['confirmed_seats']),
        available: _integer(json['available_seats']),
        canBook: json['can_book'] == true,
      );

  final int? held, confirmed, available;
  final bool canBook;
}

class EmptyLegPage {
  const EmptyLegPage({required this.legs, required this.nextAfterId});

  final List<EmptyLeg> legs;
  final int? nextAfterId;

  factory EmptyLegPage.fromJson(Map<String, dynamic> json) {
    final rows = json['empty_legs'];
    if (rows is! List || !json.containsKey('next_after_id')) {
      throw const FormatException('Invalid Empty Legs page');
    }
    final cursor = _integer(json['next_after_id']);
    if (json['next_after_id'] != null && (cursor == null || cursor < 1)) {
      throw const FormatException('Invalid Empty Legs cursor');
    }
    final legs = rows.map(EmptyLeg.fromJson).whereType<EmptyLeg>().toList();
    if (rows.isNotEmpty && legs.isEmpty) {
      throw const FormatException('Invalid Empty Legs records');
    }
    return EmptyLegPage(legs: List.unmodifiable(legs), nextAfterId: cursor);
  }
}

int? _integer(Object? value) => switch (value) {
  int number => number,
  String text => int.tryParse(text),
  _ => null,
};

String? _text(Object? value) {
  return value is String && value.trim().isNotEmpty ? value.trim() : null;
}

final _isoInstant = RegExp(
  r'^(\d{4})-(\d{2})-(\d{2})T(?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d(?:\.\d+)?(?:Z|[+-](?:[01]\d|2[0-3]):?[0-5]\d)$',
  caseSensitive: false,
);

DateTime? _instant(Object? value) {
  if (value is! String) return null;
  final match = _isoInstant.firstMatch(value);
  if (match == null) return null;
  final year = int.parse(match[1]!);
  final month = int.parse(match[2]!);
  final day = int.parse(match[3]!);
  if (month < 1 ||
      month > 12 ||
      day < 1 ||
      day > DateTime.utc(year, month + 1, 0).day) {
    return null;
  }
  return DateTime.tryParse(value)?.toUtc();
}
