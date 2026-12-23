# Flutter Debug DEMO y Release comercial

## Estado de configuración

Cuando Flutter Debug no recibe `API_BASE_URL` ni `DEMO_API_BASE_URL`, utiliza el API de producción configurado en `AppEnvironment.productionApiBaseUrl`. Para apuntar temporalmente a otro backend de desarrollo, se puede pasar `API_BASE_URL` o `DEMO_API_BASE_URL` mediante `--dart-define`.

## Resolución central

- Debug usa la URL DEMO central, sin parámetros por ejecución.
- `API_BASE_URL` puede reemplazarla temporalmente en Debug; `DEMO_API_BASE_URL` también se conserva como override de desarrollo.
- Release ignora ambos overrides y usa exclusivamente `https://uber-aviones.onrender.com/api/v1`.
- Debug muestra la marca `DEMO`; Release no la muestra.
- Token de autenticación, diarios de pagos/reservaciones y caché local se separan por URL de API. La URL comercial predeterminada conserva sus nombres de almacenamiento anteriores.
- Laravel sigue entregando el modo Stripe, llave publicable, disponibilidad, acciones e importes. Flutter no contiene secretos Stripe ni habilita acciones financieras por cuenta propia.

No configurar un host hasta que Laravel/infraestructura confirme autorización, aislamiento de PostgreSQL DEMO, webhook Stripe TEST y disponibilidad de pagos DEMO autónomos.
