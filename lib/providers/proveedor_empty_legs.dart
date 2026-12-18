import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/cliente_api.dart';
import '../models/aeropuerto.dart';
import '../models/empty_legs/empty_leg.dart';
import '../services/servicio_empty_legs.dart';

class EmptyLegProvider extends ChangeNotifier {
  EmptyLegProvider({EmptyLegService? service})
    : _service = service ?? EmptyLegService();

  final EmptyLegService _service;
  final Map<int, EmptyLeg> _records = {};
  String? _account;
  int _catalogGeneration = 0;
  int _detailGeneration = 0;
  int _sessionGeneration = 0;
  int? _cursor;
  Timer? _deadlineTimer;
  bool _disposed = false;

  Airport? origin;
  Airport? destination;
  List<Airport> airports = const [];
  bool airportsLoaded = false;
  bool loadingAirports = false;
  String? airportError;
  bool loading = false;
  bool loadingMore = false;
  String? error;
  String? pageError;
  EmptyLeg? detail;
  bool loadingDetail = false;
  String? detailError;
  bool detailUnavailable = false;

  List<EmptyLeg> get legs => List.unmodifiable(_records.values);
  bool get hasMore => _cursor != null;

  void bindAccount(String? id) {
    if (_disposed || id == _account) return;
    _account = id;
    _catalogGeneration++;
    _detailGeneration++;
    _sessionGeneration++;
    _records.clear();
    _deadlineTimer?.cancel();
    _deadlineTimer = null;
    _cursor = null;
    origin = null;
    destination = null;
    airports = const [];
    airportsLoaded = false;
    loadingAirports = false;
    airportError = null;
    loading = false;
    loadingMore = false;
    error = null;
    pageError = null;
    detail = null;
    loadingDetail = false;
    detailError = null;
    detailUnavailable = false;
    if (id == null) {
      notifyListeners();
    } else {
      unawaited(refresh());
    }
  }

  Future<void> setFilters({Airport? origin, Airport? destination}) async {
    if (_account == null || _disposed) return;
    if (this.origin?.id == origin?.id &&
        this.destination?.id == destination?.id) {
      return;
    }
    this.origin = origin;
    this.destination = destination;
    _records.clear();
    _deadlineTimer?.cancel();
    _deadlineTimer = null;
    _cursor = null;
    await _load(reset: true);
  }

  Future<void> refresh({bool supersede = false}) async {
    if ((loading && !supersede) || _disposed || _account == null) return;
    await _load(reset: true);
  }

  Future<void> loadMore() async {
    if (_disposed || _account == null || loading || loadingMore || !hasMore) {
      return;
    }
    await _load(reset: false);
  }

  Future<void> _load({required bool reset}) async {
    if (reset) {
      _deadlineTimer?.cancel();
      _deadlineTimer = null;
    }
    final generation = ++_catalogGeneration;
    final cursor = reset ? null : _cursor;
    loading = reset;
    loadingMore = !reset;
    if (reset) error = null;
    pageError = null;
    notifyListeners();
    try {
      final page = await _service.list(
        originId: origin?.id,
        destinationId: destination?.id,
        afterId: cursor,
      );
      if (_disposed || generation != _catalogGeneration) return;
      if (reset) _records.clear();
      for (final leg in page.legs) {
        _records[leg.id] = leg;
      }
      _scheduleDeadlineRefresh();
      final next = page.nextAfterId;
      _cursor = next != null && (cursor == null || next > cursor) ? next : null;
    } catch (failure) {
      if (_disposed || generation != _catalogGeneration) return;
      if (reset) {
        error = emptyLegError(failure);
      } else {
        pageError = emptyLegError(failure);
      }
    } finally {
      if (!_disposed && generation == _catalogGeneration) {
        loading = false;
        loadingMore = false;
        notifyListeners();
      }
    }
  }

  Future<void> loadAirports() async {
    if (_disposed || _account == null || loadingAirports || airportsLoaded) {
      return;
    }
    final generation = _sessionGeneration;
    loadingAirports = true;
    airportError = null;
    notifyListeners();
    try {
      final result = await _service.airports();
      if (_disposed || generation != _sessionGeneration) return;
      airports = result;
      airportsLoaded = true;
    } catch (failure) {
      if (_disposed || generation != _sessionGeneration) return;
      airportError = emptyLegError(failure);
    } finally {
      if (!_disposed && generation == _sessionGeneration) {
        loadingAirports = false;
        notifyListeners();
      }
    }
  }

  Future<void> loadDetail(int id, {bool keepPrevious = false}) async {
    if (_disposed || _account == null || loadingDetail) return;
    final generation = ++_detailGeneration;
    loadingDetail = true;
    if (!keepPrevious || detail?.id != id) detail = null;
    detailUnavailable = false;
    detailError = null;
    notifyListeners();
    try {
      final result = await _service.detail(id);
      if (_disposed || generation != _detailGeneration) return;
      detail = result;
      if (_records.containsKey(id)) _records[id] = result;
      _scheduleDeadlineRefresh();
    } catch (failure) {
      if (_disposed || generation != _detailGeneration) return;
      detailUnavailable = failure is ApiException && failure.statusCode == 404;
      if (detailUnavailable) _records.remove(id);
      detailError = emptyLegError(failure);
    } finally {
      if (!_disposed && generation == _detailGeneration) {
        loadingDetail = false;
        notifyListeners();
      }
    }
  }

  void closeDetail() {
    if (_disposed) return;
    _detailGeneration++;
    loadingDetail = false;
    detail = null;
    detailError = null;
    detailUnavailable = false;
    notifyListeners();
  }

  void _scheduleDeadlineRefresh() {
    _deadlineTimer?.cancel();
    _deadlineTimer = null;
    final now = DateTime.now().toUtc();
    DateTime? nearest;
    final legs = [..._records.values, if (detail != null) detail!];
    for (final leg in legs) {
      final deadline = leg.publication?.deadline;
      if (deadline != null &&
          deadline.isAfter(now) &&
          (nearest == null || deadline.isBefore(nearest))) {
        nearest = deadline;
      }
    }
    final deadline = nearest;
    if (deadline == null) return;
    _deadlineTimer = Timer(
      deadline.difference(now) + const Duration(milliseconds: 10),
      () {
        if (!_disposed && _account != null) unawaited(refresh(supersede: true));
      },
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _deadlineTimer?.cancel();
    super.dispose();
  }
}

String emptyLegError(Object failure) {
  if (failure is ApiException) {
    switch (failure.statusCode) {
      case 401:
        return 'Tu sesión venció. Inicia sesión nuevamente.';
      case 403:
        return 'Tu cuenta no tiene acceso a Empty Legs.';
      case 404:
        return 'Este vuelo ya no está disponible.';
      case 422:
        return 'Revisa los filtros seleccionados e inténtalo de nuevo.';
      case final int status when status >= 500:
        return 'El servidor no pudo completar la consulta.';
    }
    if (failure.cause is TimeoutException) {
      return 'La consulta tardó demasiado. Intenta de nuevo.';
    }
    if (failure.cause is SocketException ||
        failure.cause is HttpException ||
        failure.cause is http.ClientException) {
      return 'No se pudo conectar. Revisa tu conexión.';
    }
  }
  return 'No se pudo leer la información de Empty Legs.';
}
