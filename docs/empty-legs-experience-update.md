# Empty Legs: experiencia móvil y estado de reservación

## Alcance de esta entrega

Cambios Flutter para separar la disponibilidad pública de las reservaciones del cliente autenticado, y reorganizar rutas, horarios y cierres. No se modificaron Laravel, Vue, Stripe, contratos API, iOS, configuración TEST/LIVE ni reglas comerciales.

## Diagnóstico

El catálogo móvil mostraba el estado comercial del vuelo a partir del inventario publicado. Con `available_seats = 0`, el vuelo aparecía agotado sin consultar primero si el cliente ya tenía una reservación asociada. El detalle de una reservación propia y sus acciones autorizadas sí existen en las APIs y proveedores Flutter actuales.

Se reutilizan `GET /api/v1/client/empty-leg-bookings?page=N` y los endpoints de detalle y disponibilidad de pago existentes. Las reservaciones se correlacionan por el identificador anidado del Empty Leg. Se conservan todas las coincidencias; no se elige una arbitrariamente. El catálogo espera a completar el historial paginado antes de ofrecer una nueva reserva. Si la consulta falla, no concluye que no haya reservación.

Los botones para pagar siguen sujetos a las acciones confirmadas por Laravel. La pantalla de pago continúa consultando autorización y estado desde el backend; esta entrega no cambia importes, inventario, idempotencia ni confirmación de pagos.

## Rediseño “Mi viaje”

La pantalla de detalle usa ahora el título **Mi viaje** y muestra primero el estado, luego el itinerario tipo pase de abordar, folio copiable, resumen financiero único y navegación compacta. El contador solo aparece para apartados temporales. El resumen usa importes de la reservación y disponibilidad financiera fresca; la acción de pago solo se muestra cuando el endpoint Laravel devuelve una acción disponible. Los estados en verificación y revisión no invitan a duplicar el pago.

Pasajeros, pagos, historial y documentos se abren en sus pantallas existentes o independientes. Se incorporó una pantalla independiente de movimientos con devoluciones, y la pantalla de pago enlaza a ella en vez de repetir el historial completo. La ayuda abre el Concierge existente. Las pantallas mantienen la cuenta autenticada como condición de navegación.

## Cambios

- `EmptyLegBookingProvider` completa la carga paginada del historial y agrega/actualiza una reservación recién consultada en su historial local.
- El catálogo diferencia reservación propia, consulta en curso y disponibilidad general. Cuando encuentra una o más reservaciones, muestra sus estados y resumen financiero en vez de sustituirlos por “Agotado”.
- El resumen utiliza importe total, pagado, saldo, expiración y estado ya presentes en los recursos de reservación. Permite abrir cada reservación para consultar pasajeros, pagos, contrato y otras acciones autorizadas.
- Se añadió `EmptyLegFlightSchedule`, compartido entre catálogo y detalle. Presenta fecha local, horas de 24 h, zona local por aeropuerto y duración del backend; compara días locales y no usa la zona del dispositivo.
- El formateador usa zonas IANA, contempla cambios de horario estacional, zonas desconocidas, datos ausentes y duraciones superiores a 24 h.
- Se añadió `EmptyLegDeadlineSummary` para distinguir visualmente el cierre general de nuevas reservaciones.
- Las aeronaves conservan el placeholder aeronáutico existente porque el modelo Flutter/API inspeccionado no proporciona una fotografía autorizada.
- La pantalla de pasajeros incluye resumen de ruta, edición permitida por Laravel y conserva los nombres ya guardados al volver a abrirla.

## Archivos modificados

- `lib/providers/proveedor_reservas_empty_legs.dart`
- `lib/screens/cliente/empty_legs/empty_leg_components.dart`
- `lib/screens/cliente/empty_legs/empty_leg_format.dart`
- `lib/screens/cliente/empty_legs/pantalla_empty_legs.dart`
- `lib/screens/cliente/empty_legs/pantalla_reservas_empty_legs.dart`
- `test/empty_legs/empty_legs_test.dart`

## Validación

- `flutter analyze`: sin errores nuevos; permanecen dos avisos preexistentes en `lib/core/app_theme.dart` relacionados con `CupertinoPageTransitionsBuilder` y el import Cupertino.
- `flutter test`: 367 aprobadas y 1 omitida en la corrida completa final.
- Suite enfocada Empty Legs: 50 aprobadas después de agregar cobertura de IANA/DST, día local, duración extendida y carga completa del historial.
- `git diff --check`: correcto.
- Simulador: disponible iPhone 17 Pro. La comprobación visual en iPhone 17 Pro sigue pendiente. El intento anterior de captura no mostró Flutter; una compilación de integración posterior se quedó en `xcodebuild` y se canceló antes de iniciar los recorridos locales. No se conserva una imagen inválida como evidencia.

## Pendientes de validación

- Ejecutar el recorrido con un backend local aislado y cuentas de prueba para demostrar en pantalla la reserva propia con inventario agotado, varios bookings, expiración, anticipo, saldo, pago completo, procesamiento, rechazo, cancelación y devolución.
- Validar estados financieros y acciones en una sesión API real sin realizar cobros, usando los escenarios de TEST que autorice el backend.
- Capturar catálogo, detalle y reservación en iPhone 17 Pro con datos de fixture controlados; validar además Android, tamaños pequeños y texto ampliado.
- Revisar la presentación de fabricante/categoría/capacidad una vez que se confirme qué campos técnicos publica Laravel. No se inventan datos ni fotos.

La verificación funcional actual no demuestra por sí sola la experiencia visual completa ni reemplaza pruebas de extremo a extremo. No se realizaron cambios en repositorios Laravel o Vue.
