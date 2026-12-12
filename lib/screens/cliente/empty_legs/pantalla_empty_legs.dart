import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../models/aeropuerto.dart';
import '../../../models/empty_legs/empty_leg.dart';
import '../../../models/empty_legs/empty_leg_booking.dart';
import '../../../providers/proveedor_autenticacion.dart';
import '../../../providers/proveedor_empty_legs.dart';
import '../../../providers/proveedor_reservas_empty_legs.dart';
import '../../../widgets/selector_aeropuerto.dart';
import '../tema_cliente.dart';
import 'empty_leg_format.dart';
import 'pantalla_pago_empty_leg.dart';

part 'pantalla_reservas_empty_legs.dart';

String? _clientId(AuthProvider auth) =>
    auth.isAuthenticated && auth.role == AppUserRole.client
        ? auth.user?.id
        : null;

class EmptyLegHomeCard extends StatelessWidget {
  const EmptyLegHomeCard({super.key});

  @override
  Widget build(BuildContext context) {
    final account = context.select<AuthProvider, String?>(_clientId);
    if (account == null) return const SizedBox.shrink();
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.flight_takeoff, color: ClientThemeColors.accent),
          const SizedBox(height: 8),
          const Text('Empty Legs', style: _title),
          const SizedBox(height: 4),
          const Text('Descubre vuelos privados publicados por asiento.'),
          const SizedBox(height: 8),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: ClientThemeColors.accent,
            ),
            onPressed:
                () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    settings: const RouteSettings(name: '/cliente/empty-legs'),
                    builder: (_) => const EmptyLegCatalogScreen(),
                  ),
                ),
            child: const Text('Explorar vuelos'),
          ),
        ],
      ),
    );
  }
}

class EmptyLegCatalogScreen extends StatefulWidget {
  const EmptyLegCatalogScreen({super.key, this.createProvider});

  final EmptyLegProvider Function()? createProvider;

  @override
  State<EmptyLegCatalogScreen> createState() => _EmptyLegCatalogScreenState();
}

