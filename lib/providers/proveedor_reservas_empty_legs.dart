import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../core/auth/session_cleanup_registry.dart';
import '../core/cliente_api.dart';
import '../models/empty_legs/empty_leg.dart';
import '../models/empty_legs/empty_leg_booking.dart';
import '../models/empty_legs/empty_leg_reschedule_proposal.dart';
import '../services/servicio_reservas_empty_legs.dart';
import 'proveedor_autenticacion.dart';
import 'proveedor_empty_legs.dart';

String? emptyLegClientId(AuthProvider auth) =>
    auth.isAuthenticated && auth.role == AppUserRole.client
        ? auth.user?.id
        : null;

class EmptyLegBookingProvider extends ChangeNotifier {
  EmptyLegBookingProvider({
    EmptyLegBookingService? service,
    EmptyLegIntentStore? store,
  }) : _service = service ?? EmptyLegBookingService(),
       _store = store ?? EmptyLegIntentStore();

  final EmptyLegBookingService _service;
  final EmptyLegIntentStore _store;
  final Stopwatch _elapsed = Stopwatch();
  Future<void> _journalQueue = Future.value();
  Completer<void>? _historyLoadCompletion;
  Duration _budget = Duration.zero;
  AuthProvider? _auth;
  String? _account;
  bool _disposed = false;
  int _epoch = 0;
  int _detailRequest = 0;
  int? _requestedDetail;
  int _listRequest = 0;
  int _revision = 0;
  int _page = 0;
  int _lastPage = 0;
  int _proposalRequest = 0;
  int? _proposalBookingId;
  final Set<String> _decidingProposals = {};

  int get revision => _revision;
  EmptyLegIntent? pending;
  EmptyLegBooking? detail;
  List<EmptyLegBooking> history = const [];
  bool restoring = false;
  bool writing = false;
  bool loadingDetail = false;
  bool loadingHistory = false;
  bool loadingMore = false;
  bool journalUnavailable = false;
  bool keyConflict = false;
  String? createError, detailError, mutationError, historyError;
  EmptyLegInventory? conflictInventory;
  List<EmptyLegRescheduleProposal> proposals = const [];
  bool loadingProposals = false;
  String? proposalError;

  bool get hasMore => _page < _lastPage;
  bool get historyFullyLoaded => _lastPage > 0 && _page >= _lastPage;
  Duration get remaining {
    final value = _budget - _elapsed.elapsed;
    return value.isNegative ? Duration.zero : value;
  }

  bool allows(String action, int bookingId) =>
      !writing &&
      !loadingDetail &&
      detailError == null &&
      detail?.id == bookingId &&
      remaining > Duration.zero &&
      detail!.actions.contains(action);

  void attachAuth(AuthProvider auth) {
    _auth = auth;
    auth.addListener(_syncAccount);
    SessionCleanupRegistry.register(_clearForLogout);
    _syncAccount();
  }

  void _syncAccount() => unawaited(bindAccount(emptyLegClientId(_auth!)));

  Future<void> _clearForLogout() async {
    await bindAccount(null);
    try {
      await _journal(() => _store.write(null));
    } catch (_) {
      // Secure storage can be unavailable while the device is locked.
      // A future session will still check the record's account before using it.
    }
  }

  Future<void> bindAccount(String? account) async {
    if (_disposed || _account == account) return;
    final previous = _account;
    final epoch = ++_epoch;
    _account = account;
    pending = null;
    detail = null;
    proposals = const [];
    _proposalBookingId = null;
    loadingProposals = false;
    ++_proposalRequest;
    history = const [];
    _historyLoadCompletion?.complete();
    _historyLoadCompletion = null;
    _page = _lastPage = 0;
    _budget = Duration.zero;
    _elapsed.stop();
    writing = loadingDetail = loadingHistory = loadingMore = false;
    createError = detailError = mutationError = historyError = null;
    conflictInventory = null;
    proposalError = null;
    journalUnavailable = keyConflict = false;
    _requestedDetail = null;
    restoring = account != null;
    notifyListeners();
    try {
      final persisted = await _journal(() async {
        final intent = await _store.read();
        if (intent != null &&
            ((account == null && previous != null) ||
                (account != null && intent.account != account))) {
          await _store.write(null);
          return null;
        }
        return intent;
      });
      if (_current(epoch) && persisted?.account == account) pending = persisted;
    } catch (_) {
      if (_current(epoch) && account != null) {
        journalUnavailable = true;
        createError =
            'No se pudo recuperar la solicitud pendiente en este dispositivo.';
      }
    } finally {
      if (_current(epoch)) {
        restoring = false;
        notifyListeners();
      }
    }
  }

