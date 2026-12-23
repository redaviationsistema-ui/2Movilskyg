import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'core/app_theme.dart';
import 'core/config/app_environment.dart';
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
import 'services/servicio_notificaciones.dart';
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
  } catch (error, stackTrace) {
    // Las notificaciones son una capacidad opcional. Un problema de Firebase,
    // FCM o APNs nunca debe bloquear autenticacion, cotizacion ni reservas.
    debugPrint(
      '[PUSH] Inicializacion no disponible; la app continuara sin push: '
      '${error.runtimeType}: $error',
    );
    debugPrint('[PUSH] stackTrace=$stackTrace');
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
                'Entorno DEMO no configurado',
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
  AuthProvider? _observedAuth;
  Map<String, dynamic>? _pendingPushOpen;
  final ReplayGuard _paymentLinkReplayGuard = ReplayGuard();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pushOpenSubscription = PushNotificationsService.openedMessages.listen(
      (data) => unawaited(_handlePushOpen(data)),
    );
    for (final data in PushNotificationsService.takePendingOpenedMessages()) {
      unawaited(_handlePushOpen(data));
    }
    _bindPaymentReturnLinks();
  }

  @override
  void dispose() {
    _paymentLinkSubscription?.cancel();
    _pushOpenSubscription?.cancel();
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
      final context = _navigatorKey.currentContext;
      if (context != null) {
        unawaited(
          context.read<EmptyLegNotificationProvider>().refreshUnreadCount(),
        );
      }
    }
  }

  Future<void> _handlePushOpen(Map<String, dynamic> data) async {
    if (data['domain'] != 'empty_legs') return;
    final idValue = data['booking_id'];
    final id =
        idValue is int ? idValue : int.tryParse(idValue?.toString() ?? '');
    final context = _navigatorKey.currentContext;
    if (!mounted || context == null || id == null || id < 1) return;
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
    await openEmptyLegBooking(context, id);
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
      builder: (context, child) {
        if (!AppEnvironment.current.showsEnvironmentBadge) return child!;
        return Stack(
          fit: StackFit.expand,
          children: [
            child ?? const SizedBox.shrink(),
            Positioned(
              top: MediaQuery.paddingOf(context).top + 8,
              right: 12,
              child: const IgnorePointer(child: _DemoEnvironmentBadge()),
            ),
          ],
        );
      },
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

class _DemoEnvironmentBadge extends StatelessWidget {
  const _DemoEnvironmentBadge();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xFFFFD166),
      borderRadius: BorderRadius.circular(6),
      boxShadow: const [
        BoxShadow(
          color: Color(0x55000000),
          blurRadius: 5,
          offset: Offset(0, 2),
        ),
      ],
    ),
    child: const Padding(
      padding: EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      child: Text(
        'DEMO',
        style: TextStyle(
          color: Color(0xFF1B2533),
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.8,
        ),
      ),
    ),
  );
}
