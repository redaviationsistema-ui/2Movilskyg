part of 'pantalla_empty_legs.dart';

String _rescheduleStatusLabel(EmptyLegRescheduleStatus status) =>
    switch (status) {
      EmptyLegRescheduleStatus.proposed => 'Pendiente',
      EmptyLegRescheduleStatus.accepted => 'Aceptado',
      EmptyLegRescheduleStatus.rejected => 'Rechazado',
      EmptyLegRescheduleStatus.unknown => 'Estado actualizado',
    };

Future<void> _openBooking(
  BuildContext context,
  int id, {
  bool capturePassengers = false,
}) {
  final account = _clientId(context.read<AuthProvider>());
  if (account == null) return Future.value();
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      settings: const RouteSettings(
        name: '/cliente/empty-legs/reserva-detalle',
      ),
      builder:
          (_) => _BookingScreen(
            id: id,
            account: account,
            capturePassengers: capturePassengers,
          ),
    ),
  );
}

Future<void> openEmptyLegBooking(BuildContext context, int id) =>
    _openBooking(context, id);

class _BookingOffer extends StatefulWidget {
  const _BookingOffer({required this.leg});
  final EmptyLeg leg;

  @override
  State<_BookingOffer> createState() => _BookingOfferState();
}

class _BookingOfferState extends State<_BookingOffer> {
  int _quantity = 1;
  bool _checking = false;
  String? _localError;
  DateTime _now = DateTime.now().toUtc();
  Timer? _deadlineTimer;

  @override
  void initState() {
    super.initState();
    _scheduleDeadlineUpdate();
  }

  @override
  void didUpdateWidget(covariant _BookingOffer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.leg.publication?.deadline !=
        widget.leg.publication?.deadline) {
      _scheduleDeadlineUpdate();
    }
  }

  void _scheduleDeadlineUpdate() {
    _deadlineTimer?.cancel();
    _now = DateTime.now().toUtc();
    final deadline = widget.leg.publication?.deadline;
    if (deadline == null || !deadline.isAfter(_now)) return;
    _deadlineTimer = Timer(
      deadline.difference(_now) + const Duration(milliseconds: 10),
      () {
        if (mounted) setState(() => _now = DateTime.now().toUtc());
      },
    );
  }

  @override
  void dispose() {
    _deadlineTimer?.cancel();
    super.dispose();
  }

  Future<void> _reserve(EmptyLegBookingProvider bookings) async {
    if (_checking || bookings.writing) return;
    final account = _clientId(context.read<AuthProvider>());
    if (account == null) return;
    final catalog = context.read<EmptyLegProvider>();
    final id = widget.leg.id;
    final selected = _quantity;
    final retry = bookings.pending?.legId == id;
    setState(() {
      _checking = true;
      _localError = null;
    });
    try {
      if (!retry) {
        bookings.clearCreateFeedback();
        await catalog.loadDetail(id, keepPrevious: true);
        if (!mounted || account != _clientId(context.read<AuthProvider>())) {
          return;
        }
        final freshPublication = catalog.detail?.publication;
        final inventory = freshPublication?.inventory;
        final available = inventory?.available ?? 0;
        if (catalog.detailError != null ||
            freshPublication?.canBookAt(DateTime.now().toUtc()) != true ||
            selected > available) {
          setState(() {
            if (available > 0 && selected > available) _quantity = available;
            _localError =
                catalog.detailError ??
                (available == 1 && selected > available
                    ? 'Ahora solo queda 1 lugar. Revisa la cantidad.'
                    : available > 1 && selected > available
                    ? 'Ahora quedan $available lugares. Revisa la cantidad.'
                    : 'Este vuelo no admite nuevos apartados.');
          });
          return;
        }
      }
      final result = await bookings.submit(
        legId: id,
        quantity: selected,
        available: catalog.detail?.publication?.inventory.available,
      );
      if (!mounted || account != _clientId(context.read<AuthProvider>())) {
        return;
      }
      if (result != null) {
        await _openBooking(context, result.id, capturePassengers: true);
        if (mounted && account == _clientId(context.read<AuthProvider>())) {
          await catalog.loadDetail(id, keepPrevious: true);
        }
      } else if (bookings.pending == null) {
        final count = bookings.conflictInventory?.available;
        if (count != null && count > 0 && count < _quantity) {
          setState(() => _quantity = count);
        }
        await catalog.loadDetail(id, keepPrevious: true);
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bookings = context.watch<EmptyLegBookingProvider?>();
    final publication = widget.leg.publication;
    final inventory = publication?.inventory;
    if (bookings == null) {
      return const SizedBox.shrink();
    }
    final ownBookings = bookings.history
        .where((booking) => booking.leg?.id == widget.leg.id)
        .toList(growable: false);
    if (ownBookings.isNotEmpty) {
      return EmptyLegPanel(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Ya tienes reservación para este vuelo', style: _title),
            const SizedBox(height: 6),
            const Text(
              'Consulta tu apartado para revisar pagos, pasajeros y el estado del viaje.',
            ),
            for (final booking in ownBookings) ...[
              _OwnBookingSummary(booking: booking),
              if (booking != ownBookings.last) const Divider(height: 20),
            ],
          ],
        ),
      );
    }
    if (!bookings.historyFullyLoaded) {
      return EmptyLegPanel(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Revisando tus reservaciones', style: _title),
            const SizedBox(height: 6),
            Text(
              bookings.historyError == null
                  ? 'Confirmaremos si ya tienes un apartado antes de reservar.'
                  : 'No pudimos consultar tus reservaciones. Actualiza para continuar.',
            ),
            if (bookings.historyError != null)
              TextButton.icon(
                onPressed:
                    bookings.loadingHistory ? null : bookings.loadAllHistory,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Actualizar reservaciones'),
              )
            else
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: LinearProgressIndicator(),
              ),
          ],
        ),
      );
    }
    if (inventory == null || inventory.available == null) {
      return EmptyLegPanel(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Row(
          children: [
            const Expanded(child: Text('Apartar lugares', style: _title)),
            const EmptyLegStatusBadge(label: 'Disponibilidad no confirmada'),
          ],
        ),
      );
    }
    final capacity = inventory.available!.clamp(0, 32767);
    final canBook = publication!.canBookAt(_now);
    final pending = bookings.pending;
    final recovery = pending?.legId == widget.leg.id;
    final busy = bookings.writing || bookings.restoring || _checking;
    final count = capacity == 0 ? 1 : _quantity.clamp(1, capacity);
    final unit = publication.priceMinor;
    final total = unit == null ? null : BigInt.from(unit) * BigInt.from(count);
    final percent = publication.depositPercent ?? 0;
    final deposit =
        total == null
            ? null
            : (total * BigInt.from(percent) + BigInt.from(50)) ~/
                BigInt.from(100);

    return EmptyLegPanel(
      padding: const EdgeInsets.fromLTRB(14, 9, 14, 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 7,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Reserva tu lugar', style: _title),
              EmptyLegStatusBadge(
                label: publication.availabilityLabel(
                  availableSeats: capacity,
                  now: _now,
                ),
                positive:
                    publication.availabilityStatus == 'sold_out'
                        ? false
                        : canBook
                        ? true
                        : null,
              ),
            ],
          ),
          if (canBook && capacity > 0 && pending == null) ...[
            const SizedBox(height: 9),
            Row(
              children: [
                Text(
                  'Pasajeros',
                  style: TextStyle(color: context.clientPalette.textSecondary),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Quitar lugar',
                  onPressed:
                      busy || count <= 1
                          ? null
                          : () => setState(() => _quantity = count - 1),
                  icon: const Icon(Icons.remove_rounded),
                  visualDensity: VisualDensity.compact,
                  style: IconButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    foregroundColor: context.clientPalette.accent,
                    backgroundColor: context.clientPalette.surfaceSoft,
                    disabledForegroundColor: context.clientPalette.accent
                        .withValues(alpha: .35),
                    disabledBackgroundColor: context.clientPalette.surfaceSoft
                        .withValues(alpha: .45),
                    side: BorderSide(
                      color: context.clientPalette.accent.withValues(
                        alpha: .55,
                      ),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    '$count',
                    style: TextStyle(
                      color: context.clientPalette.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Agregar lugar',
                  onPressed:
                      busy || count >= capacity
                          ? null
                          : () => setState(() => _quantity = count + 1),
                  icon: const Icon(Icons.add_rounded),
                  visualDensity: VisualDensity.compact,
                  style: IconButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    foregroundColor: context.clientPalette.textOnAccent,
                    backgroundColor: context.clientPalette.accent,
                    disabledForegroundColor: context.clientPalette.textSecondary
                        .withValues(alpha: .55),
                    disabledBackgroundColor: context.clientPalette.surfaceSoft,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Row(
              children: [
                Expanded(
                  child: _Fact(
                    'Total del viaje',
                    emptyLegMoney(
                      total?.isValidInt == true ? total!.toInt() : null,
                      publication.currency,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: _Fact(
                    'Anticipo para reservar',
                    emptyLegMoney(
                      deposit?.isValidInt == true ? deposit!.toInt() : null,
                      publication.currency,
                    ),
                    valueColor: context.clientPalette.accent,
                  ),
                ),
              ],
            ),
          ],
          if (_localError ?? bookings.createError case final String message)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Semantics(liveRegion: true, child: Text(message)),
            ),
          const SizedBox(height: 8),
          if (pending != null && (!recovery || bookings.keyConflict))
            TextButton(
              onPressed: () => openEmptyLegBookings(context),
              child: const Text('Recuperar en Mis apartados'),
            )
          else
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  backgroundColor: context.clientPalette.accent,
                  foregroundColor: context.clientPalette.textOnAccent,
                  disabledBackgroundColor: context.clientPalette.surfaceSoft,
                  disabledForegroundColor: context.clientPalette.textSecondary
                      .withValues(alpha: .55),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  overlayColor: context.clientPalette.textOnAccent.withValues(
                    alpha: .12,
                  ),
                ),
                onPressed:
                    busy ||
                            bookings.journalUnavailable ||
                            (!recovery && (!canBook || capacity < 1))
                        ? null
                        : () => _reserve(bookings),
                label: Text(
                  busy
                      ? 'Consultando…'
                      : recovery
                      ? 'Recuperar solicitud'
                      : count == 1
                      ? 'Apartar mi lugar'
                      : 'Apartar $count lugares',
                ),
                icon:
                    busy
                        ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                        : const Icon(Icons.lock_clock_rounded),
              ),
            ),
        ],
      ),
    );
  }
}

