# Empty Legs Fase 7B — Flutter

## Alcance y arquitectura

Esta fase añade al cliente móvil el centro interno de notificaciones Empty Legs y la respuesta a propuestas de reprogramación. Reutiliza `ApiClient`, `Provider`, `PushNotificationsService`, el registro de dispositivo existente y el detalle de apartados de Fases 5B/6B. No modifica Laravel, Vue, Charter, pagos ni el itinerario existente.

- `EmptyLegNotification` valida el dominio `empty_legs`, referencias numéricas positivas, timestamps con zona/UTC y destinos lógicos allowlisted. Los destinos de payload son sugerencias: al abrir un booking se consulta de nuevo el detalle protegido por Laravel.
- `EmptyLegNotificationService` encapsula listado, contador y marcado como leído.
- `EmptyLegNotificationProvider` pagina, preserva el último contador válido si falla la consulta, limpia memoria al cambiar sesión y descarta respuestas de una cuenta anterior.
- `EmptyLegBookingService` y `EmptyLegBookingProvider` consultan y deciden propuestas solo para el booking autenticado. La vista vuelve a consultar estado antes de decidir.
- `EmptyLegNotificationsScreen` presenta las notificaciones disponibles, refresh, paginación y entrada al booking. El icono existente muestra insignia solo si el contador remoto fue leído con éxito.
- `PushNotificationsService` se amplió (no se creó una segunda instancia) con eventos foreground, taps de notificación local y permiso contextual. Los mensajes no confirman pagos ni reservas.

## Contratos Laravel consumidos

Todas las rutas usan `ApiClient` autenticado y prefijo `/api/v1` configurado por `API_BASE_URL`:

```http
GET  /client/empty-leg-notifications?page=1&per_page=20&types%5B0%5D=empty_legs.payment.verified
GET  /client/empty-leg-notifications/unread-count
POST /client/empty-leg-notifications/{notification}/read
GET  /client/empty-leg-bookings/{booking}
GET  /client/empty-leg-bookings/{booking}/reschedule-proposals
POST /client/empty-leg-bookings/{booking}/reschedule-proposals/{proposal}/accept
POST /client/empty-leg-bookings/{booking}/reschedule-proposals/{proposal}/reject
```

El listado devuelve `success`, paginador Laravel en `notifications`, y `unread_count`. Los registros contienen `id`, `type`, `title`, `message`, `data`/`payload`, `read_at` y `created_at`. El cliente utiliza `data`, con fallback a `payload`, y filtra `type`/`domain` del módulo. El filtro usa `types[0]`, contrato de arreglo validado por Laravel; el badge consulta el contador sin filtro. El contador entrega `unread_count`. Marcar leído no requiere campos de body y el cliente vuelve a consultar servidor/listado; no inventa `read_at` local.

Ejemplo contractual leído por Flutter:

```json
{
  "success": true,
  "unread_count": 1,
  "notifications": {
    "current_page": 1,
    "last_page": 1,
    "data": [{
      "id": 481,
      "type": "empty_legs.booking.confirmed",
      "title": "Reservación Empty Leg confirmada",
      "message": "Tu reservación Empty Leg está confirmada.",
      "data": {
        "domain": "empty_legs",
        "event_uuid": "d5df7e3f-9cd0-4b01-96ca-b0a8d51c29d0",
        "booking_id": 155,
        "destination": "client.empty_leg_booking"
      },
      "read_at": null,
      "created_at": "2026-12-12T18:35:00.000000Z"
    }]
  }
}
```

La aceptación consume el endpoint anterior con `/accept`; respuesta contractual: `{"success":true,"proposal":{"uuid":"…","booking_id":155,"status":"accepted"},"operation_changed":false}`. La app ignora el payload como confirmación de itinerario y solicita nuevamente el detalle.

La página de propuesta contiene `proposals` como paginador. Cada propuesta incluye `uuid`, `booking_id`, `original_departure_at`, `original_arrival_at`, `proposed_departure_at`, `proposed_arrival_at`, `reason`, `status`, `created_at` y `decided_at`. Los POST de decisión no incluyen body. Laravel documenta que aceptar solo registra consentimiento (`operation_changed:false`); Flutter conserva el itinerario original y actualiza detalle/propuestas desde API.

## Seguridad, sesión y navegación

- Solo se muestra el centro en el flujo autenticado; las rutas API mantienen autenticación y ownership de Laravel.
- El payload push nunca autoriza datos. Destino externo arbitrario no se interpreta como URI. IDs ausentes/inválidos fallan cerrados.
- El cambio de usuario elimina estado de notificaciones y sus respuestas tardías quedan invalidadas por epoch. El provider se registra en `SessionCleanupRegistry`.
- Taps foreground/background/cold-start abren booking solo con sesión cliente; si Auth está bootstrap, se conserva el payload únicamente en memoria y se procesa al terminar.
- El saldo/estado financiero se representa desde el detalle ya existente, no desde notificaciones. No se ejecuta operación financiera automáticamente.
- Se solicita permiso push solo desde acción contextual en el centro. El rechazo no bloquea notificaciones internas. No se registra token en backend hasta que FCM reporte `authorized` o `provisional`.
- El cierre de sesión reutiliza la revocación de dispositivo existente. No se borra token Firebase compartido.

