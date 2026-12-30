import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'core/app_theme.dart';
import 'core/config/app_environment.dart';
import 'core/cliente_api.dart';
import 'core/auth/notification_open_policy.dart';
import 'core/replay_guard.dart';
import 'providers/proveedor_autenticacion.dart';
import 'providers/proveedor_reservaciones.dart';
import 'providers/proveedor_flujo_trabajo.dart';
import 'providers/proveedor_reservas_empty_legs.dart';
import 'providers/proveedor_pagos_empty_legs.dart';
import 'providers/proveedor_notificaciones_empty_legs.dart';
import 'providers/proveedor_contratos_empty_legs.dart';
import 'screens/auth/pantalla_puerta_autenticacion.dart';
import 'screens/auth/pantalla_recuperar_contrasena.dart';
import 'screens/cliente/views/pantalla_historial_cliente.dart';
import 'screens/cliente/views/pantalla_pago_cliente.dart';
import 'screens/cliente/views/pantalla_solicitud_charter_notificacion.dart';
import 'services/servicio_notificaciones.dart';
import 'services/notification_payload_router.dart';
import 'screens/cliente/empty_legs/pantalla_empty_legs.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    AppEnvironment.current;
  } on StateError catch (error) {
    runApp(_EnvironmentNotConfiguredApp(message: error.message.toString()));
    return;
  }
  debugPaintBaselinesEnabled = false;
  debugPaintSizeEnabled = false;
  debugPaintPointersEnabled = false;
  debugPaintLayerBordersEnabled = false;
  debugRepaintRainbowEnabled = false;
  Intl.defaultLocale = 'es_MX';
  await initializeDateFormatting('es_MX');
  await initializeDateFormatting('es');
  try {
    await PushNotificationsService.initialize();
  } catch (error) {
    // Las notificaciones son una capacidad opcional. Un problema de Firebase,
    // FCM o APNs nunca debe bloquear autenticacion, cotizacion ni reservas.
    if (kDebugMode) {
      debugPrint(
        '[PUSH_DEBUG] Inicializacion no disponible: ${error.runtimeType}',
      );
    }
  }

  runApp(const MyApp());
}

class _EnvironmentNotConfiguredApp extends StatelessWidget {
  const _EnvironmentNotConfiguredApp({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 42),
              const SizedBox(height: 16),
              const Text(
                'Backend de Debug no configurado',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(message, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(
          lazy: false,
          create:
              (context) =>
                  EmptyLegBookingProvider()
                    ..attachAuth(context.read<AuthProvider>()),
        ),
        ChangeNotifierProvider(
          lazy: false,
          create:
              (context) =>
                  EmptyLegNotificationProvider()
                    ..attachAuth(context.read<AuthProvider>()),
        ),
        ChangeNotifierProvider(
          lazy: false,
          create:
              (context) =>
                  EmptyLegPaymentProvider()
                    ..attachAuth(context.read<AuthProvider>()),
        ),
        ChangeNotifierProvider(
          lazy: false,
          create:
              (context) =>
                  EmptyLegContractProvider()
                    ..attachAuth(context.read<AuthProvider>()),
        ),
        ChangeNotifierProvider(create: (_) => ReservationProvider()),
        ChangeNotifierProvider(create: (_) => WorkflowProvider()),
      ],
      child: const _RedSkyAppShell(),
    );
  }
}

class _RedSkyAppShell extends StatefulWidget {
  const _RedSkyAppShell();

  @override
  State<_RedSkyAppShell> createState() => _RedSkyAppShellState();
}