class _OwnBookingSummary extends StatefulWidget {
  const _OwnBookingSummary({super.key, required this.booking});
  final EmptyLegBooking booking;

  @override
  State<_OwnBookingSummary> createState() => _OwnBookingSummaryState();
}

class _OwnBookingSummaryState extends State<_OwnBookingSummary> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final booking = widget.booking;
    final leg = booking.leg;
    final financial = booking.financial;
    final total = booking.amounts.total;
    final paid = financial?.netPaidMinor ?? financial?.paidMinor ?? 0;
    final balance = financial?.outstandingMinor ?? booking.amounts.balance;
    final fullyPaid =
        const {'paid', 'settled'}.contains(financial?.status) || balance <= 0;
    final statusLabel = switch (booking.status) {
      EmptyLegBookingStatus.held when financial?.status == 'processing' =>
        'Pago en verificación',
      EmptyLegBookingStatus.held when paid > 0 => 'Anticipo pagado',
      EmptyLegBookingStatus.held => 'Apartado temporal',
      EmptyLegBookingStatus.confirmed when fullyPaid => 'Pago completo',
      EmptyLegBookingStatus.confirmed when paid > 0 =>
        'Anticipo pagado · saldo pendiente',
      EmptyLegBookingStatus.confirmed => 'Reservación confirmada',
      EmptyLegBookingStatus.expired => 'Apartado vencido',
      EmptyLegBookingStatus.cancelled => 'Reservación cancelada',
      EmptyLegBookingStatus.completed => 'Viaje finalizado',
      EmptyLegBookingStatus.unknown => 'Estado no disponible',
    };
    final departure = emptyLegLocalDateTime(
      leg?.departure,
      leg?.origin?.timezone,
    );
    final arrival = emptyLegLocalDateTime(
      leg?.arrival,
      leg?.destination?.timezone,
    );
    final shortDeparture =
        departure == null
            ? 'Fecha no disponible'
            : '${departure.day} ${_shortMonth(departure.month)}';
    final origin = leg?.origin?.city ?? leg?.origin?.name ?? 'Origen';
    final destination =
        leg?.destination?.city ?? leg?.destination?.name ?? 'Destino';
    final progress =
        total > 0 ? (paid / total).clamp(0.0, 1.0).toDouble() : 0.0;
    final paidPercent = (progress * 100).round();
    final palette = context.clientPalette;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _expanded = !_expanded),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Icon(
                          Icons.calendar_today_rounded,
                          size: 14,
                          color: palette.textSecondary,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            shortDeparture,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: EmptyLegStatusBadge(
                      label: statusLabel,
                      positive:
                          booking.status == EmptyLegBookingStatus.cancelled ||
                                  booking.status ==
                                      EmptyLegBookingStatus.expired
                              ? false
                              : booking.status == EmptyLegBookingStatus.held
                              ? null
                              : true,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      origin,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Icon(
                      Icons.flight_rounded,
                      color: palette.accent,
                      size: 18,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      destination,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _BookingCompactTime(
                      label: 'Salida',
                      time: departure,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 12, left: 4, right: 4),
                    child: Text(
                      emptyLegDuration(leg?.duration),
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    child: _BookingCompactTime(
                      label:
                          'Llegada${departure != null && arrival != null && !departure.isSameLocalDay(arrival) ? ' · +1 día' : ''}',
                      time: arrival,
                      alignEnd: true,
                    ),
                  ),
                ],
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 9),
                child: Divider(
                  height: 1,
                  color: EmptyLegDesignTokens.separator,
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          fullyPaid ? 'Total pagado' : 'Saldo pendiente',
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 11,
                          ),
                        ),
                        Text(
                          emptyLegPaymentAmount(
                            fullyPaid ? paid : balance,
                            booking.amounts.currency,
                          ),
                          style: TextStyle(
                            color:
                                fullyPaid
                                    ? EmptyLegDesignTokens.confirmation
                                    : palette.accent,
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '$paidPercent% pagado',
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 4,
                  backgroundColor: palette.surfaceSoft,
                  valueColor: AlwaysStoppedAnimation<Color>(palette.accent),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: Semantics(
                  button: true,
                  expanded: _expanded,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      foregroundColor: palette.accent,
                    ),
                    onPressed:
                        _expanded
                            ? () => openEmptyLegBooking(context, booking.id)
                            : () => setState(() => _expanded = true),
                    icon: Icon(
                      _expanded
                          ? Icons.arrow_forward_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      size: 20,
                    ),
                    label: Text(
                      _expanded ? 'Gestionar mi viaje' : 'Ver resumen',
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _shortMonth(int month) =>
    const [
      'ene',
      'feb',
      'mar',
      'abr',
      'may',
      'jun',
      'jul',
      'ago',
      'sep',
      'oct',
      'nov',
      'dic',
    ][month - 1];

class _BookingCompactTime extends StatelessWidget {
  const _BookingCompactTime({
    required this.label,
    required this.time,
    this.alignEnd = false,
  });

  final String label;
  final EmptyLegLocalDateTime? time;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment:
        alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: TextStyle(
          color: context.clientPalette.textSecondary,
          fontSize: 10,
        ),
      ),
      Text(
        time?.timeLabel ?? '—',
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
      ),
      Text(
        time?.zoneLabel ?? 'Zona no disponible',
        style: TextStyle(
          color: context.clientPalette.textSecondary,
          fontSize: 9,
        ),
      ),
    ],
  );
}