class _EmptyLegCatalogScreenState extends State<EmptyLegCatalogScreen> {
  late final EmptyLegProvider _state =
      widget.createProvider?.call() ?? EmptyLegProvider();
  late final AuthProvider _auth;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _auth = context.read<AuthProvider>();
    _auth.addListener(_syncAccount);
    _syncAccount();
  }

  void _syncAccount() => _state.bindAccount(_clientId(_auth));

  @override
  void dispose() {
    _auth.removeListener(_syncAccount);
    _state.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _showFlight(int id) async {
    final account = _clientId(_auth);
    if (account == null) return;
    final bookings = context.read<EmptyLegBookingProvider?>();
    final revision = bookings?.revision;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        settings: const RouteSettings(name: '/cliente/empty-legs/detalle'),
        builder:
            (_) => ChangeNotifierProvider.value(
              value: _state,
              child: _EmptyLegDetailScreen(id: id, account: account),
            ),
      ),
    );
    if (!mounted || _clientId(_auth) != account) return;
    final refresh = _state.detailUnavailable || bookings?.revision != revision;
    _state.closeDetail();
    if (refresh) await _state.refresh(supersede: true);
  }

  Future<void> _showFilters() async {
    final account = _clientId(_auth);
    if (account == null) return;
    unawaited(_state.loadAirports());
    final filters = await showModalBottomSheet<_Filters>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder:
          (_) => ChangeNotifierProvider.value(
            value: _state,
            child: _FilterSheet(account: account),
          ),
    );
    if (!mounted || filters == null || _clientId(_auth) != account) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    await _state.setFilters(
      origin: filters.origin,
      destination: filters.destination,
    );
  }

  @override
  Widget build(BuildContext context) {
    final account = context.select<AuthProvider, String?>(_clientId);
    return _Shell(
      title: 'Empty Legs',
      action:
          account == null
              ? null
              : IconButton(
                tooltip: 'Actualizar catálogo',
                onPressed: () => unawaited(_state.refresh()),
                icon: const Icon(Icons.refresh),
              ),
      child:
          account == null
              ? const Center(
                child: Text(
                  'Inicia sesión como cliente para consultar Empty Legs.',
                ),
              )
              : ChangeNotifierProvider.value(
                value: _state,
                child: Consumer<EmptyLegProvider>(
                  builder: (context, state, _) {
                    final legs = state.legs;
                    return RefreshIndicator(
                      onRefresh: state.refresh,
                      child: ListView(
                        controller: _scroll,
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(16),
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _showFilters,
                                icon: const Icon(Icons.tune),
                                label: const Text('Filtros'),
                              ),
                              if (state.origin != null)
                                Text('Desde ${_filterLabel(state.origin!)}'),
                              if (state.destination != null)
                                Text(
                                  'Hasta ${_filterLabel(state.destination!)}',
                                ),
                              if (state.origin != null ||
                                  state.destination != null)
                                TextButton(
                                  onPressed: () {
                                    if (_scroll.hasClients) _scroll.jumpTo(0);
                                    unawaited(state.setFilters());
                                  },
                                  child: const Text('Limpiar filtros'),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (state.loading)
                            const LinearProgressIndicator(
                              semanticsLabel: 'Cargando vuelos',
                            ),
                          if (state.error != null)
                            _Message(
                              text: state.error!,
                              onRetry: state.refresh,
                            ),
                          if (!state.loading &&
                              state.error == null &&
                              legs.isEmpty)
                            const _Message(
                              text: 'No hay Empty Legs para esta búsqueda.',
                            ),
                          for (final leg in legs)
                            Padding(
                              key: ValueKey(leg.id),
                              padding: const EdgeInsets.only(bottom: 12),
                              child: _FlightCard(
                                leg: leg,
                                onOpen: () => _showFlight(leg.id),
                              ),
                            ),
                          if (state.pageError != null)
                            _Message(
                              text: state.pageError!,
                              onRetry: state.loadMore,
                            )
                          else if (state.hasMore && !state.loading)
                            OutlinedButton(
                              onPressed:
                                  state.loadingMore ? null : state.loadMore,
                              child: Text(
                                state.loadingMore
                                    ? 'Cargando…'
                                    : 'Cargar más vuelos',
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
    );
  }
}

class _EmptyLegDetailScreen extends StatefulWidget {
  const _EmptyLegDetailScreen({required this.id, required this.account});
  final int id;
  final String account;

  @override
  State<_EmptyLegDetailScreen> createState() => _EmptyLegDetailScreenState();
}

class _EmptyLegDetailScreenState extends State<_EmptyLegDetailScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _clientId(context.read<AuthProvider>()) == widget.account) {
        unawaited(context.read<EmptyLegProvider>().loadDetail(widget.id));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final account = context.select<AuthProvider, String?>(_clientId);
    final state = context.watch<EmptyLegProvider>();
    final flight = state.detail;

    return _Shell(
      title: 'Detalle del vuelo',
      child: switch ((account == widget.account, flight, state.detailError)) {
        (false, _, _) => const Center(
          child: Text('Inicia sesión como cliente para consultar este vuelo.'),
        ),
        (true, _, final String error) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _Message(
              text: error,
              onRetry:
                  state.detailUnavailable
                      ? null
                      : () => state.loadDetail(widget.id),
            ),
            if (state.detailUnavailable)
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Volver al catálogo'),
              ),
          ],
        ),
        (true, final EmptyLeg leg, _) => _FlightDetail(leg: leg),
        _ => const Center(
          child: CircularProgressIndicator(semanticsLabel: 'Cargando detalle'),
        ),
      },
    );
  }
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.account});
  final String? account;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  Airport? _origin;
  Airport? _destination;

  @override
  void initState() {
    super.initState();
    final state = context.read<EmptyLegProvider>();
    _origin = state.origin;
    _destination = state.destination;
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<EmptyLegProvider>();
    final account = context.select<AuthProvider, String?>(_clientId);
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Filtrar vuelos',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            if (account == null || account != widget.account)
              const Text('Tu sesión ya no está activa.')
            else if (state.loadingAirports)
              const LinearProgressIndicator(
                semanticsLabel: 'Cargando aeropuertos',
              )
            else if (state.airportError != null) ...[
              Text(state.airportError!),
              TextButton(
                onPressed: state.loadAirports,
                child: const Text('Reintentar'),
              ),
            ] else ...[
              AirportSelector(
                label: 'Aeropuerto de origen',
                airports: state.airports,
                selectedAirport: _origin,
                onChanged: (airport) => setState(() => _origin = airport),
              ),
              const SizedBox(height: 12),
              AirportSelector(
                label: 'Aeropuerto de destino',
                airports: state.airports,
                selectedAirport: _destination,
                onChanged: (airport) => setState(() => _destination = airport),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed:
                    () => setState(() {
                      _origin = null;
                      _destination = null;
                    }),
                child: const Text('Limpiar selección'),
              ),
              FilledButton(
                onPressed:
                    () => Navigator.of(
                      context,
                    ).pop(_Filters(_origin, _destination)),
                child: const Text('Aplicar filtros'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Filters {
  const _Filters(this.origin, this.destination);
  final Airport? origin;
  final Airport? destination;
}

String _filterLabel(Airport airport) =>
    airport.iata ?? airport.icao ?? airport.name;
String _airport(EmptyLegAirport? airport) =>
    airport?.label ?? 'Aeropuerto sin datos';
const _title = TextStyle(fontSize: 19, fontWeight: FontWeight.w700);

class _FlightCard extends StatelessWidget {
  const _FlightCard({required this.leg, required this.onOpen});
  final EmptyLeg leg;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final publication = leg.publication;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.flight, color: ClientThemeColors.accent, size: 22),
          const SizedBox(height: 6),
          Text(
            '${_airport(leg.origin)} → ${_airport(leg.destination)}',
            style: _title,
          ),
          Text(leg.aircraft?.model ?? 'Aeronave sin datos'),
          Text(emptyLegDate(leg.departure, leg.origin?.timezone)),
          const SizedBox(height: 8),
          Text(
            '${emptyLegMoney(publication?.priceMinor, publication?.currency)} por asiento',
            style: const TextStyle(
              color: ClientThemeColors.accent,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text('Asientos ofrecidos · ${publication?.offeredSeats ?? '—'}'),
          if (publication?.inventory.available case final int available)
            Text(
              available == 0
                  ? 'Agotado · 0 lugares disponibles'
                  : 'Lugares disponibles · $available',
            ),
          if ((publication?.inventory.available ?? 0) > 0 &&
              publication?.inventory.canBook == false)
            const Text('Apartados no disponibles'),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: onOpen,
              child: const Text('Ver vuelo'),
            ),
          ),
        ],
      ),
    );
  }
}

