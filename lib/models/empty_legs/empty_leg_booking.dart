import 'empty_leg.dart';
import 'empty_leg_payment.dart';

int _number(Object? value) =>
    value is int ? value : throw const FormatException('Número inválido');

DateTime _date(Object? value) {
  if (value is! String || !RegExp(r'(Z|[+-]\d\d:\d\d)$').hasMatch(value)) {
    throw const FormatException('Fecha inválida');
  }
  return DateTime.parse(value).toUtc();
}

enum EmptyLegBookingStatus {
  held,
  expired,
  cancelled,
  confirmed,
  completed,
  unknown;

  String get label => switch (this) {
    held => 'Apartado temporal',
    expired => 'Vencido',
    cancelled => 'Cancelado',
    confirmed => 'Confirmado',
    completed => 'Completado',
    unknown => 'Estado no disponible',
  };
}

class EmptyLegPassenger {
  const EmptyLegPassenger(this.position, this.fullName);
  final int position;
  final String fullName;
}

class EmptyLegBookingAmounts {
  const EmptyLegBookingAmounts(
    this.currency,
    this.unit,
    this.total,
    this.depositPercent,
    this.deposit,
    this.balance,
  );

  factory EmptyLegBookingAmounts.fromJson(Map<String, dynamic> json) =>
      EmptyLegBookingAmounts(
        json['currency'] as String,
        _number(json['unit_price_minor']),
        _number(json['total_minor']),
        _number(json['deposit_percent']),
        _number(json['deposit_minor']),
        _number(json['balance_minor']),
      );

  final String currency;
  final int unit, total, depositPercent, deposit, balance;
}

class EmptyLegBooking {
  EmptyLegBooking.fromJson(Map<String, dynamic> json)
    : id = _number(json['id']),
      folio = json['folio'] as String?,
      quantity = _number(json['quantity']),
      status =
          EmptyLegBookingStatus.values.asNameMap()[json['status']] ??
          EmptyLegBookingStatus.unknown,
      expiresAt = _date(json['expires_at']),
      leg = EmptyLeg.fromJson(json['empty_leg']),
      amounts = EmptyLegBookingAmounts.fromJson(json),
      financial =
          json['financial'] is Map<String, dynamic>
              ? EmptyLegFinancialSummary.fromJson(
                json['financial'] as Map<String, dynamic>,
              )
              : null,
      actions = Set.unmodifiable((json['actions'] as List).whereType<String>()),
      passengers = List.unmodifiable(
        (json['passengers'] as List).map(
          (p) => EmptyLegPassenger(
            _number(p['position']),
            p['full_name'] as String,
          ),
        ),
      );

  final int id, quantity;
  final String? folio;
  final EmptyLegBookingStatus status;
  final DateTime expiresAt;
  final EmptyLeg? leg;
  final EmptyLegBookingAmounts amounts;
  final EmptyLegFinancialSummary? financial;
  final Set<String> actions;
  final List<EmptyLegPassenger> passengers;
}

class EmptyLegBookingDetail {
  EmptyLegBookingDetail.fromJson(Map<String, dynamic> json)
    : booking = EmptyLegBooking.fromJson(
        json['booking'] as Map<String, dynamic>,
      ),
      serverTime = _date(json['server_time']);

  final EmptyLegBooking booking;
  final DateTime serverTime;
}

class EmptyLegBookingPage {
  EmptyLegBookingPage.fromJson(Map<String, dynamic> json)
    : this._fromPaginator(json['bookings'] as Map<String, dynamic>);

  EmptyLegBookingPage._fromPaginator(Map<String, dynamic> paginator)
    : bookings = List.unmodifiable(
        (paginator['data'] as List).map(
          (item) => EmptyLegBooking.fromJson(item as Map<String, dynamic>),
        ),
      ),
      page = _number(paginator['current_page']),
      lastPage = _number(paginator['last_page']);

  final List<EmptyLegBooking> bookings;
  final int page, lastPage;
}