## FCM y plataformas

Dependencias instaladas existentes: `firebase_core`, `firebase_messaging`, `flutter_local_notifications`, `app_links`, `flutter_secure_storage`. Se conserva un único inicializador/listeners en `PushNotificationsService`; la presentación nativa iOS foreground está desactivada para evitar duplicación con local notifications.

La inspección local no encontró `android/app/google-services.json`, `ios/Runner/GoogleService-Info.plist`, entitlements con `aps-environment` ni configuración APNs de pruebas. Por ello no se pudo verificar entrega FCM real ni permisos/APNs en un proyecto autorizado. No se agregaron credenciales ni archivos ficticios. Android conserva `POST_NOTIFICATIONS` y canal existente; iOS conserva AppDelegate/URL schemes preexistentes. Se mantienen builds iOS Simulator y Android Debug exitosos, pero esto no equivale a entrega real push.

El esquema de deep link de pago `redsky://cliente/empty-leg-payment` permanece sin cambios. Para desarrollo local configure una URL local explícita, sin fallback a Render; Android Emulator suele alcanzar el host por `10.0.2.2`, iOS Simulator por `127.0.0.1`. Producción exige HTTPS.

## Seguimiento y límites del contrato

Las notificaciones de apartados, vencimientos, recordatorios financieros, cancelaciones, pago verificado, devolución y vuelo completado se muestran con título/mensaje del servidor; eventos futuros usan presentación genérica segura. Al abrir booking/payment/refund/proposal, se actualiza el detalle autorizado por Laravel.

El contrato 7A no expone endpoint de lectura del registro de finalización operativa para el cliente ni un timeline histórico consolidado. La app no inventa hitos ni marca un vuelo completado por fecha: muestra únicamente estados existentes del booking/notificaciones. Aceptar una propuesta no cambia la operación. Rechazar no cancela ni inicia devolución. El backend autoriza y valida ambas decisiones.

El gateway de dispositivos existente se reutilizó: `POST /auth/devices`, renovación `PUT /auth/devices/{deviceUuid}` y revocación `DELETE /auth/devices/{deviceUuid}`. Los tokens no se imprimen y FCM HTTP v1/credenciales privadas siguen siendo exclusivamente del backend.

## Pruebas y verificación

Pruebas nuevas mockeadas (`test/empty_legs/empty_leg_notifications_7b_test.dart`): dominio/destinos allowlisted, lista y paginación, contador, ruta POST read, timestamps UTC/invalidación de fecha, y contrato exacto anidado para aceptación sin body inventado. No prueban entrega FCM real.

También pasan las suites existentes `empty_leg_booking_test.dart` y `empty_leg_payment_test.dart`. Suite completa después del cambio: 318 aprobadas, 1 omitida, 9 fallidas. La línea base disponible registró 9 fallidas, pero no conserva aquí la lista nominal completa, así que queda confirmada la igualdad de cantidad, no una equivalencia exacta de casos. Los fallos actuales son catálogo Empty Legs preexistente, vistas/seguimiento/brief/cotización/resultados, evidencia de tripulación y mapa. No quedan fallos de las pruebas nuevas; se corrigió una incompatibilidad del icono en pruebas que montan el widget sin provider (provider opcional).

`flutter analyze --no-pub`: conserva únicamente dos warnings preexistentes en `lib/core/app_theme.dart` (import Cupertino sin uso y `CupertinoPageTransitionsBuilder` inexistente en el import); no reporta errores ni infos en los archivos de esta fase. Builds verificados: iOS Simulator `--no-codesign` y Android APK Debug.

No se ejecutó integración HTTP local: no se dispuso de un usuario cliente ficticio autorizado y un conjunto coordinado de booking/propuesta/notificación para este flujo; se evitó crear datos o tocar la base. Por la misma razón no se generó una captura de una sesión Empty Legs autenticada; no se sustituyó el estado real por datos demo. Tampoco se ejecutó petición a Render, migración, Stripe, envío de correo/push real ni modificación de datos.

## Archivos de esta fase

Nuevos: `lib/models/empty_legs/empty_leg_notification.dart`, `lib/models/empty_legs/empty_leg_reschedule_proposal.dart`, `lib/services/servicio_notificaciones_empty_legs.dart`, `lib/providers/proveedor_notificaciones_empty_legs.dart`, `lib/screens/cliente/empty_legs/pantalla_notificaciones_empty_legs.dart`, `test/empty_legs/empty_leg_notifications_7b_test.dart`.

Modificados: `lib/services/servicio_notificaciones.dart`, `lib/services/servicio_reservas_empty_legs.dart`, `lib/providers/proveedor_reservas_empty_legs.dart`, `lib/main.dart`, `lib/screens/cliente/empty_legs/pantalla_reservas_empty_legs.dart`, `lib/screens/cliente/widgets/lista_vuelos_cliente.dart`.

Las rutas, políticas de credenciales y trabajo backend faltantes para Fase 7C quedan fuera del alcance. Antes de verificar push real se requiere configuración de un proyecto Firebase/APNs de pruebas y dispositivos autorizados. Antes de integrar HTTP se requiere fixture de prueba seguro. No se avanza a Fase 7C en este cambio.
