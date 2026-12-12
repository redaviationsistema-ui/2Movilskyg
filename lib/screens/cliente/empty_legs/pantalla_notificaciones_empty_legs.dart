import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../providers/proveedor_notificaciones_empty_legs.dart';
import '../../../models/empty_legs/empty_leg_notification.dart';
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notificaciones Empty Legs'),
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
      body: RefreshIndicator(
        onRefresh: state.refresh,
        child:
            state.loading && state.items.isEmpty
                ? ListView(children: const [LinearProgressIndicator()])
                : state.error != null && state.items.isEmpty
                ? ListView(
                  padding: const EdgeInsets.all(24),
                  children: [
                    Text(state.error!),
                    TextButton(
                      onPressed: state.refresh,
                      child: const Text('Reintentar'),
                    ),
                  ],
                )
                : state.items.isEmpty
                ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [
                    SizedBox(height: 120),
                    Center(child: Text('No tienes notificaciones Empty Legs.')),
                  ],
                )
                : ListView.builder(
                  itemCount: state.items.length + (state.hasMore ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == state.items.length) {
                      if (!state.loadingMore) state.loadMore();
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: CircularProgressIndicator(),
                        ),
                      );
                    }
                    final item = state.items[index];
                    return ListTile(
                      leading: Icon(
                        item.isRead
                            ? Icons.notifications_none
                            : Icons.notifications_active,
                        color: item.isRead ? null : const Color(0xFFD7B15D),
                      ),
                      title: Text(
                        item.title.isEmpty
                            ? 'Actualización Empty Legs'
                            : item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${item.message}\n${item.createdAt?.toLocal().toString() ?? ''}',
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                      ),
                      isThreeLine: true,
                      onTap: () => _open(item),
                    );
                  },
                ),
      ),
    );
  }
}

Future<void> openEmptyLegNotifications(BuildContext context) => Navigator.of(
  context,
).push<void>(
  MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/cliente/empty-legs/notificaciones'),
    builder: (_) => const EmptyLegNotificationsScreen(),
  ),
);
