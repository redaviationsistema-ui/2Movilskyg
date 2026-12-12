part of 'pantalla_empty_legs.dart';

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
        final inventory = catalog.detail?.publication?.inventory;
        final available = inventory?.available ?? 0;
        if (catalog.detailError != null ||
            inventory?.canBook != true ||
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
    if (bookings == null || inventory == null || inventory.available == null) {
      return const SizedBox.shrink();
    }
    final capacity = inventory.available!.clamp(0, 32767);
    final pending = bookings.pending;
    final recovery = pending?.legId == widget.leg.id;
    final busy = bookings.writing || bookings.restoring || _checking;
    final count = capacity == 0 ? 1 : _quantity.clamp(1, capacity);
    final unit = publication!.priceMinor;
    final total = unit == null ? null : BigInt.from(unit) * BigInt.from(count);
    final percent = publication.depositPercent ?? 0;
    final deposit =
        total == null
            ? null
            : (total * BigInt.from(percent) + BigInt.from(50)) ~/
                BigInt.from(100);

    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Apartar lugares', style: _title),
          Text(
            capacity == 0
                ? 'Agotado · 0 lugares disponibles'
                : 'Lugares disponibles · $capacity',
          ),
          if (capacity > 0 && !inventory.canBook)
            const Text('Apartados no disponibles para este vuelo.'),
          if (inventory.canBook && capacity > 0 && pending == null) ...[
            Row(
              children: [
                IconButton(
                  tooltip: 'Quitar lugar',
                  onPressed:
                      busy || count <= 1
                          ? null
                          : () => setState(() => _quantity = count - 1),
                  icon: const Icon(Icons.remove),
                ),
                Text('$count lugares'),
                IconButton(
                  tooltip: 'Agregar lugar',
                  onPressed:
                      busy || count >= capacity
                          ? null
                          : () => setState(() => _quantity = count + 1),
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            _Fact(
              'Total estimado',
              emptyLegMoney(
                total?.isValidInt == true ? total!.toInt() : null,
                publication.currency,
              ),
            ),
            _Fact(
              'Anticipo estimado',
              emptyLegMoney(
                deposit?.isValidInt == true ? deposit!.toInt() : null,
                publication.currency,
              ),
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
            FilledButton(
              onPressed:
                  busy ||
                          bookings.journalUnavailable ||
                          (!recovery && (!inventory.canBook || capacity < 1))
                      ? null
                      : () => _reserve(bookings),
              child: Text(
                busy
                    ? 'Consultando…'
                    : recovery
                    ? 'Recuperar solicitud'
                    : 'Apartar lugares',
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
      title: 'Mis apartados Empty Legs',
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
                    if (state.pending != null)
                      _Panel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Solicitud pendiente', style: _title),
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
                    if (state.loadingHistory)
                      const LinearProgressIndicator(
                        semanticsLabel: 'Cargando apartados',
                      ),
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
                              Text(_bookingRoute(entry), style: _title),
                              Text(entry.status.label),
                              if (entry.folio != null)
                                Text('Folio · ${entry.folio}'),
                              Text(
                                emptyLegDate(
                                  entry.leg?.departure,
                                  entry.leg?.origin?.timezone,
                                ),
                              ),
                              Text(
                                '${entry.quantity} lugares · ${emptyLegMoney(entry.amounts.total, entry.amounts.currency)}',
                              ),
                              Text(
                                'Vence · ${emptyLegDate(entry.expiresAt, entry.leg?.origin?.timezone)}',
                              ),
                              TextButton(
                                onPressed: () => _open(entry.id),
                                child: const Text('Ver apartado'),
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

String _bookingRoute(EmptyLegBooking booking) =>
    '${_airport(booking.leg?.origin)} → ${_airport(booking.leg?.destination)}';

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
    await state.refreshDetail(widget.id);
    if (_valid &&
        widget.capturePassengers &&
        state.allows('replace_passengers', widget.id) &&
        state.detail!.passengers.isEmpty) {
      await _editPassengers(state.detail!);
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
      unawaited(
        context.read<EmptyLegBookingProvider>().refreshDetail(widget.id),
      );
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
                onPressed:
                    state.writing ? null : () => state.refreshDetail(widget.id),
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
                          Text(_bookingRoute(booking), style: _title),
                          Text(booking.status.label),
                          Text('Apartado #${booking.id}'),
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
                            _Fact(
                              'Tiempo restante',
                              _remainingLabel(state.remaining),
                            ),
                            Text(
                              state.remaining == Duration.zero
                                  ? 'Se alcanzó el plazo del apartado. Consulta su estado actualizado.'
                                  : 'Apartado temporal. Tu reservación aún no está confirmada.',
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
                              Text('Estado financiero · ${financial.status}'),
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
                            FilledButton.tonal(
                              onPressed:
                                  state.writing || state.loadingDetail
                                      ? null
                                      : () async {
                                        await Navigator.of(context).push<void>(
                                          MaterialPageRoute(
                                            settings: const RouteSettings(
                                              name: '/cliente/empty-legs/pago',
                                            ),
                                            builder:
                                                (_) => EmptyLegPaymentScreen(
                                                  bookingId: widget.id,
                                                  account: widget.account,
                                                ),
                                          ),
                                        );
                                        if (_valid) {
                                          await state.refreshDetail(widget.id);
                                        }
                                      },
                              child: const Text('Ver pagos o continuar'),
                            ),
                          ],
                        ),
                      ),
                    if (booking.status == EmptyLegBookingStatus.held ||
                        booking.status == EmptyLegBookingStatus.confirmed)
                      const SizedBox(height: 12),
                    _Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Pasajeros · ${booking.passengers.length} de ${booking.quantity}',
                            style: _title,
                          ),
                          for (final passenger in booking.passengers)
                            Text(passenger.fullName),
                          if (state.allows('replace_passengers', widget.id))
                            TextButton(
                              onPressed: () => _editPassengers(booking),
                              child: const Text('Editar pasajeros'),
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
            Text('Propuesta · ${proposal.uuid}'),
            Text('Estado · ${proposal.status.name}'),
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
              const Text(
                'Aceptar esta propuesta registra tu decisión. El horario de tu vuelo no cambiará hasta que la reprogramación sea aprobada y aplicada.',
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
                  padding: const EdgeInsets.all(16),
                  children: [
                    const Text(
                      'Agrega el nombre completo de cada pasajero. Puedes guardar una lista incompleta.',
                    ),
                    const SizedBox(height: 12),
                    for (var index = 0; index < _names.length; index++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: TextFormField(
                          controller: _names[index],
                          enabled: editable,
                          maxLength: 160,
                          textCapitalization: TextCapitalization.words,
                          decoration: InputDecoration(
                            labelText:
                                'Nombre completo · Pasajero ${index + 1}',
                            border: const OutlineInputBorder(),
                          ),
                          validator:
                              (value) =>
                                  (value ?? '').trim().runes.length > 160
                                      ? 'Máximo 160 caracteres.'
                                      : null,
                        ),
                      ),
                    if (state.mutationError case final String message)
                      _Message(text: message),
                    if (!editable && !state.writing)
                      const Text(
                        'Este apartado ya no permite editar pasajeros.',
                      ),
                    FilledButton(
                      onPressed:
                          editable ? () => _save(state, complete: true) : null,
                      child: const Text('Guardar y ver resumen'),
                    ),
                    TextButton(
                      onPressed:
                          editable ? () => _save(state, complete: false) : null,
                      child: const Text('Guardar lista parcial'),
                    ),
                  ],
                ),
              ),
    );
  }
}