Future<void> openEmptyLegBookings(BuildContext context) async {
  final account = _clientId(context.read<AuthProvider>());
  if (account == null) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      settings: const RouteSettings(name: '/cliente/empty-legs/mis-reservas'),
      builder: (_) => _BookingHistoryScreen(account: account),
    ),
  );
}

class _BookingHistoryScreen extends StatefulWidget {
  const _BookingHistoryScreen({required this.account});
  final String account;

  @override
  State<_BookingHistoryScreen> createState() => _BookingHistoryScreenState();
}

class _BookingHistoryScreenState extends State<_BookingHistoryScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _clientId(context.read<AuthProvider>()) == widget.account) {
        unawaited(context.read<EmptyLegBookingProvider>().loadHistory());
      }
    });
  }

  Future<void> _open(int id) async {
    await _openBooking(context, id);
    if (mounted && _clientId(context.read<AuthProvider>()) == widget.account) {
      await context.read<EmptyLegBookingProvider>().loadHistory();
    }
  }

  Future<void> _recover(EmptyLegBookingProvider state) async {
    final result = await state.submit();
    if (mounted &&
        result != null &&
        _clientId(context.read<AuthProvider>()) == widget.account) {
      await _open(result.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<EmptyLegBookingProvider>();
    final valid =
        context.select<AuthProvider, String?>(_clientId) == widget.account;
    return _Shell(
      title: 'Mis reservaciones',
      action:
          valid
              ? IconButton(
                tooltip: 'Actualizar apartados',
                onPressed: state.loadHistory,
                icon: const Icon(Icons.refresh),
              )
              : null,
      child:
          !valid
              ? const Center(
                child: Text('Inicia sesión para consultar tus apartados.'),
              )
              : RefreshIndicator(
                onRefresh: state.loadHistory,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: [
                    const EmptyLegEyebrow('Tu cuenta · Empty Legs'),
                    const SizedBox(height: 8),
                    const Text(
                      'Mis reservaciones',
                      style: TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (state.pending != null)
                      _Panel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.sync_rounded),
                                SizedBox(width: 8),
                                Text('Solicitud pendiente', style: _title),
                              ],
                            ),
                            if (state.createError case final String message)
                              Text(message),
                            if (state.keyConflict)
                              TextButton(
                                onPressed:
                                    state.writing
                                        ? null
                                        : state.dismissKeyConflict,
                                child: const Text(
                                  'Cerrar solicitud en conflicto',
                                ),
                              )
                            else
                              FilledButton(
                                onPressed:
                                    state.writing || state.restoring
                                        ? null
                                        : () => _recover(state),
                                child: const Text('Recuperar solicitud'),
                              ),
                          ],
                        ),
                      ),
                    if (state.loadingHistory) const EmptyLegSkeleton(),
                    if (state.historyError case final String error)
                      _Message(text: error, onRetry: state.loadHistory),
                    if (!state.loadingHistory &&
                        state.historyError == null &&
                        state.history.isEmpty)
                      const _Message(
                        text: 'Todavía no tienes apartados de Empty Legs.',
                      ),
                    for (final entry in state.history)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _Panel(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: const EmptyLegEyebrow('Empty Leg'),
                                  ),
                                  EmptyLegStatusBadge(
                                    label: entry.status.label,
                                    positive:
                                        entry.status ==
                                            EmptyLegBookingStatus.held ||
                                        entry.status ==
                                            EmptyLegBookingStatus.confirmed ||
                                        entry.status ==
                                            EmptyLegBookingStatus.completed,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              EmptyLegRouteBanner(
                                compact: true,
                                originCode:
                                    entry.leg?.origin?.icao ??
                                    entry.leg?.origin?.iata ??
                                    '—',
                                originCity:
                                    entry.leg?.origin?.city ??
                                    entry.leg?.origin?.name ??
                                    'Ciudad no disponible',
                                destinationCode:
                                    entry.leg?.destination?.icao ??
                                    entry.leg?.destination?.iata ??
                                    '—',
                                destinationCity:
                                    entry.leg?.destination?.city ??
                                    entry.leg?.destination?.name ??
                                    'Ciudad no disponible',
                              ),
                              if (entry.folio != null) ...[
                                const SizedBox(height: 9),
                                Text(
                                  'Folio · ${entry.folio}',
                                  style: TextStyle(
                                    color: context.clientPalette.textSecondary,
                                  ),
                                ),
                              ],
                              Text(
                                emptyLegDate(
                                  entry.leg?.departure,
                                  entry.leg?.origin?.timezone,
                                ),
                              ),
                              Text(
                                '${entry.quantity} lugares · ${emptyLegMoney(entry.amounts.total, entry.amounts.currency)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              if (entry.status == EmptyLegBookingStatus.held)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: _InfoPill(
                                    icon: Icons.timer_outlined,
                                    label:
                                        'Vence · ${emptyLegDate(entry.expiresAt, entry.leg?.origin?.timezone)}',
                                  ),
                                ),
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  onPressed: () => _open(entry.id),
                                  icon: const Icon(Icons.open_in_new_rounded),
                                  label: const Text('Ver reservación'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (state.hasMore)
                      OutlinedButton(
                        onPressed:
                            state.loadingMore
                                ? null
                                : () => state.loadHistory(more: true),
                        child: Text(
                          state.loadingMore
                              ? 'Cargando…'
                              : 'Cargar más apartados',
                        ),
                      ),
                  ],
                ),
              ),
    );
  }
}

class _BookingScreen extends StatefulWidget {
  const _BookingScreen({
    required this.id,
    required this.account,
    required this.capturePassengers,
  });
  final int id;
  final String account;
  final bool capturePassengers;

  @override
  State<_BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends State<_BookingScreen>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _expiryCheck = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  bool get _valid =>
      mounted && _clientId(context.read<AuthProvider>()) == widget.account;

