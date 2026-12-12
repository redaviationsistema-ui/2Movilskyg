import 'dart:async';
import 'package:flutter/foundation.dart';
import '../core/auth/session_cleanup_registry.dart';
import '../models/empty_legs/empty_leg_notification.dart';
import '../providers/proveedor_autenticacion.dart';
import '../services/servicio_notificaciones.dart';
import '../services/servicio_notificaciones_empty_legs.dart';

class EmptyLegNotificationProvider extends ChangeNotifier {
  EmptyLegNotificationProvider({EmptyLegNotificationService? service})
    : _service = service ?? EmptyLegNotificationService();
  final EmptyLegNotificationService _service;
  AuthProvider? _auth;
  String? _account;
  int _epoch = 0, _page = 0, _lastPage = 0;
  bool loading = false, loadingMore = false;
  int? unreadCount;
  String? error;
  String? typeFilter;
  List<EmptyLegNotification> items = const [];
  final Set<String> _marking = {};
  StreamSubscription<Map<String, dynamic>>? _pushSubscription;
  bool get hasMore => _page < _lastPage;

  void attachAuth(AuthProvider auth) {
    _auth = auth;
    auth.addListener(_sync);
    SessionCleanupRegistry.register(_clear);
    _pushSubscription = PushNotificationsService.receivedMessages.listen((_) {
      if (_account != null) {
        unawaited(refreshUnreadCount());
        unawaited(refresh());
      }
    });
    _sync();
  }

  void _sync() {
    final auth = _auth;
    final account =
        auth?.isAuthenticated == true && auth?.role == AppUserRole.client
            ? auth?.user?.id
            : null;
    if (_account == account) return;
    final epoch = ++_epoch;
    _account = account;
    items = const [];
    unreadCount = null;
    error = null;
    _page = _lastPage = 0;
    _marking.clear();
    notifyListeners();
    if (account != null) {
      unawaited(refreshUnreadCount());
      unawaited(refresh());
    }
    if (epoch == _epoch) return;
  }

  Future<void> _clear() async {
    ++_epoch;
    _account = null;
    items = const [];
    unreadCount = null;
    error = null;
    _page = _lastPage = 0;
    _marking.clear();
    notifyListeners();
  }

  Future<void> refreshUnreadCount() async {
    if (_account == null) return;
    final epoch = _epoch;
    try {
      final count = await _service.unreadCount();
      if (epoch == _epoch) {
        unreadCount = count;
        notifyListeners();
      }
    } catch (_) {
      /* Preserve last known count; failure is not zero. */
    }
  }

  Future<void> refresh() async {
    if (_account == null || loading) return;
    final epoch = _epoch;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final result = await _service.list(1, type: typeFilter);
      if (epoch != _epoch) return;
      items = result.notifications;
      _page = result.page;
      _lastPage = result.lastPage;
      if (typeFilter == null) unreadCount = result.unreadCount;
    } catch (_) {
      if (epoch == _epoch) {
        error = 'No se pudieron cargar las notificaciones. Inténtalo de nuevo.';
      }
    } finally {
      if (epoch == _epoch) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> loadMore() async {
    if (_account == null || loadingMore || loading || !hasMore) return;
    final epoch = _epoch, target = _page + 1;
    loadingMore = true;
    notifyListeners();
    try {
      final result = await _service.list(target, type: typeFilter);
      if (epoch != _epoch) return;
      if (result.page != target) throw const FormatException();
      items = List.unmodifiable([
        ...items,
        ...result.notifications.where(
          (n) => !items.any((old) => old.id == n.id),
        ),
      ]);
      _page = result.page;
      _lastPage = result.lastPage;
      if (typeFilter == null) unreadCount = result.unreadCount;
    } catch (_) {
      if (epoch == _epoch) error = 'No se pudo cargar la siguiente página.';
    } finally {
      if (epoch == _epoch) {
        loadingMore = false;
        notifyListeners();
      }
    }
  }

  Future<void> setTypeFilter(String? type) async {
    if (typeFilter == type) return;
    typeFilter = type;
    items = const [];
    _page = _lastPage = 0;
    await refresh();
  }

  Future<bool> markRead(EmptyLegNotification notification) async {
    if (notification.isRead) return true;
    if (_account == null || !_marking.add(notification.id)) return false;
    final epoch = _epoch;
    notifyListeners();
    try {
      await _service.markRead(notification.id);
      if (epoch != _epoch) return false;
      await refresh();
      await refreshUnreadCount();
      return true;
    } catch (_) {
      return false;
    } finally {
      _marking.remove(notification.id);
      if (epoch == _epoch) notifyListeners();
    }
  }

  @override
  void dispose() {
    _auth?.removeListener(_sync);
    SessionCleanupRegistry.unregister(_clear);
    _pushSubscription?.cancel();
    super.dispose();
  }
}
