import 'dart:async';
import 'package:flutter/foundation.dart';

import 'package:flutter/material.dart';
import 'package:flutter_stripe/flutter_stripe.dart';

import '../core/cliente_api.dart';
import '../models/empty_legs/empty_leg_booking.dart';
import '../models/empty_legs/empty_leg_payment.dart';
import '../services/servicio_pagos_empty_legs.dart';
import 'proveedor_autenticacion.dart';
import '../screens/cliente/tema_cliente.dart';

abstract interface class EmptyLegPaymentSheet {
  Future<bool> present({
    required String publishableKey,
    required String clientSecret,
    bool production = false,
  });
}

class StripeEmptyLegPaymentSheet implements EmptyLegPaymentSheet {
  static String? _configuredPublishableKey;
  static bool _presenting = false;

  @override
  Future<bool> present({
    required String publishableKey,
    required String clientSecret,
    bool production = false,
  }) async {
    final mode = production ? 'live' : 'test';
    if (!RegExp('^pk_${mode}_[A-Za-z0-9]+\$').hasMatch(publishableKey)) {
      throw const EmptyLegPaymentSheetException(
        'La clave pública de Stripe no es válida para este ambiente.',
      );
    }
    if (_presenting) {
      throw const EmptyLegPaymentSheetException(
        'Ya hay un pago abierto en Stripe. Espera a que termine antes de continuar.',
      );
    }
    _presenting = true;
    var operation = 'configuración de Stripe';
    try {
      if (_configuredPublishableKey != publishableKey) {
        Stripe.publishableKey = publishableKey;
        Stripe.urlScheme = 'redsky';
        await Stripe.instance.applySettings();
        _configuredPublishableKey = publishableKey;
      }
      operation = 'initPaymentSheet';
      await Stripe.instance.initPaymentSheet(
        paymentSheetParameters: SetupPaymentSheetParameters(
          paymentIntentClientSecret: clientSecret,
          merchantDisplayName: 'Red Sky Group',
          primaryButtonLabel: 'Pagar',
          returnURL: 'redsky://cliente/empty-leg-payment',
          allowsDelayedPaymentMethods: false,
          style: ThemeMode.dark,
          appearance: const PaymentSheetAppearance(
            colors: PaymentSheetAppearanceColors(
              primary: ClientThemeColors.accent,
              background: ClientThemeColors.bg,
              componentBackground: ClientThemeColors.surface,
              componentBorder: ClientThemeColors.border,
              componentText: ClientThemeColors.text,
              primaryText: ClientThemeColors.text,
              secondaryText: ClientThemeColors.muted,
              placeholderText: ClientThemeColors.muted,
              icon: ClientThemeColors.accent,
            ),
            shapes: PaymentSheetShape(borderRadius: 14, borderWidth: 1),
            primaryButton: PaymentSheetPrimaryButtonAppearance(
              colors: PaymentSheetPrimaryButtonTheme(
                dark: PaymentSheetPrimaryButtonThemeColors(
                  background: ClientThemeColors.accent,
                  text: ClientThemeColors.textOnAccent,
                  successBackgroundColor: ClientThemeColors.accent,
                  successTextColor: ClientThemeColors.textOnAccent,
                ),
              ),
              shapes: PaymentSheetPrimaryButtonShape(borderWidth: 0),
            ),
          ),
        ),
      );
      operation = 'presentPaymentSheet';
      await Stripe.instance.presentPaymentSheet();
      return true;
    } on StripeException catch (error) {
      if (error.error.code == FailureCode.Canceled) return false;
      debugPrint(
        '[EmptyLegs Stripe] $operation falló (${error.error.code.name}).',
      );
      throw const EmptyLegPaymentSheetException(
        'Stripe no pudo completar la hoja de pago.',
      );
    } catch (error) {
      debugPrint('[EmptyLegs Stripe] $operation falló (${error.runtimeType}).');
      throw const EmptyLegPaymentSheetException(
        'No pudimos abrir Stripe. Estamos verificando el intento con el servidor.',
      );
    } finally {
      _presenting = false;
    }
  }
}

class EmptyLegPaymentSheetException implements Exception {
  const EmptyLegPaymentSheetException(this.message);
  final String message;
}