  Future<void> _init() async {
    if (!_valid) return;
    final state = context.read<EmptyLegBookingProvider>();
    final contracts = context.read<EmptyLegContractProvider>();
    final payments = context.read<EmptyLegPaymentProvider>();
    await state.refreshDetail(widget.id);
    if (_valid) {
      await payments.refresh(widget.id);
    }
    if (_valid && _contractRelevant(state.detail)) {
      await contracts.refresh(widget.id);
    }
    if (_valid &&
        widget.capturePassengers &&
        state.allows('replace_passengers', widget.id) &&
        state.detail!.passengers.isEmpty) {
      await _editPassengers(state.detail!);
    }
  }

  bool _contractRelevant(EmptyLegBooking? booking) =>
      booking?.id == widget.id &&
      (booking!.status == EmptyLegBookingStatus.confirmed ||
          booking.status == EmptyLegBookingStatus.completed);

  Future<void> _refreshAll() async {
    final bookings = context.read<EmptyLegBookingProvider>();
    final contracts = context.read<EmptyLegContractProvider>();
    final payments = context.read<EmptyLegPaymentProvider>();
    await bookings.refreshDetail(widget.id);
    if (_valid) {
      await payments.refresh(widget.id);
    }
    if (_valid && _contractRelevant(bookings.detail)) {
      await contracts.refresh(widget.id);
    }
  }

  void _tick() {
    if (!_valid) return;
    final state = context.read<EmptyLegBookingProvider>();
    if (state.detail?.id != widget.id ||
        state.detail?.status != EmptyLegBookingStatus.held) {
      return;
    }
    setState(() {});
    if (state.remaining == Duration.zero &&
        !_expiryCheck &&
        !state.writing &&
        !state.loadingDetail) {
      _expiryCheck = true;
      unawaited(state.refreshDetail(widget.id));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState status) {
    if (status == AppLifecycleState.resumed && _valid) {
      _expiryCheck = false;
      unawaited(_refreshAll());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _editPassengers(EmptyLegBooking booking) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        settings: const RouteSettings(name: '/cliente/empty-legs/pasajeros'),
        builder:
            (_) => _PassengersScreen(
              id: booking.id,
              quantity: booking.quantity,
              account: widget.account,
            ),
      ),
    );
  }

  Future<void> _cancel(EmptyLegBookingProvider provider) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder:
          (dialog) => AlertDialog(
            title: const Text('Cancelar apartado'),
            content: const Text(
              'Al cancelar este apartado, los lugares se liberarán y podrán ser reservados por otros clientes.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialog).pop(false),
                child: const Text('Conservar'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialog).pop(true),
                child: const Text('Confirmar cancelación'),
              ),
            ],
          ),
    );
    if (_valid && confirm == true) await provider.cancel(widget.id);
  }

  @override
  Widget build(BuildContext context) {
    final valid =
        context.select<AuthProvider, String?>(_clientId) == widget.account;
    final state = context.watch<EmptyLegBookingProvider>();
    final paymentState = context.watch<EmptyLegPaymentProvider>();
    final contractProvider = context.watch<EmptyLegContractProvider>();
    final booking = state.detail?.id == widget.id ? state.detail : null;
    final availability =
        paymentState.availabilityFresh &&
                paymentState.availability?.bookingId == widget.id
            ? paymentState.availability
            : null;
    final canPay =
        availability != null &&
        ((availability.paymentsAvailable && availability.actions.isNotEmpty) ||
            availability.activeAttempt?.isActive == true) &&
        (booking?.status == EmptyLegBookingStatus.held ||
            booking?.status == EmptyLegBookingStatus.confirmed);
    return _Shell(
      title: 'Mi viaje',
      action:
          valid
              ? IconButton(
                tooltip: 'Actualizar viaje',
                onPressed:
                    state.writing || state.loadingDetail ? null : _refreshAll,
                icon: const Icon(Icons.refresh_rounded),
              )
              : null,
      child:
          !valid
              ? const Center(
                child: Text('Inicia sesión para consultar tu viaje.'),
              )
              : ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                children: [
                  if (state.loadingDetail || state.writing)
                    const LinearProgressIndicator(minHeight: 2),
                  if (state.detailError case final String error)
                    _Message(
                      text: error,
                      onRetry: () => state.refreshDetail(widget.id),
                    ),
                  if (state.mutationError case final String error)
                    _Message(text: error),
                  if (booking != null) ...[
                    _BookingStatusHeader(
                      booking: booking,
                      remaining: state.remaining,
                    ),
                    const SizedBox(height: 16),
                    _BookingBoardingPass(booking: booking),
                    const SizedBox(height: 14),
                    _TripProgressCard(
                      booking: booking,
                      availability: availability,
                      contract:
                          contractProvider.state?.bookingId == widget.id
                              ? contractProvider.state
                              : null,
                      contractLoading: contractProvider.loading,
                      paymentError: paymentState.errorMessage,
                      onRefresh: _refreshAll,
                      onPayments: () => _openPayments(booking),
                      onContract: () => _openDocuments(booking),
                      onHistory: _openPaymentHistory,
                    ),
                    if (booking.status == EmptyLegBookingStatus.held) ...[
                      const SizedBox(height: 12),
                      _TemporaryHoldNotice(remaining: state.remaining),
                    ],
                    if (canPay) ...[
                      const SizedBox(height: 18),
                      _BookingFinancialCard(
                        availability: availability,
                        onPayment: () => _openPayments(booking),
                      ),
                    ],
                    const SizedBox(height: 18),
                    _BookingMenu(
                      booking: booking,
                      onPassengers: () => _editPassengers(booking),
                      onPayments: () => _openPayments(booking),
                      onHistory: () => _openPaymentHistory(),
                      onDocuments: () => _openDocuments(booking),
                      onHelp: _openHelp,
                    ),
                    const SizedBox(height: 16),
                    _RescheduleProposals(
                      bookingId: widget.id,
                      departureZone: booking.leg?.origin?.timezone,
                      arrivalZone: booking.leg?.destination?.timezone,
                    ),
                    if (state.allows('cancel', widget.id)) ...[
                      const SizedBox(height: 12),
                      TextButton.icon(
                        onPressed: state.writing ? null : () => _cancel(state),
                        icon: const Icon(Icons.event_busy_outlined),
                        label: const Text('Cancelar reservación'),
                      ),
                    ],
                  ],
                ],
              ),
    );
  }

  Future<void> _openPayments(EmptyLegBooking booking) async {
    if (!_valid) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        settings: const RouteSettings(name: '/cliente/empty-legs/pago'),
        builder:
            (_) => EmptyLegPaymentScreen(
              bookingId: booking.id,
              account: widget.account,
            ),
      ),
    );
    if (_valid) await _refreshAll();
  }

  Future<void> _openDocuments(EmptyLegBooking booking) async {
    if (!_valid) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        settings: const RouteSettings(name: '/cliente/empty-legs/contrato'),
        builder:
            (_) => EmptyLegContractScreen(
              bookingId: booking.id,
              account: widget.account,
              booking: booking,
            ),
      ),
    );
    if (_valid) await _refreshAll();
  }

  Future<void> _openHelp() async {
    if (!_valid) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        settings: const RouteSettings(name: '/cliente/empty-legs/ayuda'),
        builder: (_) => const ClientConciergeScreen(),
      ),
    );
  }

  Future<void> _openPaymentHistory() async {
    if (!_valid) return;
    await openEmptyLegPaymentHistory(
      context,
      bookingId: widget.id,
      account: widget.account,
    );
  }
}

