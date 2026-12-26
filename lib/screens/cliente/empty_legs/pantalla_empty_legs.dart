import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../models/aeropuerto.dart';
import '../../../core/app_theme.dart';
import '../../../models/empty_legs/empty_leg.dart';
import '../../../models/empty_legs/empty_leg_booking.dart';
import '../../../models/empty_legs/empty_leg_contract.dart';
import '../../../models/empty_legs/empty_leg_payment.dart';
import '../../../models/empty_legs/empty_leg_reschedule_proposal.dart';
import '../../../providers/proveedor_autenticacion.dart';
import '../../../providers/proveedor_contratos_empty_legs.dart';
import '../../../providers/proveedor_empty_legs.dart';
import '../../../providers/proveedor_reservas_empty_legs.dart';
import '../../../providers/proveedor_pagos_empty_legs.dart';
import '../tema_cliente.dart';
import 'empty_leg_components.dart';
import 'empty_leg_format.dart';
import 'pantalla_pago_empty_leg.dart';
import 'pantalla_contrato_empty_leg.dart';
import '../views/pantalla_concierge_cliente.dart';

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
  final _reservationsScroll = ScrollController();
  final _searchController = TextEditingController();
  int _selectedCatalogTab = 0;

  @override
  void initState() {
    super.initState();
    _auth = context.read<AuthProvider>();
    _auth.addListener(_syncAccount);
    _syncAccount();
  }

  void _syncAccount() {
    final account = _clientId(_auth);
    _state.bindAccount(account);
    if (account == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _clientId(_auth) != account) return;
      final bookings = context.read<EmptyLegBookingProvider?>();
      if (bookings != null) unawaited(bookings.loadAllHistory());
    });
  }

  @override
  void dispose() {
    _auth.removeListener(_syncAccount);
    _state.dispose();
    _scroll.dispose();
    _reservationsScroll.dispose();
    _searchController.dispose();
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
                    final bookings = context.watch<EmptyLegBookingProvider?>();
                    final legs = state.legs;
                    final ownedLegIds =
                        bookings?.history
                            .map((booking) => booking.leg?.id)
                            .whereType<int>()
                            .toSet() ??
                        <int>{};
                    final availableLegs = legs
                        .where((leg) => !ownedLegIds.contains(leg.id))
                        .toList(growable: false);
                    final query = _normalizeEmptyLegSearch(
                      _searchController.text,
                    );
                    final visibleAvailableLegs = availableLegs
                        .where((leg) => _matchesEmptyLegSearch(leg, query))
                        .toList(growable: false);
                    final reservations =
                        bookings?.history ?? const <EmptyLegBooking>[];
                    final availableTab = _selectedCatalogTab == 0;
                    return Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                          child: _CatalogSegmentedControl(
                            selectedIndex: _selectedCatalogTab,
                            availableCount: availableLegs.length,
                            reservationsCount: reservations.length,
                            onChanged:
                                (index) =>
                                    setState(() => _selectedCatalogTab = index),
                          ),
                        ),
                        Expanded(
                          child: RefreshIndicator(
                            onRefresh: () async {
                              if (availableTab) {
                                await state.refresh();
                              } else if (bookings != null) {
                                await bookings.loadAllHistory();
                              }
                            },
                            child: ListView(
                              key: PageStorageKey<String>(
                                availableTab
                                    ? 'empty-legs-available'
                                    : 'empty-legs-reservations',
                              ),
                              controller:
                                  availableTab ? _scroll : _reservationsScroll,
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.fromLTRB(
                                16,
                                12,
                                16,
                                16,
                              ),
                              children: [
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 220),
                                  switchInCurve: Curves.easeOutCubic,
                                  switchOutCurve: Curves.easeInCubic,
                                  child: Column(
                                    key: ValueKey<int>(_selectedCatalogTab),
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      const SizedBox(height: 12),
                                      if (availableTab) ...[
                                        TextField(
                                          controller: _searchController,
                                          onChanged: (_) => setState(() {}),
                                          textInputAction:
                                              TextInputAction.search,
                                          decoration: InputDecoration(
                                            hintText:
                                                'Buscar ciudad, aeropuerto o aeronave',
                                            prefixIcon: const Icon(
                                              Icons.search_rounded,
                                            ),
                                            suffixIcon:
                                                _searchController.text.isEmpty
                                                    ? null
                                                    : IconButton(
                                                      tooltip:
                                                          'Limpiar búsqueda',
                                                      onPressed:
                                                          () => setState(
                                                            _searchController
                                                                .clear,
                                                          ),
                                                      icon: const Icon(
                                                        Icons.close_rounded,
                                                      ),
                                                    ),
                                            filled: true,
                                            fillColor:
                                                EmptyLegDesignTokens.background,
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                                  horizontal: 14,
                                                  vertical: 12,
                                                ),
                                            border: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(16),
                                              borderSide: BorderSide(
                                                color:
                                                    EmptyLegDesignTokens
                                                        .separator,
                                              ),
                                            ),
                                            enabledBorder: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(16),
                                              borderSide: BorderSide(
                                                color:
                                                    EmptyLegDesignTokens
                                                        .separator,
                                              ),
                                            ),
                                            focusedBorder: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(16),
                                              borderSide: BorderSide(
                                                color:
                                                    context
                                                        .clientPalette
                                                        .accent,
                                              ),
                                            ),
                                          ),
                                        ),
                                        if (state.origin != null ||
                                            state.destination != null)
                                          Wrap(
                                            spacing: 8,
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            children: [
                                              if (state.origin != null)
                                                Text(
                                                  'Desde ${_filterLabel(state.origin!)}',
                                                ),
                                              if (state.destination != null)
                                                Text(
                                                  'Hasta ${_filterLabel(state.destination!)}',
                                                ),
                                              TextButton(
                                                onPressed: () {
                                                  if (_scroll.hasClients) {
                                                    _scroll.jumpTo(0);
                                                  }
                                                  unawaited(state.setFilters());
                                                },
                                                child: const Text(
                                                  'Limpiar filtros',
                                                ),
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
                                        ],
                                        if (state.error != null)
                                          _Message(
                                            text: state.error!,
                                            onRetry: state.refresh,
                                          ),
                                        if (!state.loading &&
                                            state.error == null &&
                                            visibleAvailableLegs.isEmpty)
                                          const _CatalogEmptyState(
                                            message:
                                                'No encontramos vuelos disponibles en este momento',
                                          ),
                                        for (final leg in visibleAvailableLegs)
                                          Padding(
                                            key: ValueKey<int>(leg.id),
                                            padding: const EdgeInsets.only(
                                              bottom: 12,
                                            ),
                                            child: _FlightCard(
                                              leg: leg,
                                              onOpen: () => _showFlight(leg.id),
                                              bookings: bookings,
                                            ),
                                          ),
                                        if (state.pageError != null)
                                          _Message(
                                            text: state.pageError!,
                                            onRetry: state.loadMore,
                                          )
                                        else if (state.hasMore &&
                                            !state.loading)
                                          OutlinedButton(
                                            onPressed:
                                                state.loadingMore
                                                    ? null
                                                    : state.loadMore,
                                            child: Text(
                                              state.loadingMore
                                                  ? 'Cargando…'
                                                  : 'Cargar más vuelos',
                                            ),
                                          ),
                                      ] else ...[
                                        if (bookings?.historyError
                                            case final String error)
                                          _Message(
                                            text:
                                                'No pudimos consultar tus reservaciones. $error',
                                            onRetry: bookings?.loadAllHistory,
                                          ),
                                        if (bookings != null &&
                                            !bookings.historyFullyLoaded &&
                                            bookings.historyError == null)
                                          const Padding(
                                            padding: EdgeInsets.only(top: 24),
                                            child: Center(
                                              child:
                                                  CircularProgressIndicator(),
                                            ),
                                          ),
                                        if ((bookings == null ||
                                                bookings.historyFullyLoaded) &&
                                            reservations.isEmpty)
                                          const _CatalogEmptyState(
                                            message:
                                                'Aún no tienes reservaciones',
                                          ),
                                        if (bookings?.historyFullyLoaded ==
                                            true)
                                          for (final booking in reservations)
                                            Padding(
                                              key: ValueKey<String>(
                                                'booking-${booking.id}',
                                              ),
                                              padding: const EdgeInsets.only(
                                                bottom: 12,
                                              ),
                                              child: _Panel(
                                                borderColor:
                                                    EmptyLegDesignTokens.accent
                                                        .withValues(alpha: .3),
                                                child: _OwnBookingSummary(
                                                  booking: booking,
                                                ),
                                              ),
                                            ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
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

String _filterLabel(Airport airport) =>
    airport.iata ?? airport.icao ?? airport.name;

String _normalizeEmptyLegSearch(String value) {
  var normalized = value.trim().toLowerCase();
  const accents = {
    'á': 'a',
    'à': 'a',
    'ä': 'a',
    'é': 'e',
    'è': 'e',
    'ë': 'e',
    'í': 'i',
    'ì': 'i',
    'ï': 'i',
    'ó': 'o',
    'ò': 'o',
    'ö': 'o',
    'ú': 'u',
    'ù': 'u',
    'ü': 'u',
    'ñ': 'n',
  };
  for (final entry in accents.entries) {
    normalized = normalized.replaceAll(entry.key, entry.value);
  }
  return normalized;
}

bool _matchesEmptyLegSearch(EmptyLeg leg, String normalizedQuery) {
  if (normalizedQuery.isEmpty) return true;
  final searchable = [
    leg.origin?.city,
    leg.origin?.name,
    leg.origin?.iata,
    leg.origin?.icao,
    leg.destination?.city,
    leg.destination?.name,
    leg.destination?.iata,
    leg.destination?.icao,
    leg.aircraft?.model,
    leg.departure == null
        ? null
        : emptyLegDate(leg.departure, leg.origin?.timezone),
    leg.departure?.toIso8601String(),
    leg.arrival == null
        ? null
        : emptyLegDate(leg.arrival, leg.destination?.timezone),
  ].whereType<String>().map(_normalizeEmptyLegSearch);
  return searchable.any((value) => value.contains(normalizedQuery));
}

const _title = TextStyle(fontSize: 19, fontWeight: FontWeight.w700);

class _CatalogSegmentedControl extends StatelessWidget {
  const _CatalogSegmentedControl({
    required this.selectedIndex,
    required this.reservationsCount,
    required this.availableCount,
    required this.onChanged,
  });

  final int selectedIndex;
  final int reservationsCount;
  final int availableCount;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: EmptyLegDesignTokens.background,
      border: Border(
        bottom: BorderSide(
          color: EmptyLegDesignTokens.separator.withValues(alpha: .65),
        ),
      ),
    ),
    child: Row(
      children: [
        _CatalogSegment(
          label: 'Vuelos disponibles',
          count: availableCount,
          icon: Icons.flight_takeoff_rounded,
          selected: selectedIndex == 0,
          onTap: () => onChanged(0),
        ),
        _CatalogSegment(
          label: 'Mis reservaciones',
          count: reservationsCount,
          icon: Icons.bookmark_border_rounded,
          selected: selectedIndex == 1,
          onTap: () => onChanged(1),
        ),
      ],
    ),
  );
}

class _CatalogSegment extends StatelessWidget {
  const _CatalogSegment({
    required this.label,
    required this.count,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.fromLTRB(5, 10, 5, 8),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color:
                    selected
                        ? context.clientPalette.accent
                        : Colors.transparent,
                width: 2,
              ),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 15,
                color:
                    selected
                        ? context.clientPalette.accent
                        : context.clientPalette.textSecondary,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color:
                        selected
                            ? context.clientPalette.accent
                            : context.clientPalette.textSecondary,
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                '$count',
                style: TextStyle(
                  color:
                      selected
                          ? context.clientPalette.accent
                          : context.clientPalette.textSecondary,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _CatalogEmptyState extends StatelessWidget {
  const _CatalogEmptyState({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 20),
    child: Column(
      children: [
        Icon(
          Icons.flight_outlined,
          size: 30,
          color: context.clientPalette.accent.withValues(alpha: .8),
        ),
        const SizedBox(height: 10),
        Text(
          message,
          textAlign: TextAlign.center,
          style: TextStyle(color: context.clientPalette.textSecondary),
        ),
      ],
    ),
  );
}

class _FlightCard extends StatelessWidget {
  const _FlightCard({
    required this.leg,
    required this.onOpen,
    required this.bookings,
  });
  final EmptyLeg leg;
  final VoidCallback onOpen;
  final EmptyLegBookingProvider? bookings;

  @override
  Widget build(BuildContext context) {
    final publication = leg.publication;
    final inventory = publication?.inventory;
    final available = inventory?.available;
    final canBook = inventory?.canBook == true && (available ?? 0) > 0;
    final ownedBookings =
        bookings?.history
            .where((booking) => booking.leg?.id == leg.id)
            .toList(growable: false) ??
        const <EmptyLegBooking>[];
    final ownershipReady = bookings == null || bookings!.historyFullyLoaded;
    final availabilityLabel =
        publication?.availabilityLabel(availableSeats: available) ??
        'Disponibilidad no confirmada';
    String city(EmptyLegAirport? airport) =>
        airport?.city ?? airport?.name ?? 'Ciudad no disponible';
    String code(EmptyLegAirport? airport) =>
        airport?.icao ?? airport?.iata ?? '—';
    final palette = context.clientPalette;
    if (ownedBookings.isEmpty) {
      final departure = emptyLegLocalDateTime(
        leg.departure,
        leg.origin?.timezone,
      );
      final arrival = emptyLegLocalDateTime(
        leg.arrival,
        leg.destination?.timezone,
      );
      final deadline = publication?.deadline;
      final closingSoon =
          deadline != null &&
          deadline.isAfter(DateTime.now().toUtc()) &&
          deadline.difference(DateTime.now().toUtc()) <=
              const Duration(hours: 24);
      final dateLabel =
          departure == null
              ? 'Fecha no disponible'
              : '${departure.day} ${_shortMonth(departure.month)}';
      final availableLabel =
          available == null
              ? availabilityLabel
              : '$available ${available == 1 ? 'asiento' : 'asientos'}';
      return _Panel(
        padding: const EdgeInsets.all(15),
        borderColor: EmptyLegDesignTokens.accent.withValues(alpha: .3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(
                  Icons.calendar_today_rounded,
                  size: 14,
                  color: palette.textSecondary,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    dateLabel,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                EmptyLegStatusBadge(
                  label: ownershipReady ? availableLabel : 'Consultando…',
                  positive:
                      !ownershipReady || available == null
                          ? null
                          : canBook
                          ? true
                          : publication?.availabilityStatus == 'sold_out' ||
                              publication?.availabilityStatus == 'cancelled'
                          ? false
                          : null,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: _AvailableAirport(
                    city: city(leg.origin),
                    code: code(leg.origin),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                  child: SizedBox(
                    width: 52,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        const Divider(color: EmptyLegDesignTokens.separator),
                        Container(
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            color: EmptyLegDesignTokens.raisedSurface,
                            shape: BoxShape.circle,
                            border: Border.all(color: palette.border),
                          ),
                          child: Icon(
                            Icons.flight_rounded,
                            size: 15,
                            color: palette.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: _AvailableAirport(
                    city: city(leg.destination),
                    code: code(leg.destination),
                    alignEnd: true,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _AvailableTime(label: 'Salida', value: departure),
                ),
                Text(
                  emptyLegDuration(leg.duration),
                  style: TextStyle(color: palette.textSecondary, fontSize: 11),
                ),
                Expanded(
                  child: _AvailableTime(
                    label:
                        'Llegada${departure != null && arrival != null && !departure.isSameLocalDay(arrival) ? ' · +1 día' : ''}',
                    value: arrival,
                    alignEnd: true,
                  ),
                ),
              ],
            ),
            if (leg.aircraft?.model case final String model) ...[
              const SizedBox(height: 9),
              Row(
                children: [
                  Icon(
                    Icons.airplanemode_active_rounded,
                    size: 14,
                    color: palette.textSecondary,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      model,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (closingSoon)
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Row(
                  children: [
                    Icon(
                      Icons.schedule_rounded,
                      size: 13,
                      color: palette.accent,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        'Reservaciones cierran pronto · ${emptyLegDate(deadline, leg.origin?.timezone)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.accent,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 9),
              child: Divider(height: 1, color: EmptyLegDesignTokens.separator),
            ),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${emptyLegMoney(publication?.priceMinor, publication?.currency)} / asiento',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.accent,
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        'Anticipo ${publication?.depositPercent == null ? '—' : '${publication!.depositPercent}%'}',
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 11),
                    visualDensity: VisualDensity.compact,
                    backgroundColor: palette.accent,
                    foregroundColor: palette.textOnAccent,
                  ),
                  onPressed: onOpen,
                  icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                  label: const Text('Ver vuelo'),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return _Panel(
      borderColor: EmptyLegDesignTokens.accent.withValues(alpha: .3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (ownedBookings.isEmpty) ...[
            Wrap(
              spacing: 8,
              runSpacing: 7,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const EmptyLegEyebrow('Vuelo disponible'),
                if (!ownershipReady)
                  const EmptyLegStatusBadge(label: 'Consultando tus viajes'),
                if (ownershipReady && available != null)
                  EmptyLegStatusBadge(
                    label: availabilityLabel,
                    positive:
                        publication?.availabilityStatus == 'sold_out'
                            ? false
                            : canBook
                            ? true
                            : null,
                  ),
                if (ownershipReady && available == null)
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
            EmptyLegFlightSchedule(
              departure: leg.departure,
              arrival: leg.arrival,
              originTimezone: leg.origin?.timezone,
              destinationTimezone: leg.destination?.timezone,
              duration: leg.duration,
            ),
            if (leg.aircraft?.model case final String model) ...[
              const SizedBox(height: 10),
              _InfoPill(icon: Icons.airplanemode_active_rounded, label: model),
            ],
            const SizedBox(height: 14),
          ] else
            for (final booking in ownedBookings) ...[
              _OwnBookingSummary(
                key: ValueKey<int>(booking.id),
                booking: booking,
              ),
              if (booking != ownedBookings.last)
                const Divider(
                  height: 20,
                  color: EmptyLegDesignTokens.separator,
                ),
            ],
          if (ownedBookings.isEmpty && ownershipReady) ...[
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
              EmptyLegDeadlineSummary(
                label: 'Cierre de reservaciones',
                instant: publication?.deadline,
                timezone: leg.origin?.timezone,
              ),
            ],
          ],
          if (ownedBookings.isEmpty) ...[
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
        ],
      ),
    );
  }
}

class _AvailableAirport extends StatelessWidget {
  const _AvailableAirport({
    required this.city,
    required this.code,
    this.alignEnd = false,
  });

  final String city;
  final String code;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment:
        alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
    children: [
      Text(
        city,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: alignEnd ? TextAlign.end : TextAlign.start,
        style: TextStyle(
          color: context.clientPalette.textPrimary,
          fontSize: 15,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 2),
      Text(
        code,
        style: TextStyle(
          color: context.clientPalette.accent,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 1,
        ),
      ),
    ],
  );
}

class _AvailableTime extends StatelessWidget {
  const _AvailableTime({
    required this.label,
    required this.value,
    this.alignEnd = false,
  });

  final String label;
  final EmptyLegLocalDateTime? value;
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
      const SizedBox(height: 2),
      Text(
        value?.timeLabel ?? '—',
        style: TextStyle(
          color: context.clientPalette.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w800,
        ),
      ),
      Text(
        value?.zoneLabel ?? 'Zona no disponible',
        style: TextStyle(
          color: context.clientPalette.textSecondary,
          fontSize: 9,
        ),
      ),
    ],
  );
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
                    EmptyLegFlightSchedule(
                      departure: leg.departure,
                      arrival: leg.arrival,
                      originTimezone: leg.origin?.timezone,
                      destinationTimezone: leg.destination?.timezone,
                      duration: leg.duration,
                    ),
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
                    EmptyLegDeadlineSummary(
                      label: 'Cierre de reservaciones',
                      instant: publication?.deadline,
                      timezone: leg.origin?.timezone,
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
  const _Panel({required this.child, this.padding, this.borderColor});
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) => EmptyLegPanel(
    padding: padding,
    borderColor: borderColor,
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
          centerTitle: true,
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
