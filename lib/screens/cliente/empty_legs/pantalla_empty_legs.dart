import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../models/aeropuerto.dart';
import '../../../models/empty_legs/empty_leg.dart';
import '../../../models/empty_legs/empty_leg_booking.dart';
import '../../../models/empty_legs/empty_leg_reschedule_proposal.dart';
import '../../../providers/proveedor_autenticacion.dart';
import '../../../providers/proveedor_empty_legs.dart';
import '../../../providers/proveedor_reservas_empty_legs.dart';
import '../../../widgets/selector_aeropuerto.dart';
import '../tema_cliente.dart';
import 'empty_leg_components.dart';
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
                          _CatalogHero(
                            count:
                                state.loading && legs.isEmpty
                                    ? null
                                    : legs.length,
                            isFiltered:
                                state.origin != null ||
                                state.destination != null,
                          ),
                          const SizedBox(height: 16),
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
          const SizedBox(height: 14),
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
                    'Asientos ofrecidos · ${publication?.offeredSeats ?? '—'}',
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  Text(
                    'Asientos disponibles · ${available ?? '—'}',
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
                    Text(
                      '${emptyLegDate(leg.departure, leg.origin?.timezone)}${leg.duration == null ? '' : '  ·  ${emptyLegDuration(leg.duration)}'}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Llegada · ${emptyLegDate(leg.arrival, leg.destination?.timezone)}',
                      style: TextStyle(
                        color: context.clientPalette.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const EmptyLegEyebrow('Aeronave'),
                    const SizedBox(height: 7),
                    Text(
                      leg.aircraft?.model ?? 'Información no disponible',
                      style: _title,
                    ),
                    if (leg.aircraft?.category case final String category)
                      Text(
                        category,
                        style: TextStyle(
                          color: context.clientPalette.textSecondary,
                        ),
                      ),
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
                    const EmptyLegEyebrow('Información comercial'),
                    const SizedBox(height: 5),
                    _Fact(
                      'Precio por asiento',
                      emptyLegMoney(
                        publication?.priceMinor,
                        publication?.currency,
                      ),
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
                      'Cierre de reservaciones',
                      emptyLegDate(publication?.deadline, leg.origin?.timezone),
                    ),
                    _InventorySummary(publication: publication),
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
        Text(
          label,
          style: TextStyle(color: context.clientPalette.textSecondary),
        ),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w800)),
      ],
    ),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => EmptyLegPanel(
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
    final colors = context.clientPalette;
    final parentTheme = Theme.of(context);
    return Theme(
      data: parentTheme.copyWith(
        scaffoldBackgroundColor: colors.background,
        appBarTheme: parentTheme.appBarTheme.copyWith(
          backgroundColor: colors.background,
          foregroundColor: colors.textPrimary,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
      ),
      child: Scaffold(
        backgroundColor: colors.background,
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
                colors: colors.appGradient,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _CatalogHero extends StatelessWidget {
  const _CatalogHero({required this.count, required this.isFiltered});
  final int? count;
  final bool isFiltered;

  @override
  Widget build(BuildContext context) {
    final palette = context.clientPalette;
    return Container(
      padding: const EdgeInsets.all(21),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: palette.heroGradient),
        borderRadius: BorderRadius.circular(25),
        border: Border.all(color: palette.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .16),
            blurRadius: 25,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Icon(Icons.flight_takeoff_rounded, color: palette.accent),
              const EmptyLegEyebrow('Sky Group · vuelos privados'),
            ],
          ),
          const SizedBox(height: 13),
          Text(
            'Tu próximo vuelo,\ncon una ruta extraordinaria.',
            style: TextStyle(
              color: palette.heroTextPrimary,
              fontSize: 23,
              height: 1.13,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            isFiltered
                ? 'Resultados para tus aeropuertos seleccionados.'
                : 'Lugares disponibles en vuelos de reposicionamiento seleccionados.',
            style: TextStyle(color: palette.heroTextSecondary, height: 1.35),
          ),
          const SizedBox(height: 15),
          if (count != null)
            EmptyLegStatusBadge(
              label: '$count ${count == 1 ? 'vuelo' : 'vuelos'} en esta página',
            ),
        ],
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

class _InventorySummary extends StatelessWidget {
  const _InventorySummary({required this.publication});
  final EmptyLegPublication? publication;

  @override
  Widget build(BuildContext context) {
    final value = publication;
    if (value == null) return const SizedBox.shrink();
    final inventory = value.inventory;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const EmptyLegEyebrow('Inventario'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _InventoryPill('Ofrecidos', value.offeredSeats),
              _InventoryPill('Apartados', inventory.held),
              _InventoryPill('Confirmados', inventory.confirmed),
              _InventoryPill('Disponibles', inventory.available),
            ],
          ),
        ],
      ),
    );
  }
}

class _InventoryPill extends StatelessWidget {
  const _InventoryPill(this.label, this.value);
  final String label;
  final int? value;

  @override
  Widget build(BuildContext context) {
    final colors = context.clientPalette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceSoft,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(color: colors.textSecondary, fontSize: 10),
          ),
          const SizedBox(height: 2),
          Text(
            value?.toString() ?? '—',
            style: const TextStyle(fontWeight: FontWeight.w900),
          ),
        ],
      ),
    );
  }
}