class _RedSkyAppShellState extends State<_RedSkyAppShell>
    with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final AppLinks _appLinks = AppLinks();
  StreamSubscription<Uri>? _paymentLinkSubscription;
  StreamSubscription<Map<String, dynamic>>? _pushOpenSubscription;
  StreamSubscription<Map<String, dynamic>>? _pushReceivedSubscription;
  AuthProvider? _observedAuth;
  Map<String, dynamic>? _pendingPushOpen;
  final Set<String> _openingPushEvents = {};
  final Set<String> _openedPushEvents = {};
  final ReplayGuard _paymentLinkReplayGuard = ReplayGuard();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pushOpenSubscription = PushNotificationsService.openedMessages.listen(
      (data) => unawaited(_handlePushOpen(data)),
    );
    _pushReceivedSubscription = PushNotificationsService.receivedMessages
        .listen((data) => unawaited(_handlePushReceived(data)));
    for (final data in PushNotificationsService.takePendingOpenedMessages()) {
      unawaited(_handlePushOpen(data));
    }
    _bindPaymentReturnLinks();
  }

  @override
  void dispose() {
    _paymentLinkSubscription?.cancel();
    _pushOpenSubscription?.cancel();
    _pushReceivedSubscription?.cancel();
    _observedAuth?.removeListener(_drainPendingPushOpen);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.read<AuthProvider>();
    if (_observedAuth == auth) return;
    _observedAuth?.removeListener(_drainPendingPushOpen);
    _observedAuth = auth..addListener(_drainPendingPushOpen);
    _drainPendingPushOpen();
  }

  void _drainPendingPushOpen() {
    final data = _pendingPushOpen;
    final auth = _observedAuth;
    if (data == null || auth == null || auth.isBootstrapping) return;
    if (!auth.isAuthenticated) return;
    _pendingPushOpen = null;
    if (canOpenClientNotification(
      isAuthenticated: auth.isAuthenticated,
      isClient: auth.role == AppUserRole.client,
    )) {
      unawaited(_handlePushOpen(data));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(PushNotificationsService.syncAuthenticatedDevice());
      final context = _navigatorKey.currentContext;
      if (context != null) {
        unawaited(
          context.read<EmptyLegNotificationProvider>().refreshUnreadCount(),
        );
      }
    }
  }

  Future<void> _handlePushOpen(Map<String, dynamic> data) async {
    final intent = parseClientNotificationIntent(data);
    final context = _navigatorKey.currentContext;
    if (!mounted || context == null || intent == null) {
      if (data['domain'] == 'charter' && mounted && context != null) {
        _showNotificationMessage(
          context,
          'No pudimos identificar la solicitud Chárter de esta notificación.',
        );
      }
      return;
    }
    final auth = context.read<AuthProvider>();
    if (shouldWaitForNotificationAuthentication(
      isBootstrapping: auth.isBootstrapping,
      isAuthenticated: auth.isAuthenticated,
    )) {
      _pendingPushOpen = Map<String, dynamic>.from(data);
      return;
    }
    if (!canOpenClientNotification(
      isAuthenticated: auth.isAuthenticated,
      isClient: auth.role == AppUserRole.client,
    )) {
      return;
    }

    final eventKey =
        intent.eventUuid ?? '${intent.target.name}:${intent.recordId}';
    if (_openedPushEvents.contains(eventKey) ||
        !_openingPushEvents.add(eventKey)) {
      return;
    }

    try {
      if (intent.target == ClientNotificationTarget.emptyLegBooking) {
        _rememberOpenedPushEvent(eventKey);
        await openEmptyLegBooking(context, intent.recordId);
        return;
      }

      try {
        final request = await ApiClient.instance.getClientFlightRequest(
          intent.recordId.toString(),
        );
        if (!mounted || !context.mounted) return;
        final currentAuth = context.read<AuthProvider>();
        if (!canOpenClientNotification(
          isAuthenticated: currentAuth.isAuthenticated,
          isClient: currentAuth.role == AppUserRole.client,
        )) {
          _pendingPushOpen = Map<String, dynamic>.from(data);
          return;
        }
        context.read<ReservationProvider>().applyClientFlightRequest(request);
        _rememberOpenedPushEvent(eventKey);
        await _navigatorKey.currentState?.push<void>(
          MaterialPageRoute<void>(
            builder:
                (_) => ClientCharterRequestDetailScreen(
                  flightRequestId: intent.recordId.toString(),
                  initialRequest: request,
                ),
          ),
        );
      } on ApiException catch (error) {
        if (error.statusCode == 401) {
          _pendingPushOpen = Map<String, dynamic>.from(data);
          return;
        }
        if (!mounted || !context.mounted) return;
        _showNotificationMessage(
          context,
          'No encontramos una solicitud Chárter disponible para tu cuenta. Te llevamos a Mis vuelos.',
        );
        _rememberOpenedPushEvent(eventKey);
        await _navigatorKey.currentState?.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const ClientHistoryScreen(showBackButton: false),
          ),
        );
      } catch (_) {
        if (mounted && context.mounted) {
          _showNotificationMessage(
            context,
            'No fue posible consultar la solicitud. Inténtalo de nuevo desde Mis vuelos Chárter.',
          );
        }
      }
    } finally {
      _openingPushEvents.remove(eventKey);
    }
  }

  Future<void> _handlePushReceived(Map<String, dynamic> data) async {
    final intent = parseClientNotificationIntent(data);
    if (intent?.target != ClientNotificationTarget.charterFlightRequest) return;
    final context = _navigatorKey.currentContext;
    if (!mounted || context == null) return;
    final auth = context.read<AuthProvider>();
    if (!canOpenClientNotification(
      isAuthenticated: auth.isAuthenticated,
      isClient: auth.role == AppUserRole.client,
    )) {
      return;
    }
    await context.read<ReservationProvider>().refreshClientFlightRequest(
      intent!.recordId.toString(),
    );
  }

  void _rememberOpenedPushEvent(String key) {
    _openedPushEvents.add(key);
    if (_openedPushEvents.length > 128) {
      _openedPushEvents.remove(_openedPushEvents.first);
    }
  }

  void _showNotificationMessage(BuildContext context, String message) {
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _bindPaymentReturnLinks() async {
    try {
      final initialUri = await _appLinks.getInitialLink();
      if (initialUri != null) {
        unawaited(_handlePaymentReturnLink(initialUri));
      }
    } catch (_) {}

    _paymentLinkSubscription = _appLinks.uriLinkStream.listen((uri) {
      unawaited(_handlePaymentReturnLink(uri));
    });
  }

  Future<void> _handlePaymentReturnLink(Uri uri) async {
    if (uri.scheme == 'redsky' &&
        uri.host == 'auth' &&
        uri.path == '/reset-password') {
      final token = uri.queryParameters['token']?.trim() ?? '';
      final email = uri.queryParameters['email']?.trim() ?? '';
      if (token.isEmpty || email.isEmpty) return;
      await Future<void>.delayed(Duration.zero);
      final navigator = _navigatorKey.currentState;
      if (!mounted || navigator == null) return;
      navigator.push(
        MaterialPageRoute(
          builder: (_) => PasswordRecoveryScreen(email: email, token: token),
        ),
      );
      return;
    }
    if (uri.scheme != kMobileCheckoutReturnScheme) return;
    if (uri.host != kMobileCheckoutReturnHost) return;
    if (uri.path != kMobileCheckoutReturnPath) return;

    final linkKey = uri.toString();
    if (ClientPaymentScreen.hasActiveCommercialAccessHandler) return;
    if (!_paymentLinkReplayGuard.accept(linkKey)) return;

    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;

    final navigator = _navigatorKey.currentState;
    if (navigator == null) return;

    final refreshTarget =
        uri.queryParameters['refresh']?.trim().toLowerCase() ?? '';
    final reservationId =
        (uri.queryParameters['reservation_id'] ??
                uri.queryParameters['reservationId'] ??
                uri.queryParameters['booking_id'] ??
                uri.queryParameters['bookingId'] ??
                '')
            .trim();
    final flightRequestId =
        (uri.queryParameters['flight_request_id'] ??
                uri.queryParameters['flightRequestId'] ??
                uri.queryParameters['request_id'] ??
                uri.queryParameters['requestId'] ??
                '')
            .trim();
    final checkoutSessionId =
        (uri.queryParameters['session_id'] ??
                uri.queryParameters['checkout_session_id'] ??
                uri.queryParameters['checkoutSessionId'] ??
                uri.queryParameters['sessionId'] ??
                '')
            .trim();
    final isFlightPaymentReturn =
        refreshTarget == 'flight_payment' ||
        refreshTarget == 'reservation_payment' ||
        reservationId.isNotEmpty ||
        flightRequestId.isNotEmpty;

    if (isFlightPaymentReturn) {
      if (ClientPaymentScreen.hasActiveReservationPaymentHandler) return;
      navigator.push(
        MaterialPageRoute(
          builder:
              (_) => ClientPaymentScreen(
                request: {
                  if (reservationId.isNotEmpty) 'reservation_id': reservationId,
                  if (reservationId.isNotEmpty) 'booking_id': reservationId,
                  if (flightRequestId.isNotEmpty)
                    'flight_request_id': flightRequestId,
                  if (checkoutSessionId.isNotEmpty)
                    'checkout_session_id': checkoutSessionId,
                },
                showBackButton: false,
                initialCheckoutReturnUri: uri,
                onOpenTrips: () {
                  final navigator = _navigatorKey.currentState;
                  if (navigator == null) return;
                  navigator.pushReplacement(
                    MaterialPageRoute(
                      builder:
                          (_) =>
                              const ClientHistoryScreen(showBackButton: false),
                    ),
                  );
                },
                onPaymentComplete: () async {
                  final context = _navigatorKey.currentContext;
                  if (context == null) return;
                  await context
                      .read<ReservationProvider>()
                      .loadClientWorkspaceData(force: true);
                  final navigator = _navigatorKey.currentState;
                  if (navigator == null) return;
                  navigator.pushReplacement(
                    MaterialPageRoute(
                      builder:
                          (_) =>
                              const ClientHistoryScreen(showBackButton: false),
                    ),
                  );
                },
              ),
        ),
      );
      return;
    }

    navigator.push(
      MaterialPageRoute(
        builder:
            (_) => ClientPaymentScreen(
              request: const {},
              commercialAccessMode: true,
              showBackButton: false,
              initialCheckoutReturnUri: uri,
              onPaymentComplete: () async {
                final context = _navigatorKey.currentContext;
                if (context == null) return;
                await context
                    .read<AuthProvider>()
                    .refreshCommercialAccessStatus();
                if (!context.mounted) return;
                Navigator.of(context).pop();
                await context
                    .read<ReservationProvider>()
                    .loadClientWorkspaceData(force: true);
              },
            ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      debugShowCheckedModeBanner: false,
      title: 'Red Sky',
      themeMode: ThemeMode.system,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      locale: const Locale('es', 'MX'),
      supportedLocales: const [
        Locale('es', 'MX'),
        Locale('es'),
        Locale('en', 'US'),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const AuthGateScreen(),
    );
  }
}