class EmptyLegPaymentProvider extends ChangeNotifier {
  EmptyLegPaymentProvider({
    EmptyLegPaymentApi? service,
    EmptyLegPaymentJournalStore? journal,
    EmptyLegPaymentSheet? sheet,
    Future<void> Function(Duration)? delay,
  }) : _service = service ?? EmptyLegPaymentService(),
       _journal = journal ?? EmptyLegPaymentIntentJournal(),
       _sheet = sheet ?? StripeEmptyLegPaymentSheet(),
       _delay = delay ?? Future<void>.delayed;

  final EmptyLegPaymentApi _service;
  final EmptyLegPaymentJournalStore _journal;
  final EmptyLegPaymentSheet _sheet;
  final Future<void> Function(Duration) _delay;
  AuthProvider? _auth;
  String? _account;
  bool _disposed = false;
  bool _busy = false;
  int _epoch = 0;
  int? _bookingId;
  EmptyLegPaymentAvailability? availability;
  EmptyLegPaymentHistory? history;
  EmptyLegPaymentAttempt? currentPayment;
  EmptyLegBooking? confirmedBooking;
  EmptyLegBooking? bookingSnapshot;
  bool availabilityFresh = false;
  String? errorMessage;
  String? historyErrorMessage;
  String? statusMessage;

  bool get busy => _busy;
  int? get bookingId => _bookingId;
  String? get account => _account;
  bool get paymentsEnabled => availability?.paymentsEnabled == true;
  bool get paymentSheetConfigured =>
      availabilityFresh &&
      availability?.paymentsAvailable == true &&
      _runtimeWithApiHost().allowsPayments;
  bool get canRecoverPayment =>
      availability?.paymentsEnabled == true &&
      _runtimeWithApiHost().allowsPayments;
  String? get financialReviewCode =>
      currentPayment?.failureCode == 'creation_outcome_uncertain'
          ? currentPayment?.failureCode
          : null;

  void attachAuth(AuthProvider auth) {
    if (identical(_auth, auth)) return;
    _auth?.removeListener(_onAuthChanged);
    _auth = auth;
    auth.addListener(_onAuthChanged);
    _onAuthChanged();
  }

  void _onAuthChanged() {
    final auth = _auth;
    final next =
        auth != null && auth.isAuthenticated && auth.role == AppUserRole.client
            ? auth.user?.id
            : null;
    bindAccount(next);
  }

  void bindAccount(String? next) {
    if (_account == next || _disposed) return;
    _account = next;
    ++_epoch;
    _busy = false;
    _bookingId = null;
    availability = null;
    availabilityFresh = false;
    history = null;
    currentPayment = null;
    confirmedBooking = null;
    bookingSnapshot = null;
    errorMessage = statusMessage = null;
    historyErrorMessage = null;
    notifyListeners();
  }

  bool _current(int epoch, String account) =>
      !_disposed && epoch == _epoch && _account == account;

  Future<void> refresh(int bookingId) async {
    final account = _account;
    if (account == null || _busy || _disposed) return;
    final epoch = _epoch;
    _bookingId = bookingId;
    _busy = true;
    availabilityFresh = false;
    errorMessage = null;
    historyErrorMessage = null;
    notifyListeners();
    try {
      final availabilityFuture = _service.availability(bookingId);
      final historyFuture = _service.history(bookingId);
      final bookingFuture = _service.booking(bookingId);
      EmptyLegPaymentAvailability? freshAvailability;
      try {
        freshAvailability = await availabilityFuture;
      } catch (failure) {
        if (_current(epoch, account)) errorMessage = _safeError(failure);
      }
      try {
        final freshBooking = await bookingFuture;
        if (_current(epoch, account)) bookingSnapshot = freshBooking;
      } catch (_) {
        // Financial availability remains useful if the itinerary endpoint fails.
      }
      try {
        final freshHistory = await historyFuture;
        if (_current(epoch, account)) {
          history = freshHistory;
          historyErrorMessage = null;
        }
      } catch (failure) {
        if (_current(epoch, account)) {
          historyErrorMessage = _safeError(failure);
        }
      }
      if (!_current(epoch, account)) return;
      if (freshAvailability == null) return;
      availability = freshAvailability;
      availabilityFresh = true;
      final active = availability!.activeAttempt;
      currentPayment = active;
    } catch (failure) {
      if (_current(epoch, account)) errorMessage = _safeError(failure);
    } finally {
      if (_current(epoch, account)) {
        _busy = false;
        notifyListeners();
      }
    }
  }

