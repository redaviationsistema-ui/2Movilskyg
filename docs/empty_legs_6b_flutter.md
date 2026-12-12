# Empty Legs 6B Flutter — pagos móviles

## Ambiente local

La integración de pagos en Flutter está deshabilitada por defecto. Para habilitar solo un build de desarrollo contra Laravel local, usar valores locales propios:

```bash
flutter run \
  --dart-define=APP_ENV=development \
  --dart-define=API_BASE_URL=http://127.0.0.1:8000/api/v1 \
  --dart-define=ALLOW_HTTP_API=true \
  --dart-define=EMPTY_LEG_PAYMENTS_ENABLED=true \
  --dart-define=STRIPE_PUBLISHABLE_KEY=pk_test_<clave_publicable_autorizada>
```

Android Emulator puede requerir `10.0.2.2` en `API_BASE_URL`; iOS Simulator normalmente llega al backend del host por `127.0.0.1`. Para dispositivos físicos se requiere una dirección local accesible desde el dispositivo. No configurar `API_BASE_URL` hacia Render para estas pruebas. La app rechaza la compilación de pagos si `APP_ENV=production`, si la clave publicable no es `pk_test_`, si la función está deshabilitada o si el host es `uber-aviones.onrender.com`. La clave publicable es visible por diseño; jamás proporcionar una clave `sk_` o `rk_` a Flutter.

El entorno inspeccionado tenía las banderas Laravel apagadas y una clave Stripe live. Por ello no se llamó a Render ni a Stripe desde esta implementación. Para habilitar pruebas manuales reales se requiere un entorno Laravel local aislado con pagos habilitados solo allí, clave secreta Test Mode en el backend local y la clave publicable Test Mode correspondiente en Flutter.

## Flujo

1. El cliente abre pagos desde el detalle de su apartado y Flutter consulta disponibilidad e historial en Laravel.
2. Flutter presenta únicamente `actions` autorizadas por Laravel; no envía importes ni moneda.
3. Antes de crear/reanudar PaymentIntent guarda una clave estable en `flutter_secure_storage`, asociada a cuenta, booking y propósito. El `client_secret` solo vive en memoria para inicializar PaymentSheet.
4. PaymentSheet utiliza `flutter_stripe ^13.0.0`, sin Apple Pay, Google Pay ni métodos diferidos. El esquema de retorno `redsky://cliente/empty-leg-payment` está registrado en iOS y Android.
5. Al cerrar PaymentSheet, incluso si el cliente lo cancela, Flutter consulta y concilia el intento. Solo se presenta confirmación de vuelo cuando el detalle de Laravel indica `confirmed`.
6. Al volver a abrir la reservación se consultan disponibilidad, pagos y el intento activo. Si la clave local existe, se repite la misma solicitud idempotente para recuperar el secreto temporal; nunca se crea automáticamente otra clave por un timeout.
7. Si el intento activo existe en backend pero se perdió su clave local, el backend actual no ofrece otro endpoint que devuelva su `client_secret`; Flutter bloquea otro cobro y muestra estado pendiente. Requiere soporte/revisión, no un PaymentIntent adicional.

## Límites del backend que Flutter respeta

- No hay endpoint distinto para leer un `client_secret`; `GET payments/{payment}` no lo devuelve. Solo el replay autorizado de `POST payment-intents` con la Idempotency-Key original puede recuperar el intento.
- `active_attempt` no contiene la clave de idempotencia. La persistencia segura local es necesaria para reanudar PaymentSheet después de perder la respuesta.
- `payment-availability` no contiene porcentaje ni saldo contractual desglosado, pero el detalle de reserva sí incluye `deposit_percent`, `deposit_minor`, `balance_minor` y el objeto `financial`.
- No hay campo de estado de conciliación independiente en el recurso de pago. La UI presenta el estado del intento y el estado financiero de la reserva que devuelve Laravel.
- La implementación Laravel existente crea PaymentIntents con `payment_method_types: ['card']`, aunque la recomendación actual de Stripe para gestionar métodos dinámicamente es no enviar ese parámetro. Flutter no altera ese contrato porque esta fase prohíbe modificar backend; antes de ampliar métodos debe revisarse esa decisión en una fase backend.

## Pruebas

La suite usa una pasarela simulada. No valida llamadas de red a Stripe ni confirma compatibilidad de Test Mode contra cuenta real. Las compilaciones iOS/Android no prueban pagos reales.