class _BookingStatusHeader extends StatelessWidget {
  const _BookingStatusHeader({required this.booking, required this.remaining});
  final EmptyLegBooking booking;
  final Duration remaining;

  @override
  Widget build(BuildContext context) {
    final financial = booking.financial?.status;
    final (label, icon, color) = switch (booking.status) {
      _
          when financial == 'processing' &&
              booking.status != EmptyLegBookingStatus.cancelled &&
              booking.status != EmptyLegBookingStatus.expired =>
        (
          'Pago en verificación',
          Icons.hourglass_top_rounded,
          EmptyLegDesignTokens.warning,
        ),
      EmptyLegBookingStatus.held => (
        'Apartado temporal',
        Icons.schedule_rounded,
        EmptyLegDesignTokens.warning,
      ),
      EmptyLegBookingStatus.confirmed when financial == 'paid' => (
        'Reservación confirmada',
        Icons.verified_rounded,
        EmptyLegDesignTokens.confirmation,
      ),
      EmptyLegBookingStatus.confirmed when financial == 'partially_paid' => (
        'Reservación confirmada',
        Icons.verified_rounded,
        EmptyLegDesignTokens.confirmation,
      ),
      EmptyLegBookingStatus.confirmed => (
        'Pendiente de pago',
        Icons.payments_outlined,
        EmptyLegDesignTokens.warning,
      ),
      EmptyLegBookingStatus.expired => (
        'Apartado vencido',
        Icons.timer_off_outlined,
        EmptyLegDesignTokens.error,
      ),
      EmptyLegBookingStatus.cancelled => (
        'Reservación cancelada',
        Icons.event_busy_outlined,
        EmptyLegDesignTokens.error,
      ),
      EmptyLegBookingStatus.completed => (
        'Viaje finalizado',
        Icons.check_circle_outline_rounded,
        EmptyLegDesignTokens.confirmation,
      ),
      EmptyLegBookingStatus.unknown => (
        'Estado actualizado',
        Icons.info_outline_rounded,
        EmptyLegDesignTokens.textSecondary,
      ),
    };
    return Row(
      children: [
        Icon(icon, color: color, size: 19),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (booking.status == EmptyLegBookingStatus.held)
          Text(
            _remainingLabel(remaining),
            style: const TextStyle(
              color: EmptyLegDesignTokens.textSecondary,
              fontSize: 13,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
      ],
    );
  }
}

class _BookingBoardingPass extends StatelessWidget {
  const _BookingBoardingPass({required this.booking});
  final EmptyLegBooking booking;

  @override
  Widget build(BuildContext context) {
    final leg = booking.leg;
    final origin = leg?.origin;
    final destination = leg?.destination;
    String code(EmptyLegAirport? airport) =>
        airport?.icao ?? airport?.iata ?? '—';
    String city(EmptyLegAirport? airport) =>
        airport?.city ?? airport?.name ?? 'Ciudad no disponible';
    return _Panel(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EmptyLegRouteBanner(
            originCode: code(origin),
            originCity: city(origin),
            destinationCode: code(destination),
            destinationCity: city(destination),
          ),
          const SizedBox(height: 16),
          EmptyLegFlightSchedule(
            departure: leg?.departure,
            arrival: leg?.arrival,
            originTimezone: origin?.timezone,
            destinationTimezone: destination?.timezone,
            duration: leg?.duration,
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 16,
            runSpacing: 8,
            children: [
              if (leg?.aircraft?.model case final String model)
                _BookingMeta(
                  icon: Icons.airplanemode_active_rounded,
                  label: model,
                ),
              _BookingMeta(
                icon: Icons.people_alt_outlined,
                label:
                    '${booking.quantity} ${booking.quantity == 1 ? 'pasajero' : 'pasajeros'}',
              ),
            ],
          ),
          if (booking.folio case final String folio
              when folio.trim().isNotEmpty) ...[
            const SizedBox(height: 13),
            const Divider(height: 1, color: EmptyLegDesignTokens.separator),
            const SizedBox(height: 6),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Folio de reservación',
                    style: TextStyle(
                      color: EmptyLegDesignTokens.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ),
                Flexible(
                  child: Text(
                    folio,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Copiar folio',
                  visualDensity: VisualDensity.compact,
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: folio));
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Folio copiado'),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.copy_rounded, size: 17),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _BookingMeta extends StatelessWidget {
  const _BookingMeta({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 15, color: EmptyLegDesignTokens.accent),
      const SizedBox(width: 6),
      Text(
        label,
        style: const TextStyle(
          color: EmptyLegDesignTokens.textSecondary,
          fontSize: 12,
        ),
      ),
    ],
  );
}

class _TemporaryHoldNotice extends StatelessWidget {
  const _TemporaryHoldNotice({required this.remaining});
  final Duration remaining;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: EmptyLegDesignTokens.warning.withValues(alpha: .08),
      border: Border.all(
        color: EmptyLegDesignTokens.warning.withValues(alpha: .24),
      ),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        const Icon(
          Icons.schedule_rounded,
          color: EmptyLegDesignTokens.warning,
          size: 19,
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            remaining == Duration.zero
                ? 'Estamos actualizando el estado de tu apartado.'
                : 'Tu lugar está reservado temporalmente. Completa el anticipo antes de que finalice el tiempo disponible.',
            style: const TextStyle(fontSize: 12, height: 1.35),
          ),
        ),
        if (remaining > Duration.zero) ...[
          const SizedBox(width: 8),
          Text(
            _remainingLabel(remaining),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ],
      ],
    ),
  );
}

class _TripProgressCard extends StatelessWidget {
  const _TripProgressCard({
    required this.booking,
    required this.availability,
    required this.contract,
    required this.contractLoading,
    required this.paymentError,
    required this.onRefresh,
    required this.onPayments,
    required this.onContract,
    required this.onHistory,
  });

  final EmptyLegBooking booking;
  final EmptyLegPaymentAvailability? availability;
  final EmptyLegContractState? contract;
  final bool contractLoading;
  final String? paymentError;
  final Future<void> Function() onRefresh;
  final VoidCallback onPayments, onContract, onHistory;