  Future<void> pay(int bookingId, String purpose) async {
    final account = _account;
    if (account == null || _busy || _disposed || _bookingId != bookingId) {
      return;
    }
    final epoch = _epoch;
    _busy = true;
    availabilityFresh = false;
    errorMessage = null;
    statusMessage = null;
    confirmedBooking = null;
    notifyListeners();
    try {
      final fresh = await _service.availability(bookingId);
      if (!_current(epoch, account)) return;
      availability = fresh;
      availabilityFresh = true;
      final runtime = _runtimeWithApiHost();
      _debugPaymentSheetValidation(bookingId, fresh, runtime);
      if (!fresh.isConsistent || fresh.paymentMode != runtime.paymentMode) {
        throw const EmptyLegPaymentSheetException(
          'Laravel devolvió una configuración de pago inconsistente. Actualiza la reservación.',
        );
      }
      if (!fresh.paymentsEnabled || !runtime.allowsPayments) {
        throw const EmptyLegPaymentSheetException(
          'Los pagos no están disponibles en este momento o su configuración no es válida.',
        );
      }
      if (!fresh.passengersComplete) {
        throw const EmptyLegPaymentSheetException(
          'Completa los pasajeros antes de pagar.',
        );
      }
      if (fresh.financialStatus == 'review_required') {
        throw const EmptyLegPaymentSheetException(
          'Tu pago requiere revisión. No inicies otro intento.',
        );
      }

      final active = fresh.activeAttempt;
      if (active == null && !fresh.actions.containsKey(purpose) && kDebugMode) {
        debugPrint(
          '[EMPTY_LEG_PAYMENT_DEBUG] booking_id=$bookingId '
          'button_block_condition=action_not_authorized purpose=$purpose',
        );
      }
      Map<String, String>? journal;
      if (active != null) {
        if (active.purpose != purpose) {
          throw const EmptyLegPaymentSheetException(
            'Ya existe un pago pendiente para esta reservación. Resuélvelo antes de elegir otra opción.',
          );
        }
        journal = await _journal.read(account, bookingId, purpose);
        if (journal == null) {
          currentPayment = active;
          statusMessage =
              'Existe un intento activo, pero falta su clave local de recuperación. No se iniciará otro cobro.';
          await refresh(bookingId);
          return;
        }
        if (journal['payment_id'] != null &&
            journal['payment_id'] != active.id) {
          throw const EmptyLegPaymentSheetException(
            'La referencia local no coincide con el intento activo. No se iniciará otro cobro.',
          );
        }
      } else {
        if (!fresh.actions.containsKey(purpose)) {
          throw const EmptyLegPaymentSheetException(
            'Este tipo de pago no está disponible en el estado actual de tu reservación.',
          );
        }
        final previous = await _journal.read(account, bookingId, purpose);
        if (previous != null && previous['payment_id'] != null) {
          final old = await _service.payment(
            bookingId,
            previous['payment_id']!,
          );
          if (old.isActive) {
            throw const EmptyLegPaymentSheetException(
              'El intento anterior sigue activo. Consulta su estado antes de continuar.',
            );
          }
          await _journal.remove(account, bookingId, purpose);
        }
        journal = await _journal.getOrCreate(account, bookingId, purpose);
      }
      if (!_current(epoch, account)) return;

      statusMessage = 'Preparando el pago seguro…';
      notifyListeners();
      final created = await _service.createOrRecover(
        bookingId: bookingId,
        purpose: purpose,
        idempotencyKey: journal['key']!,
      );
      if (!_current(epoch, account)) return;
      final authorizedAmount =
          active?.amountRequestedMinor ?? fresh.actions[purpose]?.amountMinor;
      if (created.payment.paymentMode != fresh.paymentMode ||
          created.payment.purpose != purpose ||
          authorizedAmount == null ||
          created.payment.amountRequestedMinor != authorizedAmount ||
          created.payment.currency != fresh.currency) {
        throw const EmptyLegPaymentSheetException(
          'El intento no coincide con el modo o importe autorizado por Laravel. No se abrirá Stripe.',
        );
      }
      currentPayment = created.payment;
      await _journal.write(account, bookingId, purpose, {
        ...journal,
        'payment_id': created.payment.id,
      });
      if (!created.payment.canPresentPaymentSheet) {
        await _verify(bookingId, created.payment.id, epoch, account);
        return;
      }
      final secret = created.clientSecret;
      if (secret == null || secret.isEmpty) {
        statusMessage =
            'El intento está registrado. Estamos verificando su resultado con el servidor.';
        await _verify(bookingId, created.payment.id, epoch, account);
        return;
      }

      statusMessage =
          'Completa la tarjeta en Stripe. No cierres ni inicies otro pago mientras se verifica.';
      notifyListeners();
      try {
        await _sheet.present(
          publishableKey: runtime.publishableKey,
          clientSecret: secret,
          production: runtime.isLive,
        );
      } on EmptyLegPaymentSheetException catch (failure) {
        // PaymentSheet can fail after Stripe has received the confirmation.
        // Keep the same journal and query Laravel instead of generating a key.
        statusMessage = failure.message;
      }
      if (!_current(epoch, account)) return;
      statusMessage =
          'Estamos verificando el estado de tu pago. No realices otro pago mientras se confirma esta operación.';
      await _verify(bookingId, created.payment.id, epoch, account);
    } catch (failure) {
      if (_current(epoch, account)) {
        errorMessage = _safeError(failure);
        if (failure is ApiException &&
            (failure.statusCode == null || failure.statusCode! >= 500)) {
          statusMessage =
              'El resultado puede estar pendiente. Conservamos la misma referencia y no se iniciará otro cobro.';
        }
      }
    } finally {
      if (_current(epoch, account)) {
        _busy = false;
        notifyListeners();
      }
    }
  }

