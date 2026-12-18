class EmptyLegNotificationLabel {
  const EmptyLegNotificationLabel(this.type, this.title);
  final String type;
  final String title;
}

class EmptyLegNotificationGroup {
  const EmptyLegNotificationGroup(this.title, this.events);
  final String title;
  final List<EmptyLegNotificationLabel> events;
}

const emptyLegNotificationGroups = <EmptyLegNotificationGroup>[
  EmptyLegNotificationGroup('Publicaciones', <EmptyLegNotificationLabel>[
    EmptyLegNotificationLabel(
      'empty_legs.publication.published',
      'Vuelo publicado',
    ),
    EmptyLegNotificationLabel('empty_legs.publication.paused', 'Vuelo pausado'),
    EmptyLegNotificationLabel(
      'empty_legs.publication.resumed',
      'Vuelo reactivado',
    ),
    EmptyLegNotificationLabel(
      'empty_legs.publication.cancelled',
      'Vuelo cancelado',
    ),
  ]),
  EmptyLegNotificationGroup('Reservaciones', <EmptyLegNotificationLabel>[
    EmptyLegNotificationLabel('empty_legs.booking.held', 'Nuevo apartado'),
    EmptyLegNotificationLabel(
      'empty_legs.booking.expiry_reminder',
      'Apartado próximo a vencer',
    ),
    EmptyLegNotificationLabel('empty_legs.booking.expired', 'Apartado vencido'),
    EmptyLegNotificationLabel(
      'empty_legs.booking.cancelled',
      'Reservación cancelada',
    ),
    EmptyLegNotificationLabel(
      'empty_legs.booking.passengers_updated',
      'Datos de pasajeros actualizados',
    ),
    EmptyLegNotificationLabel(
      'empty_legs.booking.confirmed',
      'Reservación confirmada',
    ),
  ]),
  EmptyLegNotificationGroup('Pagos y reembolsos', <EmptyLegNotificationLabel>[
    EmptyLegNotificationLabel('empty_legs.payment.verified', 'Pago verificado'),
    EmptyLegNotificationLabel(
      'empty_legs.booking.balance_reminder',
      'Recordatorio de saldo pendiente',
    ),
    EmptyLegNotificationLabel(
      'empty_legs.booking.balance_settled',
      'Saldo liquidado',
    ),
    EmptyLegNotificationLabel(
      'empty_legs.refund.requested',
      'Reembolso solicitado',
    ),
    EmptyLegNotificationLabel(
      'empty_legs.refund.completed',
      'Reembolso completado',
    ),
    EmptyLegNotificationLabel(
      'empty_legs.refund.review_required',
      'Reembolso pendiente de revisión',
    ),
    EmptyLegNotificationLabel(
      'empty_legs.financial.exception',
      'Incidencia financiera',
    ),
  ]),
  EmptyLegNotificationGroup('Cambios de horario', <EmptyLegNotificationLabel>[
    EmptyLegNotificationLabel(
      'empty_legs.reschedule.proposed',
      'Cambio de horario propuesto',
    ),
    EmptyLegNotificationLabel(
      'empty_legs.reschedule.accepted',
      'Cambio de horario aceptado',
    ),
    EmptyLegNotificationLabel(
      'empty_legs.reschedule.rejected',
      'Cambio de horario rechazado',
    ),
  ]),
  EmptyLegNotificationGroup('Operaciones de vuelo', <EmptyLegNotificationLabel>[
    EmptyLegNotificationLabel(
      'empty_legs.flight.reminder',
      'Recordatorio de vuelo',
    ),
    EmptyLegNotificationLabel(
      'empty_legs.flight.completed',
      'Vuelo finalizado',
    ),
  ]),
];

final Map<String, String> _notificationLabels = {
  for (final group in emptyLegNotificationGroups)
    for (final event in group.events) event.type: event.title,
};

String emptyLegNotificationLabel(String type) =>
    _notificationLabels[type] ?? 'Actualización del vuelo';
