import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../core/cliente_api.dart';
import '../core/auth/session_cleanup_registry.dart';
import '../models/empty_legs/empty_leg_contract.dart';
import '../services/servicio_contratos_empty_legs.dart';
import 'proveedor_autenticacion.dart';

class EmptyLegContractProvider extends ChangeNotifier {
  EmptyLegContractProvider({EmptyLegContractService? service})
    : _service = service ?? EmptyLegContractService();

  final EmptyLegContractService _service;
  AuthProvider? _auth;
  String? _account;
  int _epoch = 0;
  int? _bookingId;
  bool _disposed = false;
  Future<void>? _refreshing;
  String? _generationKey;
  int? _generationKeyBookingId;

  EmptyLegContractState? state;
  bool loading = false;
  bool generating = false;
  bool downloading = false;
  String? error;
  String? message;
  Map<String, dynamic>? cancellation;
  bool cancellationLoading = false;
  bool cancellationRequesting = false;
  String? _cancellationKey;

  void attachAuth(AuthProvider auth) {
    if (identical(_auth, auth)) return;
    _auth?.removeListener(_onAuthChanged);
    _auth = auth;
    auth.addListener(_onAuthChanged);
    SessionCleanupRegistry.register(_clearForLogout);
    _onAuthChanged();
  }

  void _onAuthChanged() {
    final auth = _auth;
    final next =
        auth != null && auth.isAuthenticated && auth.role == AppUserRole.client
            ? auth.user?.id
            : null;
    if (_account == next) return;
    _account = next;
    _epoch++;
    _bookingId = null;
    state = null;
    cancellation = null;
    _cancellationKey = null;
    error = message = null;
    _generationKey = null;
    _generationKeyBookingId = null;
    loading = generating = downloading = false;
    notifyListeners();
  }

  Future<void> _clearForLogout() async {
    _account = null;
    _epoch++;
    _bookingId = null;
    state = null;
    cancellation = null;
    _cancellationKey = null;
    error = message = null;
    _generationKey = null;
    _generationKeyBookingId = null;
    loading = generating = downloading = false;
    notifyListeners();
  }

  bool _isCurrent(int epoch, String account) =>
      !_disposed && _epoch == epoch && _account == account;

  Future<void> refresh(int bookingId) async {
    final account = _account;
    if (_disposed || account == null || bookingId < 1) return;
    if (generating) return;
    final ongoing = _refreshing;
    if (ongoing != null && _bookingId == bookingId) return ongoing;
    final epoch = ++_epoch;
    _bookingId = bookingId;
    loading = true;
    error = null;
    notifyListeners();
    final request = _load(bookingId, account, epoch);
    _refreshing = request;
    await request;
    if (identical(_refreshing, request)) _refreshing = null;
  }