  /// Recupera únicamente el intento activo reportado por Laravel. No crea pagos.
  Future<void> recoverActiveAttempt(int bookingId) async {
    final account = _account;
    final known = availability?.activeAttempt;
    if (account == null ||
        _busy ||
        _disposed ||
        _bookingId != bookingId ||
        known == null ||
        known.status != 'requires_action') {
      return;
    }
    final epoch = _epoch;
    _busy = true;
    availabilityFresh = false;
    errorMessage = null;
    statusMessage = null;
    notifyListeners();
    try {
      final fresh = await _service.availability(bookingId);
      if (!_current(epoch, account)) return;
      availability = fresh;
      availabilityFresh = true;
      final runtime = _runtimeWithApiHost();
      _debugPaymentSheetValidation(bookingId, fresh, runtime);
      if (!fresh.isConsistent || fresh.paymentMode != runtime.paymentMode) {
        throw const EmptyLegPaymentSheetException(
          'Laravel devolvió una configuración de pago inconsistente. Actualiza la reservación.',
        );
      }
      if (!fresh.paymentsEnabled || !runtime.allowsPayments) {
        throw const EmptyLegPaymentSheetException(
          'La recuperación de pagos está deshabilitada o su configuración no es válida.',
        );
      }
      final active = fresh.activeAttempt;
      if (active == null ||
          active.id != known.id ||
          active.status != 'requires_action' ||
          fresh.financialStatus == 'review_required') {
        availability = fresh;
        throw const EmptyLegPaymentSheetException(
          'Ya no es posible recuperar este intento. Actualiza el estado del pago.',
        );
      }
      final detail = await _service.payment(bookingId, active.id);
      if (!_current(epoch, account)) return;
      if (detail.id != active.id || detail.status != 'requires_action') {
        throw const EmptyLegPaymentSheetException(
          'El intento ya no requiere autenticación. No se abrirá Stripe.',
        );
      }
      final recovered = await _service.recover(
        bookingId: bookingId,
        paymentId: active.id,
      );
      if (!_current(epoch, account)) return;
      if (recovered.payment.id != active.id ||
          recovered.payment.status != 'requires_action' ||
          recovered.payment.paymentMode != fresh.paymentMode ||
          recovered.payment.purpose != active.purpose ||
          recovered.payment.amountRequestedMinor !=
              active.amountRequestedMinor ||
          recovered.payment.currency != active.currency) {
        throw const FormatException(
          'La información recibida no coincide con este intento de pago.',
        );
      }
      currentPayment = recovered.payment;
      final secret = recovered.clientSecret;
      if (secret == null || secret.isEmpty) {
        statusMessage =
            'No fue posible abrir la pantalla de pago. Consulta el estado antes de intentarlo de nuevo.';
        await _verify(bookingId, active.id, epoch, account);
        return;
      }
      statusMessage =
          'Se recuperó el mismo intento. Completa la autenticación para continuar.';
      notifyListeners();
      try {
        await _sheet.present(
          publishableKey: runtime.publishableKey,
          clientSecret: secret,
          production: runtime.isLive,
        );
      } on EmptyLegPaymentSheetException catch (failure) {
        statusMessage = failure.message;
      }
      if (!_current(epoch, account)) return;
      await _verify(bookingId, active.id, epoch, account);
    } catch (failure) {
      if (_current(epoch, account)) errorMessage = _safeError(failure);
    } finally {
      if (_current(epoch, account)) {
        _busy = false;
        notifyListeners();
      }
    }
  }

