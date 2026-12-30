import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';

import '../../../services/push_notifications_client.dart';

class PushNotificationSettingsCard extends StatefulWidget {
  const PushNotificationSettingsCard({super.key, this.client});

  final PushNotificationsClient? client;

  @override
  State<PushNotificationSettingsCard> createState() =>
      _PushNotificationSettingsCardState();
}

class _PushNotificationSettingsCardState
    extends State<PushNotificationSettingsCard>
    with WidgetsBindingObserver {
  static const _surface = Color(0xFF101C2D);
  static const _border = Color(0xFF24354A);
  static const _gold = Color(0xFFD8B25D);
  static const _secondary = Color(0xFF9AA9BC);

  late final PushNotificationsClient _client =
      widget.client ?? const FirebasePushNotificationsClient();
  AuthorizationStatus _status = AuthorizationStatus.notDetermined;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _refresh({bool syncIfAllowed = true}) async {
    final status = await _client.authorizationStatus();
    if (!mounted) return;
    setState(() {
      _status = status;
      _loading = false;
    });
    if (syncIfAllowed && _isAllowed(status)) {
      unawaited(_client.syncAuthenticatedDevice());
    }
  }

  Future<void> _activate() async {
    setState(() => _loading = true);
    await _client.requestPermissionContextually();
    await _refresh(syncIfAllowed: false);
  }

  bool get _allowed => _isAllowed(_status);

  static bool _isAllowed(AuthorizationStatus status) =>
      status == AuthorizationStatus.authorized ||
      status == AuthorizationStatus.provisional;

  @override
  Widget build(BuildContext context) {
    final denied = _status == AuthorizationStatus.denied;
    final title =
        _loading
            ? 'Preferencias de notificación'
            : _allowed
            ? 'Notificaciones activadas'
            : denied
            ? 'Notificaciones desactivadas'
            : 'Recibe avisos de tus vuelos';
    final description =
        _loading
            ? 'Consultando el permiso de este dispositivo…'
            : _allowed
            ? 'Te avisaremos cuando cambie el estado de una solicitud.'
            : denied
            ? 'Puedes habilitarlas desde los ajustes de la aplicación.'
            : 'Activa los avisos para conocer actualizaciones de tus solicitudes.';

    return Semantics(
      container: true,
      label: 'Configuración de notificaciones push',
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        decoration: BoxDecoration(
          color: _surface,
          border: Border.all(color: _border),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(
              _allowed
                  ? Icons.notifications_active_outlined
                  : Icons.notifications_none_rounded,
              color: _allowed ? const Color(0xFF55C88B) : _gold,
              size: 22,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    description,
                    style: const TextStyle(color: _secondary, fontSize: 11),
                  ),
                ],
              ),
            ),
            if (!_allowed)
              TextButton(
                onPressed: _loading ? null : _activate,
                style: TextButton.styleFrom(
                  foregroundColor: _gold,
                  minimumSize: const Size(48, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Text(
                  denied ? 'Ajustes' : 'Activar',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
