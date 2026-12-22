part of 'pantalla_empty_legs.dart';

String _financialStatusLabel(String status) => switch (status) {
  'unpaid' => 'Pendiente de pago',
  'partial' || 'partially_paid' => 'Pago parcial',
  'paid' || 'settled' => 'Liquidado',
  'refunded' => 'Reembolsado',
  'refund_pending' => 'Reembolso en proceso',
  'review_required' => 'Pendiente de revisión',
  _ => 'Estado actualizado',
};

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
    await state.refreshDetail(widget.id);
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
    await bookings.refreshDetail(widget.id);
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
    final booking = state.detail?.id == widget.id ? state.detail : null;
    return _Shell(
      title: 'Detalle del apartado',
      action:
          valid
              ? IconButton(
                tooltip: 'Actualizar apartado',
                onPressed: state.writing ? null : _refreshAll,
                icon: const Icon(Icons.refresh),
              )
              : null,
      child:
          !valid
              ? const Center(
                child: Text('Inicia sesión para consultar este apartado.'),
              )
              : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (state.loadingDetail || state.writing)
                    const LinearProgressIndicator(),
                  if (state.detailError case final String error)
                    _Message(
                      text: error,
                      onRetry: () => state.refreshDetail(widget.id),
                    ),
                  if (state.mutationError case final String error)
                    _Message(text: error),
                  if (booking != null) ...[
                    _Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Expanded(
                                child: EmptyLegEyebrow(
                                  'Reservación Empty Legs',
                                ),
                              ),
                              EmptyLegStatusBadge(
                                label: booking.status.label,
                                positive:
                                    booking.status ==
                                        EmptyLegBookingStatus.held ||
                                    booking.status ==
                                        EmptyLegBookingStatus.confirmed ||
                                    booking.status ==
                                        EmptyLegBookingStatus.completed,
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          EmptyLegRouteBanner(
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
                          const SizedBox(height: 9),
                          Text(
                            'Apartado #${booking.id}',
                            style: TextStyle(
                              color: context.clientPalette.textSecondary,
                            ),
                          ),
                          if (booking.folio != null)
                            Text('Folio · ${booking.folio}'),
                          if (booking.leg?.aircraft?.model
                              case final String model)
                            Text(model),
                          _Fact(
                            'Salida',
                            emptyLegDate(
                              booking.leg?.departure,
                              booking.leg?.origin?.timezone,
                            ),
                          ),
                          _Fact(
                            'Llegada',
                            emptyLegDate(
                              booking.leg?.arrival,
                              booking.leg?.destination?.timezone,
                            ),
                          ),
                          _Fact(
                            'Fecha de expiración',
                            emptyLegDate(
                              booking.expiresAt,
                              booking.leg?.origin?.timezone,
                            ),
                          ),
                          if (booking.status == EmptyLegBookingStatus.held) ...[
                            Container(
                              margin: const EdgeInsets.only(top: 14),
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: context.clientPalette.accent.withValues(
                                  alpha: .12,
                                ),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: context.clientPalette.accent
                                      .withValues(alpha: .4),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.timer_outlined,
                                    color: context.clientPalette.accent,
                                  ),
                                  const SizedBox(width: 11),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'APARTADO TEMPORAL',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: 1.1,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          _remainingLabel(state.remaining),
                                          style: TextStyle(
                                            color: context.clientPalette.accent,
                                            fontSize: 22,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                state.remaining == Duration.zero
                                    ? 'Se alcanzó el plazo del apartado. Consulta su estado actualizado.'
                                    : 'Apartado temporal. Tu reservación aún no está confirmada.',
                                style: TextStyle(
                                  color: context.clientPalette.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    _RescheduleProposals(
                      bookingId: widget.id,
                      departureZone: booking.leg?.origin?.timezone,
                      arrivalZone: booking.leg?.destination?.timezone,
                    ),
                    const SizedBox(height: 12),
                    _BookingSummary(booking: booking),
                    const SizedBox(height: 12),
                    if (booking.status == EmptyLegBookingStatus.held ||
                        booking.status == EmptyLegBookingStatus.confirmed)
                      _Panel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Pagos y saldo', style: _title),
                            if (booking.financial case final financial?) ...[
                              Text(
                                'Estado financiero · ${_financialStatusLabel(financial.status)}',
                              ),
                              _Fact(
                                'Recibido',
                                emptyLegPaymentAmount(
                                  financial.paidMinor,
                                  booking.amounts.currency,
                                ),
                              ),
                              _Fact(
                                'Saldo pendiente',
                                emptyLegPaymentAmount(
                                  financial.outstandingMinor,
                                  booking.amounts.currency,
                                ),
                              ),
                              if (financial.balanceDueAt != null)
                                _Fact(
                                  'Fecha límite',
                                  emptyLegDate(
                                    financial.balanceDueAt,
                                    booking.leg?.origin?.timezone,
                                  ),
                                ),
                            ],
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton.tonalIcon(
                                onPressed:
                                    state.writing || state.loadingDetail
                                        ? null
                                        : () async {
                                          await Navigator.of(
                                            context,
                                          ).push<void>(
                                            MaterialPageRoute(
                                              settings: const RouteSettings(
                                                name:
                                                    '/cliente/empty-legs/pago',
                                              ),
                                              builder:
                                                  (_) => EmptyLegPaymentScreen(
                                                    bookingId: widget.id,
                                                    account: widget.account,
                                                  ),
                                            ),
                                          );
                                          if (_valid) {
                                            await state.refreshDetail(
                                              widget.id,
                                            );
                                          }
                                        },
                                icon: const Icon(
                                  Icons.account_balance_wallet_outlined,
                                ),
                                label: const Text('Ver pagos o continuar'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (booking.status == EmptyLegBookingStatus.held ||
                        booking.status == EmptyLegBookingStatus.confirmed)
                      const SizedBox(height: 12),
                    if (booking.status == EmptyLegBookingStatus.confirmed ||
                        booking.status == EmptyLegBookingStatus.completed) ...[
                      _EmptyLegContractAccessCard(
                        booking: booking,
                        account: widget.account,
                      ),
                      const SizedBox(height: 12),
                    ],
                    _Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Pasajeros · ${booking.passengers.length} de ${booking.quantity}',
                            style: _title,
                          ),
                          const SizedBox(height: 8),
                          for (final passenger in booking.passengers)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 7),
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    radius: 16,
                                    backgroundColor:
                                        context.clientPalette.surfaceSoft,
                                    child: Text(
                                      '${passenger.position}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      passenger.fullName,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          if (state.allows('replace_passengers', widget.id))
                            OutlinedButton.icon(
                              onPressed: () => _editPassengers(booking),
                              icon: const Icon(Icons.edit_outlined),
                              label: const Text('Editar pasajeros'),
                            ),
                          if (state.allows('cancel', widget.id))
                            OutlinedButton(
                              onPressed: () => _cancel(state),
                              child: const Text('Cancelar apartado'),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
    );
  }
}

class _EmptyLegContractAccessCard extends StatelessWidget {
  const _EmptyLegContractAccessCard({
    required this.booking,
    required this.account,
  });

  final EmptyLegBooking booking;
  final String account;

  @override
  Widget build(BuildContext context) => Consumer<EmptyLegContractProvider>(
    builder: (context, contracts, _) {
      final state =
          contracts.state?.bookingId == booking.id ? contracts.state : null;
      final paid =
          booking.financial?.status == 'paid' ||
          booking.financial?.status == 'settled';
      final text =
          !paid
              ? 'La documentación estará disponible cuando el estado financiero lo permita.'
              : state?.signed == true
              ? 'Contrato firmado disponible.'
              : state?.templatePending == true
              ? 'El viaje está pagado. La plantilla contractual aún no está disponible.'
              : state?.actions.viewDocument == true
              ? 'Tu contrato está disponible para consulta.'
              : state?.actions.generate == true
              ? 'Tu viaje está pagado y puedes continuar con la documentación.'
              : 'Consulta el estado de la documentación de tu viaje.';
      return _Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Documentación contractual', style: _title),
            const SizedBox(height: 7),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.description_outlined,
                  color: ClientThemeColors.accent,
                ),
                const SizedBox(width: 9),
                Expanded(child: Text(text)),
              ],
            ),
            if (contracts.loading && state == null) ...[
              const SizedBox(height: 8),
              const LinearProgressIndicator(),
            ],
            if (contracts.error != null && state == null) ...[
              const SizedBox(height: 6),
              Text(
                contracts.error!,
                style: TextStyle(color: context.clientPalette.textSecondary),
              ),
            ],
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed:
                    () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        settings: const RouteSettings(
                          name: '/cliente/empty-legs/contrato',
                        ),
                        builder:
                            (_) => EmptyLegContractScreen(
                              bookingId: booking.id,
                              account: account,
                              booking: booking,
                            ),
                      ),
                    ),
                icon: const Icon(Icons.open_in_new_rounded),
                label: const Text('Consultar documentación'),
              ),
            ),
          ],
        ),
      );
    },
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

class _BookingSummary extends StatelessWidget {
  const _BookingSummary({required this.booking});
  final EmptyLegBooking booking;

  @override
  Widget build(BuildContext context) {
    final amounts = booking.amounts;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Resumen del apartado', style: _title),
          _Fact('Lugares apartados', '${booking.quantity}'),
          _Fact(
            'Precio pactado por asiento',
            emptyLegMoney(amounts.unit, amounts.currency),
          ),
          _Fact(
            'Total pactado',
            emptyLegMoney(amounts.total, amounts.currency),
          ),
          _Fact(
            'Anticipo requerido · ${amounts.depositPercent}%',
            emptyLegMoney(amounts.deposit, amounts.currency),
          ),
          _Fact(
            'Saldo tras cubrir el anticipo',
            emptyLegMoney(amounts.balance, amounts.currency),
          ),
        ],
      ),
    );
  }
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
    return _Shell(
      title: 'Pasajeros del apartado',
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
                    Text(
                      'Pasajeros · ${widget.quantity}',
                      style: const TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Escribe el nombre completo de cada pasajero. Puedes guardar una lista incompleta.',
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
                                  prefixIcon: const Icon(
                                    Icons.person_outline_rounded,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(15),
                                  ),
                                ),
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