  @override
  Widget build(BuildContext context) {
    final value = availability;
    final total = value?.totalMinor ?? 0;
    final paid = value?.paidMinor ?? 0;
    final outstanding = value?.outstandingMinor ?? 0;
    final deposit = value?.depositMinor ?? booking.amounts.deposit;
    final depositDone = value != null && paid >= deposit && deposit > 0;
    final contractDone = contract?.signed == true;
    final settlementDone = value != null && outstanding == 0 && paid >= total;
    final paymentAction = _mainPaymentAction(value);
    final title = _nextStepTitle(value, paymentAction);
    final body = _nextStepBody(value, paymentAction);
    final onAction = _nextStepCallback(value, paymentAction);
    final actionLabel = _nextStepButton(value, paymentAction);

    return _Panel(
      borderColor: EmptyLegDesignTokens.accent.withValues(alpha: .72),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Estado de tu viaje',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _TripStage(
                  label: 'Apartado (${booking.amounts.depositPercent}%)',
                  done: depositDone,
                  current:
                      !depositDone &&
                      booking.status == EmptyLegBookingStatus.held,
                ),
              ),
              const _TripConnector(),
              Expanded(
                child: _TripStage(
                  label: 'Contrato',
                  done: contractDone,
                  current: depositDone && !contractDone,
                ),
              ),
              const _TripConnector(),
              Expanded(
                child: _TripStage(
                  label:
                      'Liquidación (${100 - booking.amounts.depositPercent}%)',
                  done: settlementDone,
                  current: contractDone && !settlementDone,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (value == null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    paymentError == null
                        ? 'Consultando importes y autorizaciones con Laravel…'
                        : 'No se pudo actualizar el estado financiero. Los pagos permanecen bloqueados.',
                    style: const TextStyle(fontSize: 12, height: 1.35),
                  ),
                ),
                IconButton(
                  tooltip: 'Actualizar estado',
                  onPressed: onRefresh,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            )
          else ...[
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                _TripAmount(
                  label: 'Total',
                  amount: total,
                  currency: value.currency,
                ),
                _TripAmount(
                  label: 'Pagado',
                  amount: paid,
                  currency: value.currency,
                ),
                _TripAmount(
                  label: 'Saldo',
                  amount: outstanding,
                  currency: value.currency,
                ),
                Text(
                  '${total > 0 ? ((paid * 100) / total).round() : 0}% pagado · ${value.financialStatus}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: EmptyLegDesignTokens.accent.withValues(alpha: .08),
                border: Border.all(
                  color: EmptyLegDesignTokens.accent.withValues(alpha: .55),
                ),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Siguiente paso',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    body,
                    style: const TextStyle(fontSize: 12, height: 1.35),
                  ),
                  if (actionLabel != null && onAction != null) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: onAction,
                        icon: Icon(
                          paymentAction == 'deposit' ||
                                  paymentAction == 'full' ||
                                  paymentAction == 'balance'
                              ? Icons.lock_outline_rounded
                              : Icons.arrow_forward_rounded,
                        ),
                        label: Text(actionLabel),
                        style: FilledButton.styleFrom(
                          backgroundColor: EmptyLegDesignTokens.accent,
                          foregroundColor: EmptyLegDesignTokens.background,
                        ),
                      ),
                    ),
                  ],
                  if (value.unavailableReasons.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Pago no disponible: ${value.unavailableReasons.join(', ')}',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  String? _mainPaymentAction(EmptyLegPaymentAvailability? value) {
    if (value == null || !value.paymentsAvailable || value.actions.isEmpty) {
      return null;
    }
    if (value.actions.containsKey('balance')) {
      return 'balance';
    }
    if (value.actions.containsKey('deposit')) {
      return 'deposit';
    }
    if (value.actions.containsKey('full')) {
      return 'full';
    }
    return null;
  }

  String _nextStepTitle(EmptyLegPaymentAvailability? value, String? action) {
    if (value == null) {
      return 'Estado pendiente de actualización';
    }
    if (value.refundedMinor > 0) {
      return 'Hay una devolución en proceso o registrada';
    }
    if (contract?.signatureStatus == 'declined') {
      return 'El contrato fue rechazado';
    }
    if (contract?.signatureStatus == 'sent' ||
        contract?.signatureStatus == 'in_progress') {
      return 'Firma en proceso';
    }
    if (contract?.signed == true && value.outstandingMinor > 0) {
      return 'Contrato firmado; falta liquidar';
    }
    if (contract?.signed == true && value.outstandingMinor == 0) {
      return 'Viaje pagado y contrato firmado';
    }
    if (contract?.actions.sign == true) {
      return 'Contrato disponible para firma';
    }
    if (value.termsRequiredBeforeDeposit) {
      return 'Acepta los términos de tu reservación';
    }
    if (action == 'deposit' || action == 'full') {
      return 'Completa el pago autorizado';
    }
    if (value.financialStatus == 'partially_paid' ||
        value.financialStatus == 'processing') {
      return 'Tu apartado está confirmado';
    }
    return contractLoading
        ? 'Consultando contrato…'
        : 'Estamos preparando tu viaje';
  }

  String _nextStepBody(EmptyLegPaymentAvailability? value, String? action) {
    if (value == null) {
      return 'Actualiza para consultar el estado confirmado por Laravel. No habilitaremos pagos sin esa respuesta.';
    }
    if (value.refundedMinor > 0) {
      return 'Consulta el historial para ver el estado de la devolución.';
    }
    if (contract?.signatureStatus == 'declined') {
      return 'Consulta el contrato y las opciones disponibles para continuar.';
    }
    if (contract?.signatureStatus == 'sent' ||
        contract?.signatureStatus == 'in_progress') {
      return 'Laravel confirmará el resultado cuando regreses del proveedor de firma.';
    }
    if (contract?.signed == true && value.outstandingMinor > 0) {
      return 'El saldo y la acción disponible se muestran según la autorización del servidor.';
    }
    if (contract?.signed == true && value.outstandingMinor == 0) {
      return 'Tu expediente ya puede consultarse en documentos.';
    }
    if (contract?.actions.sign == true) {
      return 'Revisa el documento y continúa con la firma segura autorizada.';
    }
    if (value.termsRequiredBeforeDeposit) {
      return 'Revisa las condiciones antes de continuar con el pago.';
    }
    if (action == 'deposit' || action == 'full') {
      return 'El importe de pago está autorizado por Laravel.';
    }
    if (value.financialStatus == 'partially_paid' ||
        value.financialStatus == 'processing') {
      return 'Tu apartado está confirmado. Estamos preparando la documentación contractual de tu viaje.';
    }
    return contract?.reasons.isNotEmpty == true
        ? contract!.reasons.join(', ')
        : 'Consulta el contrato para revisar el estado actualizado.';
  }

  String? _nextStepButton(EmptyLegPaymentAvailability? value, String? action) {
    if (value == null) {
      return null;
    }
    if (value.refundedMinor > 0) {
      return 'Consultar mi devolución';
    }
    if (contract?.signatureStatus == 'declined') {
      return 'Consultar mi contrato';
    }
    if (contract?.signatureStatus == 'sent' ||
        contract?.signatureStatus == 'in_progress') {
      return 'Consultar estado de firma';
    }
    if (contract?.signed == true && value.outstandingMinor > 0) {
      return action == 'balance' ? 'Pagar liquidación' : null;
    }
    if (contract?.signed == true && value.outstandingMinor == 0) {
      return 'Ver documentación del viaje';
    }
    if (contract?.actions.sign == true) {
      return 'Leer y firmar contrato';
    }
    if (value.termsRequiredBeforeDeposit) {
      return 'Revisar y aceptar términos';
    }
    if (action == 'deposit') {
      return 'Pagar apartado';
    }
    if (action == 'full') {
      return 'Pagar total';
    }
    if (value.financialStatus == 'partially_paid' ||
        value.financialStatus == 'processing') {
      return 'Consultar mi contrato';
    }
    if (contract?.actions.viewDocument == true) {
      return 'Consultar mi contrato';
    }
    return null;
  }