  EmptyLegPaymentRuntime _runtimeWithApiHost() {
    return EmptyLegPaymentRuntime(
      enabled: availability?.paymentsEnabled == true,
      paymentMode: availability?.paymentMode ?? 'unknown',
      publishableKey: availability?.stripePublishableKey ?? '',
      apiHost: _service.apiHost,
    );
  }

  void _debugPaymentSheetValidation(
    int bookingId,
    EmptyLegPaymentAvailability fresh,
    EmptyLegPaymentRuntime runtime,
  ) {
    if (!kDebugMode) return;
    final key = fresh.stripePublishableKey;
    final keyMode =
        key.startsWith('pk_test_')
            ? 'TEST'
            : key.startsWith('pk_live_')
            ? 'LIVE'
            : 'UNKNOWN';
    final condition =
        !fresh.isConsistent
            ? 'api_response_inconsistent'
            : fresh.paymentMode != runtime.paymentMode
            ? 'payment_mode_mismatch'
            : !fresh.paymentsEnabled
            ? 'payments_disabled'
            : !runtime.allowsPayments
            ? 'stripe_public_key_missing_invalid_or_cross_mode'
            : !fresh.paymentsAvailable
            ? 'payments_not_available'
            : fresh.actions.isEmpty
            ? 'actions_empty'
            : !fresh.passengersComplete
            ? 'passengers_incomplete'
            : fresh.financialStatus == 'review_required'
            ? 'financial_review_required'
            : 'none';
    debugPrint(
      '[EMPTY_LEG_PAYMENT_DEBUG] booking_id=$bookingId '
      'payment_mode=${fresh.paymentMode} stripe_key_present=${key.isNotEmpty} '
      'stripe_key_mode=$keyMode payment_sheet_validation=${runtime.allowsPayments && fresh.isConsistent} '
      'button_block_condition=$condition',
    );
  }

  Future<void> reconcile(int bookingId, String paymentId) async {
    final account = _account;
    if (account == null || _busy || _disposed) return;
    final epoch = _epoch;
    _busy = true;
    statusMessage =
        'Estamos verificando el estado de tu pago. No realices otro pago mientras se confirma esta operación.';
    errorMessage = null;
    notifyListeners();
    try {
      await _verify(bookingId, paymentId, epoch, account);
    } catch (failure) {
      if (_current(epoch, account)) errorMessage = _safeError(failure);
    } finally {
      if (_current(epoch, account)) {
        _busy = false;
        notifyListeners();
      }
    }
  }

