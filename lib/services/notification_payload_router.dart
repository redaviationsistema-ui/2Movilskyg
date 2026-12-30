enum ClientNotificationTarget { emptyLegBooking, charterFlightRequest }

class ClientNotificationIntent {
  const ClientNotificationIntent({
    required this.target,
    required this.recordId,
    this.eventUuid,
  });

  final ClientNotificationTarget target;
  final int recordId;
  final String? eventUuid;
}

ClientNotificationIntent? parseClientNotificationIntent(
  Map<String, dynamic> data,
) {
  final domain = data['domain']?.toString().trim();
  final rawId = switch (domain) {
    'empty_legs' => data['booking_id'],
    'charter' when data['event'] == 'charter.provider_accepted' =>
      data['flight_request_id'],
    _ => null,
  };
  if (rawId == null) return null;

  final idString = rawId.toString().trim();
  if (!RegExp(r'^[1-9]\d*$').hasMatch(idString)) return null;
  final id = int.tryParse(idString);
  if (id == null || id < 1) return null;

  return ClientNotificationIntent(
    target:
        domain == 'empty_legs'
            ? ClientNotificationTarget.emptyLegBooking
            : ClientNotificationTarget.charterFlightRequest,
    recordId: id,
    eventUuid:
        data['event_uuid']?.toString().trim().isNotEmpty == true
            ? data['event_uuid'].toString().trim()
            : null,
  );
}
