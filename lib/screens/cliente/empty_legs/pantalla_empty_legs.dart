import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../models/aeropuerto.dart';
import '../../../core/app_theme.dart';
import '../../../models/empty_legs/empty_leg.dart';
import '../../../models/empty_legs/empty_leg_booking.dart';
import '../../../models/empty_legs/empty_leg_reschedule_proposal.dart';
import '../../../providers/proveedor_autenticacion.dart';
import '../../../providers/proveedor_contratos_empty_legs.dart';
import '../../../providers/proveedor_empty_legs.dart';
import '../../../providers/proveedor_reservas_empty_legs.dart';
import '../../../widgets/selector_aeropuerto.dart';
import '../tema_cliente.dart';
import 'empty_leg_components.dart';
import 'empty_leg_format.dart';
import 'pantalla_pago_empty_leg.dart';
import 'pantalla_contrato_empty_leg.dart';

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
    return Theme(
      data: EmptyLegDesignTokens.theme(AppTheme.darkTheme),
      child: _Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.flight_takeoff,
                  color: ClientThemeColors.accent,
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Empty Legs',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: ClientThemeColors.accent,
                  ),
                  icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                  onPressed:
                      () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          settings: const RouteSettings(
                            name: '/cliente/empty-legs',
                          ),
                          builder: (_) => const EmptyLegCatalogScreen(),
                        ),
                      ),
                  label: const Text('Explorar vuelos'),
                ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.only(left: 34, top: 3),
              child: Text(
                'Descubre vuelos privados publicados por asiento.',
                style: TextStyle(color: ClientThemeColors.muted, fontSize: 13),
              ),
            ),
          ],
        ),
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
          (_) => Theme(
            data: AppTheme.darkTheme,
            child: ChangeNotifierProvider.value(
              value: _state,
              child: _FilterSheet(account: account),
            ),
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
                              if (!state.loading || legs.isNotEmpty)
                                Text(
                                  '${legs.length} ${legs.length == 1 ? 'vuelo disponible' : 'vuelos disponibles'}',
                                  style: TextStyle(
                                    color: context.clientPalette.textSecondary,
                                  ),
                                ),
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
                          if (state.loading && legs.isNotEmpty)
                            const LinearProgressIndicator(
                              semanticsLabel: 'Cargando vuelos',
                            ),
                          if (state.loading && legs.isEmpty) ...[
                            const EmptyLegSkeleton(),
                            const SizedBox(height: 12),
                            const EmptyLegSkeleton(),
                            const SizedBox(height: 12),
                            const EmptyLegSkeleton(),
                          ],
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
const _title = TextStyle(fontSize: 19, fontWeight: FontWeight.w700);

class _FlightCard extends StatelessWidget {
  const _FlightCard({required this.leg, required this.onOpen});
  final EmptyLeg leg;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final publication = leg.publication;
    final inventory = publication?.inventory;
    final available = inventory?.available;
    final canBook = inventory?.canBook == true && (available ?? 0) > 0;
    final availabilityLabel =
        publication?.availabilityLabel(availableSeats: available) ??
        'Disponibilidad no confirmada';
    String city(EmptyLegAirport? airport) =>
        airport?.city ?? airport?.name ?? 'Ciudad no disponible';
    String code(EmptyLegAirport? airport) =>
        airport?.icao ?? airport?.iata ?? '—';
    final palette = context.clientPalette;
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 7,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const EmptyLegEyebrow('Vuelo disponible'),
              if (available != null)
                EmptyLegStatusBadge(
                  label: availabilityLabel,
                  positive:
                      publication?.availabilityStatus == 'sold_out'
                          ? false
                          : canBook
                          ? true
                          : null,
                ),
              if (available == null)
                const EmptyLegStatusBadge(
                  label: 'Disponibilidad no confirmada',
                ),
            ],
          ),
          const SizedBox(height: 8),
          EmptyLegRouteBanner(
            compact: true,
            originCode: code(leg.origin),
            originCity: city(leg.origin),
            destinationCode: code(leg.destination),
            destinationCity: city(leg.destination),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _InfoPill(
                icon: Icons.schedule_rounded,
                label: emptyLegDate(leg.departure, leg.origin?.timezone),
              ),
              if (leg.aircraft?.model case final String model)
                _InfoPill(
                  icon: Icons.airplanemode_active_rounded,
                  label: model,
                ),
            ],
          ),
          const SizedBox(height: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${emptyLegMoney(publication?.priceMinor, publication?.currency)} por asiento',
                style: TextStyle(
                  color: palette.accent,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 5),
              Wrap(
                spacing: 10,
                runSpacing: 4,
                children: [
                  Text(
                    'Lugares disponibles · ${available ?? '—'}',
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  Text(
                    'Anticipo ${publication?.depositPercent == null ? '—' : '${publication!.depositPercent}%'}',
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (publication?.deadline != null) ...[
            const SizedBox(height: 9),
            _InfoPill(
              icon: Icons.event_busy_rounded,
              label:
                  'Cierre · ${emptyLegDate(publication?.deadline, leg.origin?.timezone)}',
            ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onOpen,
              icon: const Icon(Icons.arrow_forward_rounded),
              label: const Text('Ver vuelo'),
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
    String city(EmptyLegAirport? airport) =>
        airport?.city ?? airport?.name ?? 'Ciudad no disponible';
    String code(EmptyLegAirport? airport) =>
        airport?.icao ?? airport?.iata ?? '—';
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
            children: [
              _Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const EmptyLegEyebrow('Tu próximo trayecto'),
                    const SizedBox(height: 12),
                    EmptyLegRouteBanner(
                      originCode: code(leg.origin),
                      originCity: city(leg.origin),
                      destinationCode: code(leg.destination),
                      destinationCity: city(leg.destination),
                    ),
                    const SizedBox(height: 13),
                    _FlightTimes(leg: leg),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _AircraftDetail(leg: leg),
              const SizedBox(height: 12),
              _Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const EmptyLegEyebrow('Tu vuelo'),
                    const SizedBox(height: 5),
                    _Fact(
                      'Precio por pasajero',
                      emptyLegMoney(
                        publication?.priceMinor,
                        publication?.currency,
                      ),
                    ),
                    _Fact(
                      'Lugares disponibles',
                      publication?.inventory.available == null
                          ? '—'
                          : '${publication!.inventory.available}',
                    ),
                    _Fact(
                      'Anticipo',
                      publication?.depositPercent == null
                          ? '—'
                          : '${publication!.depositPercent}%',
                    ),
                    _Fact(
                      'Anticipo para reservar',
                      emptyLegMoney(
                        publication?.estimatedDeposit,
                        publication?.currency,
                      ),
                    ),
                    _Fact(
                      'Cierre de reservaciones',
                      emptyLegDate(publication?.deadline, leg.origin?.timezone),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
            child: _BookingOffer(leg: leg),
          ),
        ),
      ],
    );
  }
}

class _FlightTimes extends StatelessWidget {
  const _FlightTimes({required this.leg});
  final EmptyLeg leg;

  @override
  Widget build(BuildContext context) {
    final dep = leg.departure;
    final arr = leg.arrival;
    final start = emptyLegDate(dep, leg.origin?.timezone);
    final end = emptyLegDate(arr, leg.destination?.timezone);
    final otherDate =
        dep != null &&
        arr != null &&
        (dep.year != arr.year || dep.month != arr.month || dep.day != arr.day);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: _timeFact('Salida', start, context)),
            const Icon(
              Icons.flight_rounded,
              color: ClientThemeColors.accent,
              size: 18,
            ),
            Expanded(
              child: _timeFact(
                'Llegada${otherDate ? ' · otro día' : ''}',
                end,
                context,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          'Duración ${emptyLegDuration(leg.duration)} · Hora local de cada aeropuerto',
          style: TextStyle(
            fontSize: 11,
            color: context.clientPalette.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _timeFact(String label, String value, BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: TextStyle(
          fontSize: 11,
          color: context.clientPalette.textSecondary,
        ),
      ),
      Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
    ],
  );
}

class _AircraftDetail extends StatelessWidget {
  const _AircraftDetail({required this.leg});
  final EmptyLeg leg;
  @override
  Widget build(BuildContext context) => _Panel(
    padding: const EdgeInsets.all(13),
    child: Row(
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: context.clientPalette.surfaceSoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            Icons.flight_rounded,
            color: context.clientPalette.accent,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                leg.aircraft?.model ?? 'Aeronave',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (leg.aircraft?.category case final String category)
                Text(
                  _aircraftCategory(category),
                  style: TextStyle(color: context.clientPalette.textSecondary),
                ),
              if (leg.aircraft?.capacity case final int capacity)
                Text(
                  'Hasta $capacity pasajeros',
                  style: TextStyle(
                    color: context.clientPalette.textSecondary,
                    fontSize: 12,
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

String _aircraftCategory(String value) => switch (value.toLowerCase()) {
  'mid jet' || 'mid_jet' => 'Jet ejecutivo mediano',
  'light jet' || 'light_jet' => 'Jet ligero',
  'heavy jet' || 'heavy_jet' => 'Jet ejecutivo grande',
  _ => value,
};

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value, {this.valueColor});
  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(color: context.clientPalette.textSecondary),
        ),
        Text(
          value,
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: valueColor ?? context.clientPalette.textPrimary,
          ),
        ),
      ],
    ),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.padding});
  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => EmptyLegPanel(
    padding: padding,
    child: DefaultTextStyle.merge(
      style: TextStyle(color: context.clientPalette.textPrimary),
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
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.info_outline_rounded,
              color: context.clientPalette.accent,
            ),
            const SizedBox(width: 10),
            Expanded(child: Semantics(liveRegion: true, child: Text(text))),
          ],
        ),
        if (onRetry != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Reintentar'),
            ),
          ),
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
  Widget build(BuildContext context) {
    final parentTheme = EmptyLegDesignTokens.theme(AppTheme.darkTheme);
    return Theme(
      data: parentTheme.copyWith(
        scaffoldBackgroundColor: EmptyLegDesignTokens.background,
        appBarTheme: parentTheme.appBarTheme.copyWith(
          backgroundColor: EmptyLegDesignTokens.background,
          foregroundColor: EmptyLegDesignTokens.textPrimary,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
      ),
      child: Scaffold(
        backgroundColor: EmptyLegDesignTokens.background,
        appBar: AppBar(
          title: Text(title),
          actions: [if (action != null) action!],
        ),
        body: SafeArea(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: const [
                  EmptyLegDesignTokens.backgroundRaised,
                  EmptyLegDesignTokens.background,
                ],
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _InfoPill extends StatelessWidget {
  const _InfoPill({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = context.clientPalette;
    return Container(
      constraints: const BoxConstraints(maxWidth: 300),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: palette.surfaceSoft,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: palette.accent),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: palette.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}
