enum EmptyLegNotificationDestination {
  booking('client.empty_leg_booking'),
  publication('client.empty_leg_publication'),
  payment('client.empty_leg_payment'),
  refund('client.empty_leg_refund'),
  rescheduleProposal('client.empty_leg_reschedule_proposal');

  const EmptyLegNotificationDestination(this.value);
  final String value;

  static EmptyLegNotificationDestination? parse(Object? value) =>
      EmptyLegNotificationDestination.values
          .where((item) => item.value == value)
          .firstOrNull;
}

class EmptyLegNotification {
  EmptyLegNotification.fromJson(Map<String, dynamic> json)
    : id = _string(json['id']),
      type = json['type']?.toString() ?? '',
      title = json['title']?.toString() ?? '',
      message = json['message']?.toString() ?? '',
      readAt = _date(json['read_at']),
      createdAt = _date(json['created_at']),
      data =
          _map(json['data']).isNotEmpty
              ? _map(json['data'])
              : _map(json['payload']);

  final String id;
  final String type;
  final String title;
  final String message;
  final DateTime? readAt;
  final DateTime? createdAt;
  final Map<String, dynamic> data;

  bool get isRead => readAt != null;
  bool get isEmptyLeg =>
      type.startsWith('empty_legs.') && data['domain'] == 'empty_legs';
  String? get eventUuid => _nonEmpty(data['event_uuid']);
  int? get bookingId => _positiveInt(data['booking_id']);
  int? get publicationId => _positiveInt(data['publication_id']);
  int? get emptyLegId => _positiveInt(data['empty_leg_id']);
  String? get rescheduleProposalUuid =>
      _nonEmpty(data['reschedule_proposal_uuid']);
  EmptyLegNotificationDestination? get destination =>
      isEmptyLeg
          ? EmptyLegNotificationDestination.parse(data['destination'])
          : null;

  static String _string(Object? value) => value?.toString() ?? '';

  static String? _nonEmpty(Object? value) {
    final normalized = value?.toString().trim() ?? '';
    return normalized.isEmpty ? null : normalized;
  }

  static int? _positiveInt(Object? value) {
    final parsed = value is int ? value : int.tryParse(value?.toString() ?? '');
    return parsed != null && parsed > 0 ? parsed : null;
  }

  static DateTime? _date(Object? value) {
    if (value is! String || !RegExp(r'(Z|[+-]\d\d:\d\d)$').hasMatch(value)) {
      return null;
    }
    return DateTime.tryParse(value)?.toUtc();
  }

  static Map<String, dynamic> _map(Object? value) =>
      value is Map
          ? Map<String, dynamic>.from(
            value.map((key, item) => MapEntry(key.toString(), item)),
          )
          : <String, dynamic>{};
}

class EmptyLegNotificationPage {
  EmptyLegNotificationPage.fromJson(Map<String, dynamic> json)
    : notifications = List.unmodifiable(
        (_map(json['notifications'])['data'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => EmptyLegNotification.fromJson(_map(item)))
            .where((item) => item.isEmptyLeg),
      ),
      page = _positive(_map(json['notifications'])['current_page']) ?? 1,
      lastPage = _positive(_map(json['notifications'])['last_page']) ?? 1,
      unreadCount = _nonNegative(json['unread_count']);

  final List<EmptyLegNotification> notifications;
  final int page;
  final int lastPage;
  final int unreadCount;

  static Map<String, dynamic> _map(Object? value) =>
      value is Map
          ? Map<String, dynamic>.from(
            value.map((key, item) => MapEntry(key.toString(), item)),
          )
          : <String, dynamic>{};

  static int? _positive(Object? value) {
    final parsed = value is int ? value : int.tryParse(value?.toString() ?? '');
    return parsed != null && parsed > 0 ? parsed : null;
  }

  static int _nonNegative(Object? value) {
    final parsed = value is int ? value : int.tryParse(value?.toString() ?? '');
    if (parsed == null || parsed < 0) {
      throw const FormatException('Contador inválido');
    }
    return parsed;
  }
}