  Future<void> _verify(
    int bookingId,
    String paymentId,
    int epoch,
    String account,
  ) async {
    Object? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      if (!_current(epoch, account)) return;
      try {
        currentPayment = await _service.reconcile(bookingId, paymentId);
        if (currentPayment!.status == 'succeeded' ||
            currentPayment!.status == 'cancelled' ||
            currentPayment!.status == 'failed' ||
            currentPayment!.status == 'requires_action') {
          break;
        }
      } catch (failure) {
        lastError = failure;
        if (failure is ApiException &&
            failure.payload?['code'] != 'PAYMENT_REFERENCE_NOT_READY' &&
            failure.statusCode != null &&
            failure.statusCode != 503) {
          break;
        }
      }
      if (attempt < 2) await _delay(const Duration(seconds: 2));
    }
    if (!_current(epoch, account)) return;
    if (lastError != null && currentPayment?.status != 'succeeded') {
      errorMessage =
          'No pudimos confirmar todavía el estado del pago. Puedes consultar esta reservación más tarde; no repitas el cobro.';
    }
    final booking = await _service.booking(bookingId);
    if (!_current(epoch, account)) return;
    confirmedBooking =
        booking.status == EmptyLegBookingStatus.confirmed ? booking : null;
    if (confirmedBooking != null) {
      statusMessage = 'La reservación está confirmada.';
    } else if (booking.financial?.status == 'refund_pending') {
      statusMessage =
          'El pago fue recibido tarde y la devolución está pendiente.';
    } else if (booking.financial?.status == 'review_required') {
      statusMessage = 'El movimiento requiere revisión. No inicies otro pago.';
    } else if (currentPayment?.status == 'succeeded') {
      statusMessage =
          'El procesador recibió el pago, pero aún no se confirma la reservación.';
    } else {
      statusMessage = 'La reservación sigue pendiente de confirmación.';
    }
    availability = await _service.availability(bookingId);
    history = await _service.history(bookingId);
  }

  Future<void> refreshHistory(int bookingId) async {
    final account = _account;
    if (account == null || _busy) return;
    final epoch = _epoch;
    _bookingId = bookingId;
    history = null;
    _busy = true;
    errorMessage = null;
    notifyListeners();
    try {
      final result = await _service.history(bookingId);
      if (_current(epoch, account)) history = result;
    } catch (failure) {
      if (_current(epoch, account)) errorMessage = _safeError(failure);
    } finally {
      if (_current(epoch, account)) {
        _busy = false;
        notifyListeners();
      }
    }
  }

  String _safeError(Object failure) {
    if (failure is ApiException) {
      final code = failure.payload?['code']?.toString();
      return switch (code) {
        'PAYMENT_ATTEMPT_IN_PROGRESS' =>
          'Ya existe un intento pendiente. Recupéralo antes de iniciar otro pago.',
        'PAYMENT_NOT_AVAILABLE' =>
          'Este pago no está disponible. Actualiza la reservación.',
        'PAYMENT_CREATION_UNCERTAIN' || 'PAYMENT_REFERENCE_NOT_READY' =>
          'El resultado del intento aún es incierto. Conservamos la misma clave; consulta el estado antes de continuar.',
        'PAYMENT_CREATION_REQUIRES_REVIEW' =>
          'El intento requiere revisión. No realices otro pago.',
        'EMPTY_LEG_PAYMENTS_UNAVAILABLE' =>
          'Los pagos de Empty Legs están deshabilitados en este ambiente.',
        'PAYMENT_RECONCILIATION_UNAVAILABLE' =>
          'La conciliación no está disponible. El resultado sigue pendiente.',
        _ =>
          failure.statusCode == 401
              ? 'Tu sesión venció. Inicia sesión nuevamente y consulta la reservación.'
              : failure.statusCode == 429
              ? 'Espera antes de volver a consultar el estado del pago.'
              : failure.statusCode == 404
              ? 'No se encontró esta reservación o no pertenece a esta cuenta.'
              : 'No pudimos completar la operación. Actualiza el estado antes de volver a intentar.',
      };
    }
    if (failure is EmptyLegPaymentSheetException) return failure.message;
    if (failure is FormatException) return failure.message;
    return 'No pudimos consultar el pago. Su estado puede seguir pendiente.';
  }

  @override
  void dispose() {
    _disposed = true;
    ++_epoch;
    _auth?.removeListener(_onAuthChanged);
    super.dispose();
  }
}
