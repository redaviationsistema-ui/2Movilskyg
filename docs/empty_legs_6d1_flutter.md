# Fase 6D.1 — recuperación financiera Empty Legs en Flutter

## Recuperación autorizada

`EmptyLegPaymentService.recover` envía `POST /client/empty-leg-bookings/{booking}/payments/{payment}/recover` sin body. `ApiClient.postWithoutBody` conserva el comportamiento de los otros POST y permite cumplir ese contrato explícitamente.

El botón **Recuperar intento de pago** se muestra solo si Laravel reporta un intento activo `requires_action`, la clave idempotente local no está disponible y el feature flag de pagos está activo. Al activarse por el cliente, el provider comprueba el host/ambiente y clave publicable de prueba, consulta la reservación, refresca disponibilidad, vuelve a consultar el intento y solicita recuperar el mismo ID. Si estado, ID, reserva o autorización no coinciden, no abre PaymentSheet ni crea otro intento.

El client secret se mantiene en una variable local del flujo y solo se pasa a PaymentSheet. Después se consulta/reconcilia con Laravel; un resultado exitoso de PaymentSheet por sí solo no confirma la reservación. Se conserva el journal por cuenta, reserva y propósito para los flujos de creación existentes. El flujo de recuperación no escribe ni cambia la clave original.

## Seguridad y límites

- El flag `EMPTY_LEG_PAYMENTS_ENABLED` sigue deshabilitado por defecto.
- El runtime rechaza producción, claves que no sean `pk_test_` y el host de Render.
- La API Laravel determina titularidad, ventana de pago y validez del PaymentIntent.
- No se guarda client secret en almacenamiento seguro, logs ni journal.
- No se cambió la integración Charter.
- El `Cache-Control: no-store, private` corresponde a la respuesta del backend; Flutter no puede comprobarlo mediante el cliente HTTP actual. El contrato y la configuración de respuesta de Laravel siguen siendo autoridad.

## Verificación

Las pruebas dirigidas usan una API/gateway simulados y cubren el endpoint sin body, recuperación del mismo ID sin clave local, no creación de otro intento, PaymentSheet simulado y confirmación consultada al backend. No equivalen a una integración HTTP real con PostgreSQL ni a una sesión Stripe Test Mode. La integración local se detuvo al verificar que el `.env` Laravel apunta a `APP_ENV=production` y PostgreSQL de Render; no se inició Laravel, no se hicieron llamadas HTTP y no se ejecutó Artisan. No se usó Render ni Stripe Live.