  VoidCallback? _nextStepCallback(
    EmptyLegPaymentAvailability? value,
    String? action,
  ) {
    if (value == null) {
      return null;
    }
    if (value.refundedMinor > 0) {
      return onHistory;
    }
    if (contract?.signatureStatus == 'declined' ||
        contract?.actions.sign == true ||
        contract?.actions.viewDocument == true ||
        value.financialStatus == 'partially_paid' ||
        value.financialStatus == 'processing' ||
        value.termsRequiredBeforeDeposit) {
      return onContract;
    }
    if (contract?.signed == true && value.outstandingMinor > 0) {
      return action == 'balance' ? onPayments : null;
    }
    if (contract?.signed == true && value.outstandingMinor == 0) {
      return onContract;
    }
    if (action == 'deposit' || action == 'full') {
      return onPayments;
    }
    return null;
  }
}

class _TripStage extends StatelessWidget {
  const _TripStage({
    required this.label,
    required this.done,
    required this.current,
  });
  final String label;
  final bool done, current;

  @override
  Widget build(BuildContext context) {
    final color =
        done
            ? EmptyLegDesignTokens.confirmation
            : current
            ? EmptyLegDesignTokens.accent
            : EmptyLegDesignTokens.textSecondary;
    return Column(
      children: [
        Icon(
          done
              ? Icons.check_circle_rounded
              : current
              ? Icons.radio_button_checked_rounded
              : Icons.lock_outline_rounded,
          color: color,
          size: 20,
        ),
        const SizedBox(height: 5),
        Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: color,
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _TripConnector extends StatelessWidget {
  const _TripConnector();
  @override
  Widget build(BuildContext context) => const SizedBox(
    width: 8,
    child: Divider(color: EmptyLegDesignTokens.textSecondary, thickness: 1),
  );
}

class _TripAmount extends StatelessWidget {
  const _TripAmount({
    required this.label,
    required this.amount,
    required this.currency,
  });
  final String label, currency;
  final int amount;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(
          fontSize: 10,
          color: EmptyLegDesignTokens.textSecondary,
        ),
      ),
      Text(
        emptyLegPaymentAmount(amount, currency),
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
      ),
    ],
  );
}

class _BookingFinancialCard extends StatelessWidget {
  const _BookingFinancialCard({
    required this.availability,
    required this.onPayment,
  });

  final EmptyLegPaymentAvailability? availability;
  final VoidCallback? onPayment;

  @override
  Widget build(BuildContext context) {
    final active = availability?.activeAttempt?.isActive == true;
    final action = _mainPaymentAction(availability);
    final label =
        active
            ? 'Consultar estado del pago'
            : switch (action) {
              'deposit' => 'Pagar anticipo',
              'balance' => 'Pagar saldo pendiente',
              'full' => 'Pagar total',
              _ => null,
            };
    if (label == null || onPayment == null) return const SizedBox.shrink();
    final amount =
        action == null ? null : availability?.actions[action]?.amountMinor;
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: FilledButton.icon(
        onPressed: onPayment,
        icon: Icon(active ? Icons.refresh_rounded : Icons.lock_outline_rounded),
        label: Text(
          amount == null
              ? label
              : '$label · ${emptyLegPaymentAmount(amount, availability!.currency)}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        style: FilledButton.styleFrom(
          backgroundColor: EmptyLegDesignTokens.accent,
          foregroundColor: EmptyLegDesignTokens.background,
          textStyle: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
    );
  }

  String? _mainPaymentAction(EmptyLegPaymentAvailability? value) {
    if (value == null || !value.paymentsAvailable || value.actions.isEmpty) {
      return null;
    }
    final financialStatus = value.financialStatus;
    if (financialStatus == 'partially_paid' &&
        value.actions.containsKey('balance')) {
      return 'balance';
    }
    if (value.actions.containsKey('deposit')) return 'deposit';
    if (value.actions.containsKey('full')) return 'full';
    if (value.actions.containsKey('balance')) return 'balance';
    return null;
  }
}

class _BookingMenu extends StatelessWidget {
  const _BookingMenu({
    required this.booking,
    required this.onPassengers,
    required this.onPayments,
    required this.onHistory,
    required this.onDocuments,
    required this.onHelp,
  });
  final EmptyLegBooking booking;
  final VoidCallback onPassengers, onPayments, onHistory, onDocuments, onHelp;

  @override
  Widget build(BuildContext context) => _Panel(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Column(
      children: [
        _BookingMenuRow(
          icon: Icons.people_outline_rounded,
          title: 'Pasajeros',
          subtitle:
              '${booking.passengers.length} de ${booking.quantity} registrados',
          onTap: onPassengers,
        ),
        const Divider(height: 1, color: EmptyLegDesignTokens.separator),
        _BookingMenuRow(
          icon: Icons.account_balance_wallet_outlined,
          title: 'Pagos de mi viaje',
          subtitle: 'Importes y opciones autorizadas',
          onTap: onPayments,
        ),
        const Divider(height: 1, color: EmptyLegDesignTokens.separator),
        _BookingMenuRow(
          icon: Icons.receipt_long_outlined,
          title: 'Historial de pagos',
          subtitle: 'Pagos y devoluciones registrados',
          onTap: onHistory,
        ),
        const Divider(height: 1, color: EmptyLegDesignTokens.separator),
        _BookingMenuRow(
          icon: Icons.description_outlined,
          title: 'Documentos del viaje',
          subtitle:
              booking.status == EmptyLegBookingStatus.held
                  ? 'Pendientes de disponibilidad'
                  : 'Consulta la documentación disponible',
          onTap: onDocuments,
        ),
        const Divider(height: 1, color: EmptyLegDesignTokens.separator),
        _BookingMenuRow(
          icon: Icons.support_agent_rounded,
          title: 'Ayuda con mi viaje',
          subtitle: 'Contacta al equipo Sky Group',
          onTap: onHelp,
        ),
      ],
    ),
  );
}

class _BookingMenuRow extends StatelessWidget {
  const _BookingMenuRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            Icon(icon, color: EmptyLegDesignTokens.accent, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: EmptyLegDesignTokens.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: EmptyLegDesignTokens.textSecondary,
            ),
          ],
        ),
      ),
    ),
  );
}

