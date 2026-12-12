enum EmptyLegRescheduleStatus { proposed, accepted, rejected, unknown }

class EmptyLegRescheduleProposal {
  EmptyLegRescheduleProposal.fromJson(Map<String, dynamic> json)
    : uuid = _required(json['uuid'], 'uuid'),
      bookingId = _positiveInt(json['booking_id']),
      originalDepartureAt = _utc(json['original_departure_at']),
      originalArrivalAt = _utc(json['original_arrival_at']),
      proposedDepartureAt = _utc(json['proposed_departure_at']),
      proposedArrivalAt = _utc(json['proposed_arrival_at']),
      reason = _required(json['reason'], 'reason'),
      status =
          EmptyLegRescheduleStatus.values.asNameMap()[json['status']] ??
          EmptyLegRescheduleStatus.unknown,
      createdAt = _utc(json['created_at']),
      decidedAt = _optionalUtc(json['decided_at']);

  final String uuid;
  final int bookingId;
  final DateTime originalDepartureAt;
  final DateTime originalArrivalAt;
  final DateTime proposedDepartureAt;
  final DateTime proposedArrivalAt;
  final String reason;
  final EmptyLegRescheduleStatus status;
  final DateTime createdAt;
  final DateTime? decidedAt;

  bool get canDecide => status == EmptyLegRescheduleStatus.proposed;

  static String _required(Object? value, String field) {
    final normalized = value?.toString().trim() ?? '';
    if (normalized.isEmpty) throw FormatException('$field inválido');
    return normalized;
  }

  static int _positiveInt(Object? value) {
    final parsed = value is int ? value : int.tryParse(value?.toString() ?? '');
    if (parsed == null || parsed < 1) {
      throw const FormatException('booking_id inválido');
    }
    return parsed;
  }

  static DateTime _utc(Object? value) {
    final parsed = _optionalUtc(value);
    if (parsed == null) throw const FormatException('Fecha UTC inválida');
    return parsed;
  }

  static DateTime? _optionalUtc(Object? value) {
    if (value == null) return null;
    if (value is! String || !RegExp(r'(Z|[+-]\d\d:\d\d)$').hasMatch(value)) {
      throw const FormatException('Fecha UTC inválida');
    }
    return DateTime.tryParse(value)?.toUtc();
  }
}

class EmptyLegRescheduleProposalPage {
  EmptyLegRescheduleProposalPage.fromJson(Map<String, dynamic> json)
    : proposals = List.unmodifiable(
        _map(json['proposals'])['data'] is List
            ? (_map(json['proposals'])['data'] as List).whereType<Map>().map(
              (item) => EmptyLegRescheduleProposal.fromJson(_map(item)),
            )
            : const <EmptyLegRescheduleProposal>[],
      ),
      page = _integer(_map(json['proposals'])['current_page']),
      lastPage = _integer(_map(json['proposals'])['last_page']);

  final List<EmptyLegRescheduleProposal> proposals;
  final int page;
  final int lastPage;

  static Map<String, dynamic> _map(Object? value) =>
      value is Map
          ? Map<String, dynamic>.from(
            value.map((key, item) => MapEntry(key.toString(), item)),
          )
          : <String, dynamic>{};

  static int _integer(Object? value) {
    final parsed = value is int ? value : int.tryParse(value?.toString() ?? '');
    if (parsed == null || parsed < 1) {
      throw const FormatException('Página inválida');
    }
    return parsed;
  }
}
