import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../../../providers/proveedor_notificaciones_empty_legs.dart';
import '../../../models/empty_legs/empty_leg_notification.dart';
import '../tema_cliente.dart';
import 'empty_leg_components.dart';
import 'pantalla_empty_legs.dart';
import '../../../services/servicio_notificaciones.dart';

class EmptyLegNotificationsScreen extends StatefulWidget {
  const EmptyLegNotificationsScreen({super.key});
  @override
  State<EmptyLegNotificationsScreen> createState() =>
      _EmptyLegNotificationsScreenState();
}

class _EmptyLegNotificationsScreenState
    extends State<EmptyLegNotificationsScreen> {
  static const _types = <String>[
    'empty_legs.publication.published',
    'empty_legs.publication.paused',
    'empty_legs.publication.resumed',
    'empty_legs.publication.cancelled',
    'empty_legs.booking.held',
    'empty_legs.booking.expiry_reminder',
    'empty_legs.booking.expired',
    'empty_legs.booking.cancelled',
    'empty_legs.booking.passengers_updated',
    'empty_legs.payment.verified',
    'empty_legs.booking.confirmed',
    'empty_legs.booking.balance_reminder',
    'empty_legs.booking.balance_settled',
    'empty_legs.refund.requested',
    'empty_legs.refund.completed',
    'empty_legs.refund.review_required',
    'empty_legs.financial.exception',
    'empty_legs.reschedule.proposed',
    'empty_legs.reschedule.accepted',
    'empty_legs.reschedule.rejected',
    'empty_legs.flight.reminder',
    'empty_legs.flight.completed',
  ];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<EmptyLegNotificationProvider>().refresh();
    });
  }

  Future<void> _open(EmptyLegNotification item) async {
    final state = context.read<EmptyLegNotificationProvider>();
    final destination = item.destination;
    if (destination == EmptyLegNotificationDestination.booking ||
        destination == EmptyLegNotificationDestination.payment ||
        destination == EmptyLegNotificationDestination.refund ||
        destination == EmptyLegNotificationDestination.rescheduleProposal) {
      final id = item.bookingId;
      if (id == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('La notificación no contiene una referencia válida.'),
          ),
        );
        return;
      }
      await state.markRead(item);
      if (!mounted) return;
      await openEmptyLegBooking(context, id);
      return;
    }
    await state.markRead(item);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Esta actualización está disponible en el catálogo Empty Legs.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<EmptyLegNotificationProvider>();
    final palette = context.clientPalette;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notificaciones'),
        actions: [
          PopupMenuButton<String?>(
            tooltip: 'Filtrar por tipo',
            onSelected:
                (value) => context
                    .read<EmptyLegNotificationProvider>()
                    .setTypeFilter(value),
            itemBuilder:
                (_) => [
                  const PopupMenuItem<String?>(
                    value: null,
                    child: Text('Todos los eventos'),
                  ),
                  for (final type in _types)
                    PopupMenuItem<String?>(
                      value: type,
                      child: Text(
                        type.replaceFirst('empty_legs.', ''),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
            icon: const Icon(Icons.filter_list),
          ),
          IconButton(
            tooltip: 'Activar notificaciones push',
            onPressed: () async {
              final enabled =
                  await PushNotificationsService.requestPermissionContextually();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      enabled
                          ? 'Notificaciones push activadas.'
                          : 'El permiso push no está disponible. Puedes seguir consultando este centro.',
                    ),
                  ),
                );
              }
            },
            icon: const Icon(Icons.notifications_active_outlined),
          ),
          IconButton(
            tooltip: 'Actualizar',
            onPressed: state.refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: EmptyLegGradientBody(
        child: RefreshIndicator(
          onRefresh: state.refresh,
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
            itemCount:
                1 +
                (state.loading && state.items.isEmpty
                    ? 3
                    : state.items.length + (state.hasMore ? 1 : 0)),
            itemBuilder: (context, index) {
              if (index == 0) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      EmptyLegPanel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const EmptyLegEyebrow('Centro de notificaciones'),
                            const SizedBox(height: 8),
                            const Text(
                              'Actualizaciones de tus vuelos',
                              style: TextStyle(
                                fontSize: 21,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 7),
                            Text(
                              state.unreadCount == null
                                  ? 'No leídas · —'
                                  : 'No leídas · ${state.unreadCount}',
                              style: TextStyle(color: palette.textSecondary),
                            ),
                            if (state.error != null) ...[
                              const SizedBox(height: 10),
                              Text(
                                state.error!,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                              TextButton.icon(
                                onPressed: state.refresh,
                                icon: const Icon(Icons.refresh_rounded),
                                label: const Text('Reintentar'),
                              ),
                            ],
                            if (state.loading && state.items.isNotEmpty)
                              const Padding(
                                padding: EdgeInsets.only(top: 12),
                                child: LinearProgressIndicator(
                                  semanticsLabel: 'Actualizando notificaciones',
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (!state.loading &&
                          state.items.isEmpty &&
                          state.error == null)
                        EmptyLegPanel(
                          child: Column(
                            children: [
                              Icon(
                                Icons.notifications_none_rounded,
                                size: 34,
                                color: palette.accent,
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Todo está al día',
                                style: TextStyle(fontWeight: FontWeight.w900),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'No tienes notificaciones Empty Legs.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: palette.textSecondary),
                              ),
                            ],
                          ),
                        ),
                      if (state.loading && state.items.isEmpty)
                        const Column(
                          children: [
                            EmptyLegSkeleton(),
                            SizedBox(height: 10),
                            EmptyLegSkeleton(),
                          ],
                        ),
                    ],
                  ),
                );
              }
              if (state.loading && state.items.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: EmptyLegSkeleton(),
                );
              }
              final itemIndex = index - 1;
              if (itemIndex == state.items.length) {
                if (!state.loadingMore) state.loadMore();
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: CircularProgressIndicator(),
                  ),
                );
              }
              final item = state.items[itemIndex];
              final icon = _notificationIcon(item.type);
              final created = item.createdAt;
              final timestamp =
                  created == null
                      ? 'Fecha no disponible'
                      : DateFormat(
                        'd MMM y · HH:mm',
                        'es_MX',
                      ).format(created.toLocal());
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(22),
                  onTap: () => _open(item),
                  child: EmptyLegPanel(
                    padding: const EdgeInsets.all(15),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: palette.accent.withValues(alpha: .14),
                            borderRadius: BorderRadius.circular(15),
                          ),
                          child: Icon(icon, color: palette.accent),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      item.title.isEmpty
                                          ? 'Actualización Empty Legs'
                                          : item.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  if (!item.isRead)
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: palette.accent,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 5),
                              Text(
                                item.message,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.textSecondary,
                                  height: 1.3,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Icon(
                                    Icons.schedule_rounded,
                                    size: 14,
                                    color: palette.textSecondary,
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      timestamp,
                                      style: TextStyle(
                                        color: palette.textSecondary,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    item.isRead ? 'Leída' : 'Nueva',
                                    style: TextStyle(
                                      color:
                                          item.isRead
                                              ? palette.textSecondary
                                              : palette.accent,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.chevron_right_rounded,
                          color: palette.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

IconData _notificationIcon(String type) {
  final value = type.toLowerCase();
  if (value.contains('payment') || value.contains('refund')) {
    return Icons.account_balance_wallet_outlined;
  }
  if (value.contains('reschedule')) return Icons.event_repeat_rounded;
  if (value.contains('flight')) return Icons.flight_takeoff_rounded;
  if (value.contains('cancel') || value.contains('expired')) {
    return Icons.event_busy_rounded;
  }
  if (value.contains('booking')) return Icons.confirmation_number_outlined;
  return Icons.notifications_none_rounded;
}

Future<void> openEmptyLegNotifications(BuildContext context) => Navigator.of(
  context,
).push<void>(
  MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/cliente/empty-legs/notificaciones'),
    builder: (_) => const EmptyLegNotificationsScreen(),
  ),
);
