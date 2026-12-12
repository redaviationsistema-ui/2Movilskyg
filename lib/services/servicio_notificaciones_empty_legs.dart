import '../core/cliente_api.dart';
import '../models/empty_legs/empty_leg_notification.dart';

class EmptyLegNotificationService {
  EmptyLegNotificationService({ApiClient? api})
    : _api = api ?? ApiClient.instance;
  final ApiClient _api;

  Future<EmptyLegNotificationPage> list(
    int page, {
    int perPage = 20,
    String? type,
  }) async => EmptyLegNotificationPage.fromJson(
    await _api.get(
      '/client/empty-leg-notifications',
      authenticated: true,
      query: {
        'page': '$page',
        'per_page': '$perPage',
        if (type != null) 'types[0]': type,
      },
    ),
  );

  Future<int> unreadCount() async {
    final result = await _api.get(
      '/client/empty-leg-notifications/unread-count',
      authenticated: true,
    );
    final value = result['unread_count'] ?? result['count'];
    final count = value is int ? value : int.tryParse(value?.toString() ?? '');
    if (count == null || count < 0) {
      throw const FormatException('Contador inválido');
    }
    return count;
  }

  Future<void> markRead(String id) async {
    final value = int.tryParse(id);
    if (value == null || value < 1) {
      throw const FormatException('Notificación inválida');
    }
    await _api.post(
      '/client/empty-leg-notifications/$value/read',
      authenticated: true,
    );
  }
}