  Future<void> _load(int bookingId, String account, int epoch) async {
    try {
      final result = await _service.state(bookingId);
      if (!_isCurrent(epoch, account)) return;
      state = result;
      error = null;
      await _loadCancellation(bookingId, account, epoch);
    } catch (failure) {
      if (!_isCurrent(epoch, account)) return;
      error =
          failure is ApiException
              ? failure.message
              : 'No se pudo consultar la documentación. Inténtalo de nuevo.';
    } finally {
      if (_isCurrent(epoch, account)) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> _loadCancellation(
    int bookingId,
    String account,
    int epoch,
  ) async {
    cancellationLoading = true;
    notifyListeners();
    try {
      final result = await _service.cancellation(bookingId);
      if (_isCurrent(epoch, account)) cancellation = result;
    } catch (_) {
      if (_isCurrent(epoch, account)) cancellation = null;
    } finally {
      if (_isCurrent(epoch, account)) {
        cancellationLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> requestCancellation(int bookingId, String reason) async {
    final account = _account;
    if (_disposed ||
        account == null ||
        state?.bookingId != bookingId ||
        state?.signatureStatus != 'declined' ||
        cancellationRequesting) {
      return;
    }
    _cancellationKey ??= const Uuid().v4();
    final epoch = _epoch;
    cancellationRequesting = true;
    error = null;
    notifyListeners();
    try {
      cancellation = await _service.requestCancellation(
        bookingId,
        reason: reason,
        idempotencyKey: _cancellationKey!,
      );
      if (!_isCurrent(epoch, account)) return;
      _cancellationKey = null;
      message =
          'La solicitud quedó registrada. Laravel confirmará cualquier devolución.';
    } catch (failure) {
      if (!_isCurrent(epoch, account)) return;
      error =
          failure is ApiException
              ? failure.message
              : 'No se pudo confirmar la solicitud. Verifica el estado antes de reintentar.';
    } finally {
      if (_isCurrent(epoch, account)) {
        cancellationRequesting = false;
        notifyListeners();
      }
    }
  }

  Future<void> generate(int bookingId) async {
    final account = _account;
    final current = state;
    if (_disposed ||
        account == null ||
        generating ||
        current?.bookingId != bookingId ||
        !current!.actions.generate) {
      return;
    }
    if (_generationKeyBookingId != bookingId || _generationKey == null) {
      _generationKeyBookingId = bookingId;
      _generationKey = const Uuid().v4();
    }
    final key = _generationKey!;
    final epoch = _epoch;
    generating = true;
    error = null;
    message = 'Preparando tu documento…';
    notifyListeners();
    try {
      final result = await _service.generate(bookingId, idempotencyKey: key);
      if (!_isCurrent(epoch, account)) return;
      state = result;
      _generationKey = null;
      _generationKeyBookingId = null;
      message =
          result.documentAvailable
              ? 'Tu contrato está disponible.'
              : 'La solicitud fue recibida. Consulta el estado en un momento.';
    } catch (failure) {
      if (!_isCurrent(epoch, account)) return;
      final responseHasContractState =
          failure is ApiException && failure.payload?['contract_state'] is Map;
      error =
          responseHasContractState
              ? null
              : failure is ApiException
              ? failure.message
              : 'No se pudo conectar. Tu reservación y tus pagos no fueron modificados.';
      if (failure is ApiException && failure.statusCode != null) {
        _generationKey = null;
        _generationKeyBookingId = null;
        final payload = failure.payload;
        if (payload is Map && payload?['contract_state'] is Map) {
          try {
            state = EmptyLegContractState.fromResponse({
              'contract_state': payload?['contract_state'],
            });
          } catch (_) {
            // Keep the last valid contract state.
          }
        }
      }
    } finally {
      if (_isCurrent(epoch, account)) {
        generating = false;
        notifyListeners();
      }
    }
  }

  Future<Uint8List> downloadDocument(int bookingId, {bool signed = false}) {
    final current = state;
    final authorized =
        signed
            ? current?.actions.downloadSignedDocument == true &&
                current?.signedDocumentAvailable == true &&
                current?.snapshotIntegrity == true
            : current?.actions.viewDocument == true &&
                current?.documentAvailable == true &&
                current?.snapshotIntegrity == true;
    if (_disposed ||
        _account == null ||
        current?.bookingId != bookingId ||
        !authorized) {
      throw StateError('Laravel no autorizó la descarga de este documento.');
    }
    return _service.document(bookingId, signed: signed);
  }

  Future<EmptyLegSignatureStart> startSignature(int bookingId) async {
    final current = state;
    if (_disposed ||
        _account == null ||
        current?.bookingId != bookingId ||
        current?.actions.sign != true ||
        !current!.documentAvailable ||
        current.snapshotIntegrity != true) {
      throw StateError('Laravel no autorizó el inicio de la firma.');
    }
    return _service.startSignature(bookingId);
  }

  Future<Map<String, dynamic>> currentTerms(int bookingId) async {
    if (_disposed || _account == null || bookingId < 1) {
      throw StateError('Inicia sesión para consultar los términos.');
    }
    return _service.currentTerms(bookingId);
  }

  Future<void> acceptTerms(
    int bookingId, {
    required String version,
    required String contentSha256,
  }) async {
    if (_disposed || _account == null || bookingId < 1) {
      throw StateError('Inicia sesión para aceptar los términos.');
    }
    await _service.acceptTerms(
      bookingId,
      version: version,
      contentSha256: contentSha256,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    _auth?.removeListener(_onAuthChanged);
    super.dispose();
  }
}