class _RescheduleProposals extends StatelessWidget {
  const _RescheduleProposals({
    required this.bookingId,
    this.departureZone,
    this.arrivalZone,
  });
  final int bookingId;
  final String? departureZone, arrivalZone;
  @override
  Widget build(BuildContext context) {
    final state = context.watch<EmptyLegBookingProvider>();
    if (state.loadingProposals && state.proposals.isEmpty) {
      return const LinearProgressIndicator();
    }
    if (state.proposalError != null && state.proposals.isEmpty) {
      return TextButton(
        onPressed: () => state.loadProposals(bookingId),
        child: const Text('No se pudieron cargar las propuestas. Reintentar'),
      );
    }
    if (state.proposals.isEmpty) return const SizedBox.shrink();
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Propuestas de reprogramación', style: _title),
          for (final proposal in state.proposals) ...[
            const Divider(),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Propuesta · ${proposal.uuid}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                EmptyLegStatusBadge(
                  label: _rescheduleStatusLabel(proposal.status),
                  positive: proposal.canDecide,
                ),
              ],
            ),
            _Fact(
              'Horario original',
              '${emptyLegDate(proposal.originalDepartureAt, departureZone)} – ${emptyLegDate(proposal.originalArrivalAt, arrivalZone)}',
            ),
            _Fact(
              'Horario propuesto',
              '${emptyLegDate(proposal.proposedDepartureAt, departureZone)} – ${emptyLegDate(proposal.proposedArrivalAt, arrivalZone)}',
            ),
            _Fact('Creada', emptyLegDate(proposal.createdAt, departureZone)),
            if (proposal.decidedAt != null)
              _Fact(
                'Decidida',
                emptyLegDate(proposal.decidedAt, departureZone),
              ),
            _Fact('Motivo', proposal.reason),
            if (proposal.canDecide) ...[
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  'Aceptar registra tu decisión. El itinerario no cambia hasta que la reprogramación sea aprobada y aplicada.',
                  style: TextStyle(color: context.clientPalette.textSecondary),
                ),
              ),
              Wrap(
                children: [
                  TextButton(
                    onPressed:
                        state.writing
                            ? null
                            : () => _decide(context, state, proposal, true),
                    child: const Text('Aceptar propuesta'),
                  ),
                  TextButton(
                    onPressed:
                        state.writing
                            ? null
                            : () => _decide(context, state, proposal, false),
                    child: const Text('Rechazar propuesta'),
                  ),
                ],
              ),
            ],
          ],
          if (state.mutationError != null)
            Text(
              state.mutationError!,
              style: const TextStyle(color: Colors.red),
            ),
        ],
      ),
    );
  }

  Future<void> _decide(
    BuildContext context,
    EmptyLegBookingProvider state,
    dynamic proposal,
    bool accept,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder:
          (dialog) => AlertDialog(
            title: Text(accept ? 'Aceptar propuesta' : 'Rechazar propuesta'),
            content: Text(
              accept
                  ? 'Aceptar registra tu decisión; todavía no cambia el horario.'
                  : 'Rechazar no cancela tu reservación ni inicia un reembolso.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('Volver'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, true),
                child: const Text('Confirmar'),
              ),
            ],
          ),
    );
    if (confirmed == true && context.mounted) {
      await state.decideProposal(proposal, accept: accept);
    }
  }
}

String _remainingLabel(Duration duration) {
  final seconds = (duration.inMilliseconds + 999) ~/ 1000;
  return '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
}

class _PassengersScreen extends StatefulWidget {
  const _PassengersScreen({
    required this.id,
    required this.quantity,
    required this.account,
  });
  final int id, quantity;
  final String account;

  @override
  State<_PassengersScreen> createState() => _PassengersScreenState();
}

class _PassengersScreenState extends State<_PassengersScreen> {
  late final List<TextEditingController> _names;
  late final AuthProvider _auth;
  final _form = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    _auth = context.read<AuthProvider>();
    final booking = context.read<EmptyLegBookingProvider>().detail;
    final initial = {
      if (_clientId(_auth) == widget.account && booking?.id == widget.id)
        for (final passenger in booking!.passengers)
          passenger.position: passenger.fullName,
    };
    _names = List.generate(
      widget.quantity,
      (index) => TextEditingController(text: initial[index + 1]),
    );
    _auth.addListener(_clearOnAccountChange);
  }

  void _clearOnAccountChange() {
    if (_clientId(_auth) == widget.account) return;
    for (final name in _names) {
      name.clear();
    }
  }

  @override
  void dispose() {
    _auth.removeListener(_clearOnAccountChange);
    for (final name in _names) {
      name.dispose();
    }
    super.dispose();
  }

  Future<void> _save(
    EmptyLegBookingProvider state, {
    required bool complete,
  }) async {
    if (!_form.currentState!.validate()) return;
    final names =
        _names
            .map((item) => item.text.trim())
            .where((name) => name.isNotEmpty)
            .toList();
    if (complete && names.length != _names.length) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Completa todos los nombres para ver el resumen.'),
        ),
      );
      return;
    }
    if (await state.passengers(widget.id, names) &&
        mounted &&
        _clientId(context.read<AuthProvider>()) == widget.account) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final valid =
        context.select<AuthProvider, String?>(_clientId) == widget.account;
    final state = context.watch<EmptyLegBookingProvider>();
    final editable = valid && state.allows('replace_passengers', widget.id);
    final booking = state.detail?.id == widget.id ? state.detail : null;
    return _Shell(
      title: 'Pasajeros de mi viaje',
      child:
          !valid
              ? const Center(child: Text('Tu sesión ya no está activa.'))
              : Form(
                key: _form,
                child: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    16,
                    16,
                    16,
                    20 + MediaQuery.viewInsetsOf(context).bottom,
                  ),
                  children: [
                    const EmptyLegEyebrow('Datos de viaje'),
                    const SizedBox(height: 8),
                    if (booking != null) ...[
                      EmptyLegRouteBanner(
                        compact: true,
                        originCode:
                            booking.leg?.origin?.icao ??
                            booking.leg?.origin?.iata ??
                            '—',
                        originCity:
                            booking.leg?.origin?.city ??
                            booking.leg?.origin?.name ??
                            'Ciudad no disponible',
                        destinationCode:
                            booking.leg?.destination?.icao ??
                            booking.leg?.destination?.iata ??
                            '—',
                        destinationCity:
                            booking.leg?.destination?.city ??
                            booking.leg?.destination?.name ??
                            'Ciudad no disponible',
                      ),
                      const SizedBox(height: 12),
                      EmptyLegFlightSchedule(
                        departure: booking.leg?.departure,
                        arrival: booking.leg?.arrival,
                        originTimezone: booking.leg?.origin?.timezone,
                        destinationTimezone: booking.leg?.destination?.timezone,
                        duration: booking.leg?.duration,
                      ),
                      const SizedBox(height: 14),
                    ],
                    Text(
                      'Pasajeros · ${widget.quantity}',
                      style: const TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Ingresa el nombre completo tal como aparece en su identificación oficial.',
                      style: TextStyle(
                        color: context.clientPalette.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    for (var index = 0; index < _names.length; index++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: EmptyLegPanel(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  CircleAvatar(
                                    radius: 16,
                                    backgroundColor:
                                        context.clientPalette.surfaceSoft,
                                    child: Text(
                                      '${index + 1}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 9),
                                  Expanded(
                                    child: Text(
                                      'Pasajero ${index + 1}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                  if (_names[index].text.trim().isNotEmpty)
                                    EmptyLegStatusBadge(label: 'Completo'),
                                ],
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _names[index],
                                enabled: editable,
                                maxLength: 160,
                                textCapitalization: TextCapitalization.words,
                                decoration: InputDecoration(
                                  labelText: 'Nombre completo',
                                  hintText: 'Nombre y apellidos',
                                  prefixIcon: const Icon(
                                    Icons.person_outline_rounded,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(15),
                                  ),
                                ),
                                onChanged: (_) => setState(() {}),
                                validator:
                                    (value) =>
                                        (value ?? '').trim().runes.length > 160
                                            ? 'Máximo 160 caracteres.'
                                            : null,
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (state.mutationError case final String message)
                      _Message(text: message),
                    if (!editable && !state.writing)
                      const Text(
                        'Este apartado ya no permite editar pasajeros.',
                      ),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed:
                            editable
                                ? () => _save(state, complete: true)
                                : null,
                        icon: const Icon(Icons.check_circle_outline_rounded),
                        label: const Text('Guardar y ver resumen'),
                      ),
                    ),
                    SizedBox(
                      width: double.infinity,
                      child: TextButton(
                        onPressed:
                            editable
                                ? () => _save(state, complete: false)
                                : null,
                        child: const Text('Guardar lista parcial'),
                      ),
                    ),
                  ],
                ),
              ),
    );
  }
}