class _FlightDetail extends StatelessWidget {
  const _FlightDetail({required this.leg});
  final EmptyLeg leg;

  @override
  Widget build(BuildContext context) {
    final publication = leg.publication;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.flight_takeoff, color: ClientThemeColors.accent),
              const Text('Aeronave', style: _title),
              Text(leg.aircraft?.model ?? 'Aeronave sin datos'),
              if (leg.aircraft?.category case final String category)
                Text(category),
              if (leg.aircraft?.capacity case final int capacity)
                Text('Capacidad · $capacity pasajeros'),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Itinerario', style: _title),
              _Fact(
                'Salida · ${_airport(leg.origin)}',
                emptyLegDate(leg.departure, leg.origin?.timezone),
              ),
              _Fact(
                'Llegada · ${_airport(leg.destination)}',
                emptyLegDate(leg.arrival, leg.destination?.timezone),
              ),
              if (leg.duration != null)
                _Fact('Duración estimada', emptyLegDuration(leg.duration)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Información comercial', style: _title),
              _Fact(
                'Precio por asiento',
                emptyLegMoney(publication?.priceMinor, publication?.currency),
              ),
              _Fact(
                'Asientos ofrecidos',
                publication?.offeredSeats?.toString() ?? '—',
              ),
              _Fact(
                'Anticipo',
                publication?.depositPercent == null
                    ? '—'
                    : '${publication!.depositPercent}%',
              ),
              _Fact(
                'Anticipo estimado por asiento',
                emptyLegMoney(
                  publication?.estimatedDeposit,
                  publication?.currency,
                ),
              ),
              _Fact(
                'Fecha límite de reservación',
                emptyLegDate(publication?.deadline, leg.origin?.timezone),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _BookingOffer(leg: leg),
      ],
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: ClientThemeColors.muted)),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
      ],
    ),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: ClientThemeColors.surface,
      border: Border.all(color: ClientThemeColors.border),
      borderRadius: BorderRadius.circular(18),
    ),
    child: DefaultTextStyle.merge(
      style: const TextStyle(color: ClientThemeColors.text),
      child: child,
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.onRetry});
  final String text;
  final Future<void> Function()? onRetry;

  @override
  Widget build(BuildContext context) => _Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(liveRegion: true, child: Text(text)),
        if (onRetry != null)
          TextButton(onPressed: onRetry, child: const Text('Reintentar')),
      ],
    ),
  );
}

class _Shell extends StatelessWidget {
  const _Shell({required this.title, required this.child, this.action});
  final String title;
  final Widget child;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Theme(
    data: ThemeData.dark(useMaterial3: true).copyWith(
      colorScheme: const ColorScheme.dark(
        primary: ClientThemeColors.accent,
        onPrimary: ClientThemeColors.textOnAccent,
        surface: ClientThemeColors.surface,
      ),
      textTheme: Theme.of(context).textTheme.apply(
        bodyColor: ClientThemeColors.text,
        displayColor: ClientThemeColors.text,
      ),
    ),
    child: Scaffold(
      backgroundColor: ClientThemeColors.bg,
      appBar: AppBar(
        title: Text(title),
        backgroundColor: ClientThemeColors.bg,
        actions: [if (action != null) action!],
      ),
      body: SafeArea(child: child),
    ),
  );
}