  Future<T> _journal<T>(Future<T> Function() action) {
    final result = _journalQueue.then((_) => action());
    _journalQueue = result.then((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  bool _current(int epoch) => !_disposed && _epoch == epoch;

  void clearCreateFeedback() {
    if (_disposed || writing || journalUnavailable) return;
    createError = null;
    conflictInventory = null;
    notifyListeners();
  }

  Future<EmptyLegBooking?> submit({
    int? legId,
    int? quantity,
    int? available,
  }) async {
    final account = _account;
    if (account == null ||
        _disposed ||
        writing ||
        restoring ||
        journalUnavailable ||
        keyConflict) {
      return null;
    }
    final savedIntent = pending;
    if (savedIntent != null && legId != null && savedIntent.legId != legId) {
      return null;
    }
    late EmptyLegIntent intent;
    if (savedIntent == null) {
      if (legId == null ||
          quantity == null ||
          available == null ||
          quantity < 1 ||
          quantity > available) {
        return null;
      }
      intent = EmptyLegIntent(account, legId, quantity, const Uuid().v4());
    } else {
      intent = savedIntent;
    }
    final epoch = _epoch;
    ++_detailRequest;
    loadingDetail = false;
    writing = true;
    createError = null;
    conflictInventory = null;
    notifyListeners();
    var sent = intent.bookingId != null;
    try {
      final initial = intent;
      await _journal(() => _store.write(initial));
      if (!_current(epoch)) return null;
      pending = intent;
      if (intent.bookingId == null) {
        sent = true;
        final id = await _service.create(intent);
        if (!_current(epoch)) return null;
        final resolved = intent.withBooking(id);
        pending = intent = resolved;
        await _journal(() => _store.write(resolved));
        if (!_current(epoch)) return null;
      }
      final receipt = await _service.detail(intent.bookingId!);
      if (!_current(epoch)) return null;
      _setDetail(receipt);
      _revision++;
      await _journal(() => _store.write(null));
      if (!_current(epoch)) return null;
      pending = null;
      return receipt.booking;
    } catch (failure) {
      if (!_current(epoch)) return null;
      final api = failure is ApiException ? failure : null;
      final code = api?.payload?['code'];
      final inventory = api?.payload?['inventory'];
      if (code == 'EMPTY_LEG_INSUFFICIENT_SEATS' &&
          inventory is Map<String, dynamic>) {
        conflictInventory = EmptyLegInventory.fromJson(inventory);
      }
      final status = api?.statusCode;
      final definitive =
          intent.bookingId == null &&
          [400, 403, 404, 409, 422].contains(status) &&
          code != 'IDEMPOTENCY_REQUEST_IN_PROGRESS';
      if (definitive && code != 'IDEMPOTENCY_KEY_REUSED') {
        try {
          await _journal(() => _store.write(null));
          if (!_current(epoch)) return null;
          pending = null;
        } catch (_) {
          // Keep the intent if it cannot be removed from storage.
        }
      }
      if (!_current(epoch)) return null;
      createError =
          !sent
              ? 'No se pudo guardar la solicitud de forma segura. Inténtalo nuevamente.'
              : bookingError(failure);
      if (code == 'IDEMPOTENCY_KEY_REUSED') {
        keyConflict = true;
        createError =
            'La clave pertenece a otra solicitud. Revisa Mis apartados antes de continuar.';
      } else if (pending != null) {
        createError = '$createError Puedes recuperar esta misma solicitud.';
      }
      return null;
    } finally {
      if (_current(epoch)) {
        writing = false;
        notifyListeners();
      }
    }
  }

  Future<void> dismissKeyConflict() async {
    if (!keyConflict || writing || _disposed) return;
    final epoch = _epoch;
    writing = true;
    notifyListeners();
    try {
      await _journal(() => _store.write(null));
      if (!_current(epoch)) return;
      pending = null;
      keyConflict = false;
      createError = null;
    } catch (_) {
      if (_current(epoch)) {
        createError = 'No se pudo cerrar la solicitud en este dispositivo.';
      }
    } finally {
      if (_current(epoch)) {
        writing = false;
        notifyListeners();
      }
    }
  }

  Future<void> refreshDetail(int id) async {
    if (_disposed ||
        _account == null ||
        writing ||
        (loadingDetail && _requestedDetail == id)) {
      return;
    }
    final epoch = _epoch;
    final request = ++_detailRequest;
    _requestedDetail = id;
    if (detail?.id != id) {
      detail = null;
      proposals = const [];
      _proposalBookingId = null;
      _budget = Duration.zero;
    }
    loadingDetail = true;
    detailError = null;
    notifyListeners();
    try {
      final receipt = await _service.detail(id);
      if (_current(epoch) && request == _detailRequest) {
        _setDetail(receipt);
        unawaited(loadProposals(id));
      }
    } catch (failure) {
      if (_current(epoch) && request == _detailRequest) {
        if (failure is ApiException &&
            [401, 403, 404].contains(failure.statusCode)) {
          detail = null;
          _budget = Duration.zero;
        }
        detailError = bookingError(failure);
      }
    } finally {
      if (_current(epoch) && request == _detailRequest) {
        loadingDetail = false;
        notifyListeners();
      }
    }
  }

  Future<void> loadProposals(int bookingId) async {
    if (_account == null || _disposed || loadingProposals) return;
    final epoch = _epoch, request = ++_proposalRequest;
    _proposalBookingId = bookingId;
    loadingProposals = true;
    proposalError = null;
    notifyListeners();
    try {
      final result = await _service.proposals(bookingId);
      if (_current(epoch) &&
          request == _proposalRequest &&
          _proposalBookingId == bookingId) {
        proposals = result.proposals
            .where((p) => p.bookingId == bookingId)
            .toList(growable: false);
      }
    } catch (failure) {
      if (_current(epoch) && request == _proposalRequest) {
        proposalError = bookingError(failure);
      }
    } finally {
      if (_current(epoch) && request == _proposalRequest) {
        loadingProposals = false;
        notifyListeners();
      }
    }
  }

  Future<bool> decideProposal(
    EmptyLegRescheduleProposal proposal, {
    required bool accept,
  }) async {
    final id = proposal.bookingId, account = _account;
    if (account == null ||
        detail?.id != id ||
        !proposal.canDecide ||
        loadingDetail ||
        writing ||
        !_decidingProposals.add(proposal.uuid)) {
      return false;
    }
    final epoch = _epoch;
    writing = true;
    mutationError = null;
    notifyListeners();
    try {
      // Refresh first so stale or foreign proposals cannot be acted upon.
      final current = await _service.proposals(id);
      if (!_current(epoch)) return false;
      final match =
          current.proposals
              .where((p) => p.uuid == proposal.uuid && p.bookingId == id)
              .firstOrNull;
      if (match == null || !match.canDecide) {
        await loadProposals(id);
        mutationError = 'La propuesta ya no está disponible para decidir.';
        return false;
      }
      await _service.decideProposal(id, proposal.uuid, accept: accept);
      if (!_current(epoch)) return false;
      await loadProposals(id);
      // Acceptance records consent only; refresh the authoritative booking and preserve its itinerary.
      await refreshDetail(id);
      return true;
    } catch (failure) {
      if (_current(epoch)) {
        // A lost response can hide a committed decision. Re-read before exposing
        // an error or allowing another tap; never repeat the decision blindly.
        try {
          final latest = await _service.proposals(id);
          if (!_current(epoch)) return false;
          proposals = latest.proposals
              .where((entry) => entry.bookingId == id)
              .toList(growable: false);
          final resolved =
              proposals
                  .where((entry) => entry.uuid == proposal.uuid)
                  .firstOrNull;
          final expected =
              accept
                  ? EmptyLegRescheduleStatus.accepted
                  : EmptyLegRescheduleStatus.rejected;
          if (resolved?.status == expected) {
            await refreshDetail(id);
            return true;
          }
          mutationError =
              resolved != null && !resolved.canDecide
                  ? 'La propuesta ya recibió una decisión diferente.'
                  : bookingError(failure);
        } catch (_) {
          if (_current(epoch)) {
            mutationError =
                'No se pudo confirmar el resultado. Actualiza las propuestas antes de volver a intentarlo.';
          }
        }
      }
      return false;
    } finally {
      _decidingProposals.remove(proposal.uuid);
      if (_current(epoch)) {
        writing = false;
        notifyListeners();
      }
    }
  }

  void _setDetail(EmptyLegBookingDetail receipt) {
    final old = detail;
    final booking = receipt.booking;
    final candidate = booking.expiresAt.difference(receipt.serverTime);
    _budget =
        old?.id == booking.id &&
                old?.expiresAt == booking.expiresAt &&
                candidate > remaining
            ? remaining
            : candidate;
    _elapsed
      ..reset()
      ..start();
    if (old?.id == booking.id && old?.status != booking.status) _revision++;
    detail = booking;
    detailError = null;
    history = List.unmodifiable([
      booking,
      ...history.where((entry) => entry.id != booking.id),
    ]);
  }

  Future<bool> passengers(int id, List<String> names) async {
    if (!allows('replace_passengers', id)) return false;
    final cleaned = names.map((name) => name.trim()).toList();
    if (cleaned.length > detail!.quantity ||
        cleaned.any((name) => name.isEmpty || name.runes.length > 160)) {
      mutationError =
          'Verifica la cantidad de pasajeros y sus nombres completos.';
      notifyListeners();
      return false;
    }
    return _mutate(id, () => _service.replacePassengers(id, cleaned));
  }

  Future<bool> cancel(int id) async {
    if (!allows('cancel', id)) return false;
    return _mutate(id, () => _service.cancel(id));
  }

  Future<bool> _mutate(int id, Future<void> Function() action) async {
    final epoch = _epoch;
    ++_detailRequest;
    loadingDetail = false;
    writing = true;
    mutationError = null;
    notifyListeners();
    try {
      await action();
      if (!_current(epoch)) return false;
      _revision++;
      _setDetail(await _freshOwnedDetail(id, epoch));
      return true;
    } catch (failure) {
      if (!_current(epoch)) return false;
      mutationError = bookingError(failure);
      try {
        _setDetail(await _freshOwnedDetail(id, epoch));
      } catch (_) {
        if (_current(epoch)) {
          detailError = 'Actualiza el apartado para consultar su estado.';
        }
      }
      return false;
    } finally {
      if (_current(epoch)) {
        writing = false;
        notifyListeners();
      }
    }
  }

  Future<EmptyLegBookingDetail> _freshOwnedDetail(int id, int epoch) async {
    final receipt = await _service.detail(id);
    if (!_current(epoch)) throw StateError('Session changed');
    return receipt;
  }

  Future<void> loadHistory({bool more = false}) async {
    if (_disposed ||
        _account == null ||
        loadingHistory ||
        (more && (loadingMore || !hasMore))) {
      return;
    }
    final epoch = _epoch;
    final request = ++_listRequest;
    final completion = Completer<void>();
    _historyLoadCompletion = completion;
    final target = more ? _page + 1 : 1;
    loadingHistory = !more;
    loadingMore = more;
    historyError = null;
    notifyListeners();
    try {
      final page = await _service.list(target);
      if (!_current(epoch) || request != _listRequest) return;
      if (page.page != target) throw const FormatException('Página inválida');
      history = List.unmodifiable(
        {
          if (more)
            for (final row in history) row.id: row,
          for (final row in page.bookings) row.id: row,
        }.values,
      );
      _page = page.page;
      _lastPage = page.lastPage;
    } catch (failure) {
      if (_current(epoch) && request == _listRequest) {
        historyError = bookingError(failure);
      }
    } finally {
      if (_current(epoch) && request == _listRequest) {
        loadingHistory = loadingMore = false;
        notifyListeners();
      }
      if (identical(_historyLoadCompletion, completion)) {
        _historyLoadCompletion = null;
      }
      if (!completion.isCompleted) completion.complete();
    }
  }

  Future<void>? _historyDrain;

  Future<void> loadAllHistory() {
    if (_disposed || _account == null || historyFullyLoaded) {
      return Future<void>.value();
    }
    final active = _historyDrain;
    if (active != null) return active;
    late final Future<void> operation;
    operation = _drainHistory().whenComplete(() {
      if (identical(_historyDrain, operation)) _historyDrain = null;
    });
    _historyDrain = operation;
    return operation;
  }

  Future<void> _drainHistory() async {
    if (_account == null || _disposed) return;
    if (loadingHistory || loadingMore) {
      await _historyLoadCompletion?.future;
    }
    if (_page == 0 || historyError != null) await loadHistory();
    while (!_disposed && _account != null && hasMore && historyError == null) {
      await loadHistory(more: true);
      if (loadingHistory || loadingMore) {
        await _historyLoadCompletion?.future;
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _historyLoadCompletion?.complete();
    _historyLoadCompletion = null;
    _auth?.removeListener(_syncAccount);
    SessionCleanupRegistry.unregister(_clearForLogout);
    _elapsed.stop();
    super.dispose();
  }
}

String bookingError(Object failure) {
  if (failure is ApiException) {
    final payload = failure.payload;
    if (payload?['code'] == 'EMPTY_LEG_INSUFFICIENT_SEATS') {
      final count = (payload?['inventory'] as Map?)?['available_seats'];
      if (count == 0) return 'El vuelo se agotó.';
      if (count == 1) {
        return 'Ahora solo queda 1 lugar disponible. Actualiza tu selección.';
      }
      if (count is int) {
        return 'Ahora quedan $count lugares disponibles. Actualiza tu selección.';
      }
    }
    switch (failure.statusCode) {
      case 404:
        return 'El vuelo o apartado ya no está disponible para tu cuenta.';
      case 409:
        return switch (payload?['code']) {
          'IDEMPOTENCY_REQUEST_IN_PROGRESS' =>
            'La solicitud aún se está procesando.',
          'EMPTY_LEG_AIRCRAFT_CONFLICT' =>
            'La aeronave ya no está disponible en ese horario.',
          _ =>
            'El vuelo o apartado cambió de estado, o alcanzaste el límite de apartados.',
        };
      case 422:
        return 'Revisa la cantidad o los datos capturados.';
      case 429:
        return 'Demasiados intentos. Espera un momento antes de continuar.';
      case 503:
        return 'Los apartados no están disponibles en este momento.';
    }
  }
  return emptyLegError(failure);
}
