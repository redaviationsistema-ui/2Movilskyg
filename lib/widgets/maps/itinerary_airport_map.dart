import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../core/config/map_config.dart';
import '../../models/aeropuerto.dart';
import '../../models/modelo_ruta.dart';
import 'airport_map_base.dart';
import 'itinerary_map_models.dart';

class ItineraryAirportMap extends StatefulWidget {
  const ItineraryAirportMap({
    super.key,
    required this.routes,
    this.airportCatalog = const [],
    this.height = MapConfig.fallbackMapHeight,
    this.enableVectorProvider = true,
    this.styleLoader,
    this.showControls = false,
    this.showRouteAnimation = false,
  });

  final List<RouteModel> routes;
  final List<Airport> airportCatalog;
  final double height;
  final bool enableVectorProvider;
  final VectorStyleLoader? styleLoader;
  final bool showControls;
  final bool showRouteAnimation;

  @override
  State<ItineraryAirportMap> createState() => _ItineraryAirportMapState();
}

class _ItineraryAirportMapState extends State<ItineraryAirportMap>
    with SingleTickerProviderStateMixin {
  final MapController _controller = MapController();
  late final AnimationController _routeAnimationController;
  double _animationSpeed = 1;
  bool _motionReduced = false;
  late final _mapEventSubscription = _controller.mapEventStream.listen((_) {
    _syncZoomFromCamera();
  });
  String _geometrySignature = '';
  String? _inputSignature;
  ItineraryMapData? _cachedData;
  bool _mapReady = false;
  double _currentZoom = MapConfig.initialZoom;

  @override
  void initState() {
    super.initState();
    _routeAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    );
    if (widget.showRouteAnimation) _routeAnimationController.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion == _motionReduced) return;
    _motionReduced = reduceMotion;
    if (reduceMotion) {
      _routeAnimationController.stop();
    } else if (widget.showRouteAnimation &&
        _routeAnimationController.value < 1) {
      _routeAnimationController.forward();
    }
  }

  ItineraryMapData get _data {
    _refreshCachedData();
    return _cachedData!;
  }

  void _refreshCachedData() {
    final signature = _inputGeometrySignature();
    if (_cachedData == null || signature != _inputSignature) {
      _inputSignature = signature;
      _cachedData = ItineraryMapData.fromRoutes(
        widget.routes,
        airportCatalog: widget.airportCatalog,
      );
    }
  }

  @override
  void didUpdateWidget(covariant ItineraryAirportMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showRouteAnimation != widget.showRouteAnimation) {
      if (widget.showRouteAnimation && !_motionReduced) {
        _routeAnimationController.forward();
      } else {
        _routeAnimationController.stop();
      }
    }
    _refreshCachedData();
    WidgetsBinding.instance.addPostFrameCallback((_) => _fitIfNeeded());
  }

  @override
  void dispose() {
    _mapReady = false;
    _routeAnimationController.dispose();
    _mapEventSubscription.cancel();
    super.dispose();
  }

  void _handleMapReady() {
    if (!mounted) return;
    _mapReady = true;
    _currentZoom = _controller.camera.zoom;
    _fitIfNeeded(force: true);
    if (mounted) {
      setState(() => _currentZoom = _controller.camera.zoom);
    }
  }

  String _inputGeometrySignature() {
    String airportSignature(Airport? airport) {
      if (airport == null) return '-';
      return '${airport.id}:${airport.iata}:${airport.icao}:'
          '${airport.lat}:${airport.lng}:${airport.name}:${airport.city}';
    }

    final routesSignature = widget.routes
        .map(
          (route) =>
              '${airportSignature(route.fromAirport)}>'
              '${airportSignature(route.toAirport)}',
        )
        .join('|');
    return '${identityHashCode(widget.airportCatalog)}:'
        '${widget.airportCatalog.length}:$routesSignature';
  }

  void _fitIfNeeded({bool force = false}) {
    if (!_mapReady || !mounted) return;
    final data = _data;
    final signature = _signature(data);
    if (!force && signature == _geometrySignature) return;
    _geometrySignature = signature;
    final points = data.allPositions;
    if (points.isEmpty) return;
    if (points.length == 1) {
      _controller.move(
        points.first,
        8.0.clamp(MapConfig.minZoom, MapConfig.maxZoom),
      );
      _syncZoomFromCamera();
      return;
    }
    _controller.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(points),
        padding: MapConfig.cameraFitPadding,
        maxZoom: MapConfig.maxFitZoom,
      ),
    );
    _syncZoomFromCamera();
  }

  void _zoomBy(double delta) {
    if (!_mapReady || !mounted) return;
    final camera = _controller.camera;
    final nextZoom =
        (camera.zoom + delta)
            .clamp(MapConfig.minZoom, MapConfig.maxZoom)
            .toDouble();
    if (nextZoom == camera.zoom) return;
    if (_controller.move(camera.center, nextZoom) && mounted) {
      setState(() => _currentZoom = _controller.camera.zoom);
    }
  }

  void _syncZoomFromCamera() {
    if (!_mapReady || !mounted) return;
    final zoom = _controller.camera.zoom;
    if (zoom == _currentZoom) return;
    setState(() => _currentZoom = zoom);
  }

  String _signature(ItineraryMapData data) {
    return data.legs
        .map(
          (leg) =>
              '${leg.origin.identity}>${leg.destination.identity}:${leg.origin.position.latitude},${leg.origin.position.longitude}:${leg.destination.position.latitude},${leg.destination.position.longitude}',
        )
        .join('|');
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final overlays = <Widget>[
      if (data.legs.isNotEmpty && widget.showRouteAnimation)
        _AnimatedRouteLayer(
          legs: data.legs,
          animation: _routeAnimationController,
          reduceMotion: reduceMotion,
        )
      else if (data.legs.isNotEmpty)
        _ItineraryPolylineLayer(legs: data.legs),
      if (data.legs.isNotEmpty) _DirectionMarkerLayer(legs: data.legs),
      if (data.airports.isNotEmpty)
        _AirportMarkerLayer(airports: data.airports),
    ];

    return Stack(
      children: [
        AirportMapBase(
          height: widget.height,
          mapController: _controller,
          overlayLayers: overlays,
          enableVectorProvider: widget.enableVectorProvider,
          styleLoader: widget.styleLoader,
          onMapReady: _handleMapReady,
        ),
        if (data.invalidLegCount > 0)
          Positioned(
            left: 10,
            top: 10,
            child: _MapWarningPill(
              label:
                  '${data.invalidLegCount} tramo${data.invalidLegCount == 1 ? '' : 's'} sin coordenadas',
            ),
          ),
        if (widget.showControls)
          Positioned(
            top: 10,
            right: 10,
            child: _MapControlDock(
              mapReady: _mapReady,
              zoom: _currentZoom,
              horizontal: widget.height < 260,
              onZoomIn: () => _zoomBy(1),
              onZoomOut: () => _zoomBy(-1),
              onCenter: () => _fitIfNeeded(force: true),
            ),
          ),
        if (widget.showRouteAnimation && data.legs.isNotEmpty && !reduceMotion)
          Positioned(
            left: 10,
            bottom: 10,
            child: _RouteAnimationControls(
              playing: _routeAnimationController.isAnimating,
              speed: _animationSpeed,
              onPlayPause: _toggleAnimation,
              onRestart: _restartAnimation,
              onSpeedChanged: _changeAnimationSpeed,
            ),
          ),
        if (widget.showRouteAnimation && data.legs.isNotEmpty)
          const Positioned(
            right: 10,
            bottom: 10,
            child: _IllustrativeAnimationBadge(),
          ),
        if (!data.hasGeometry)
          const Positioned.fill(child: _IncompleteItineraryOverlay()),
      ],
    );
  }

  void _toggleAnimation() {
    if (_routeAnimationController.isAnimating) {
      _routeAnimationController.stop();
    } else if (_routeAnimationController.value >= 1) {
      _routeAnimationController
        ..value = 0
        ..forward();
    } else {
      _routeAnimationController.forward();
    }
    setState(() {});
  }

  void _restartAnimation() {
    _routeAnimationController
      ..stop()
      ..value = 0
      ..forward();
    setState(() {});
  }

  void _changeAnimationSpeed(double speed) {
    final wasAnimating = _routeAnimationController.isAnimating;
    final progress = _routeAnimationController.value;
    setState(() => _animationSpeed = speed);
    _routeAnimationController.duration = Duration(
      milliseconds: (18000 / speed).round(),
    );
    if (wasAnimating) {
      _routeAnimationController
        ..value = progress
        ..forward();
    }
  }
}

class _MapControlDock extends StatelessWidget {
  const _MapControlDock({
    required this.mapReady,
    required this.zoom,
    required this.horizontal,
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onCenter,
  });

  final bool mapReady;
  final double zoom;
  final bool horizontal;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onCenter;

  @override
  Widget build(BuildContext context) {
    final controls = [
      _MapControlButton(
        key: const ValueKey('map-zoom-in'),
        tooltip: 'Acercar mapa',
        icon: Icons.add_rounded,
        onPressed: mapReady && zoom < MapConfig.maxZoom ? onZoomIn : null,
      ),
      _MapControlButton(
        key: const ValueKey('map-zoom-out'),
        tooltip: 'Alejar mapa',
        icon: Icons.remove_rounded,
        onPressed: mapReady && zoom > MapConfig.minZoom ? onZoomOut : null,
      ),
      _MapControlButton(
        key: const ValueKey('map-center-route'),
        tooltip: 'Centrar recorrido',
        icon: Icons.my_location_rounded,
        onPressed: mapReady ? onCenter : null,
      ),
    ];

    return Semantics(
      container: true,
      label: 'Controles del mapa',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xF20B1726),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: .16)),
        ),
        child:
            horizontal
                ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    controls[0],
                    const _MapControlSeparator(vertical: true),
                    controls[1],
                    const _MapControlSeparator(vertical: true),
                    controls[2],
                  ],
                )
                : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    controls[0],
                    const _MapControlSeparator(vertical: false),
                    controls[1],
                    const _MapControlSeparator(vertical: false),
                    controls[2],
                  ],
                ),
      ),
    );
  }
}

class _MapControlButton extends StatelessWidget {
  const _MapControlButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 48,
      height: 48,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        color: Colors.white,
        disabledColor: Colors.white38,
        icon: Icon(icon, size: 21),
      ),
    );
  }
}

class _MapControlSeparator extends StatelessWidget {
  const _MapControlSeparator({required this.vertical});

  final bool vertical;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: vertical ? 1 : 0,
      height: vertical ? 0 : 1,
      child:
          vertical
              ? VerticalDivider(
                width: 1,
                thickness: 1,
                indent: 8,
                endIndent: 8,
                color: Colors.white.withValues(alpha: .14),
              )
              : Divider(
                height: 1,
                thickness: 1,
                indent: 8,
                endIndent: 8,
                color: Colors.white.withValues(alpha: .14),
              ),
    );
  }
}

class _IncompleteItineraryOverlay extends StatelessWidget {
  const _IncompleteItineraryOverlay();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xFF071321).withValues(alpha: .84),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withValues(alpha: .12)),
          ),
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(
              'Selecciona tus aeropuertos para visualizar el recorrido.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Color(0xFFFFF8E7),
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AnimatedRouteLayer extends StatelessWidget {
  const _AnimatedRouteLayer({
    required this.legs,
    required this.animation,
    required this.reduceMotion,
  });

  final List<ItineraryMapLeg> legs;
  final Animation<double> animation;
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final progress = reduceMotion ? 1.0 : animation.value;
        final activeLegPosition = progress * legs.length;
        final activeLegIndex =
            activeLegPosition.floor().clamp(0, legs.length - 1).toInt();
        final activeLegProgress =
            progress >= 1 ? 1.0 : activeLegPosition - activeLegIndex;
        return Stack(
          children: [
            PolylineLayer(
              polylines: legs
                  .asMap()
                  .entries
                  .map(
                    (entry) => Polyline(
                      points: _pointsThrough(
                        entry.value.points,
                        (progress * legs.length - entry.key)
                            .clamp(0.0, 1.0)
                            .toDouble(),
                      ),
                      strokeWidth:
                          entry.value.isReverseDuplicate
                              ? 4.8
                              : MapConfig.routeStrokeWidth,
                      color: MapConfig.routeColor.withValues(alpha: .9),
                      borderStrokeWidth: 1.2,
                      borderColor: Colors.white.withValues(alpha: .68),
                    ),
                  )
                  .toList(growable: false),
            ),
            if (!reduceMotion && progress > 0 && legs.isNotEmpty)
              MarkerLayer(
                markers: [
                  Marker(
                    point: _pointAlong(
                      legs[activeLegIndex].points,
                      activeLegProgress,
                    ),
                    width: 38,
                    height: 38,
                    child: Transform.rotate(
                      angle: _routeBearingRadians(
                        legs[activeLegIndex].origin.position,
                        legs[activeLegIndex].destination.position,
                      ),
                      child: Container(
                        key: const ValueKey('illustrative-aircraft-marker'),
                        decoration: BoxDecoration(
                          color: const Color(0xFF101C2D),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: MapConfig.markerColor,
                            width: 1.5,
                          ),
                          boxShadow: const [
                            BoxShadow(color: Colors.black45, blurRadius: 8),
                          ],
                        ),
                        child: const Icon(
                          Icons.flight_rounded,
                          color: Color(0xFFFFF8E7),
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
          ],
        );
      },
    );
  }

  List<LatLng> _pointsThrough(List<LatLng> points, double progress) {
    if (points.length < 2 || progress >= 1) return points;
    if (progress <= 0) return [points.first];
    final segmentCount = points.length - 1;
    final scaled = progress * segmentCount;
    final fullSegments = scaled.floor().clamp(0, segmentCount).toInt();
    final result = points.take(fullSegments + 1).toList();
    if (fullSegments < segmentCount) {
      result.add(
        _lerp(
          points[fullSegments],
          points[fullSegments + 1],
          scaled - fullSegments,
        ),
      );
    }
    return result;
  }

  LatLng _pointAlong(List<LatLng> points, double progress) {
    if (points.length < 2) return points.first;
    final scaled = progress * (points.length - 1);
    final index = scaled.floor().clamp(0, points.length - 2).toInt();
    return _lerp(points[index], points[index + 1], scaled - index);
  }

  LatLng _lerp(LatLng from, LatLng to, double amount) => LatLng(
    from.latitude + (to.latitude - from.latitude) * amount,
    from.longitude + (to.longitude - from.longitude) * amount,
  );

  double _routeBearingRadians(LatLng from, LatLng to) {
    final lat1 = from.latitude * math.pi / 180;
    final lat2 = to.latitude * math.pi / 180;
    final dLon = (to.longitude - from.longitude) * math.pi / 180;
    final y = math.sin(dLon) * math.cos(lat2);
    final x =
        math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
    return math.atan2(y, x);
  }
}

class _RouteAnimationControls extends StatelessWidget {
  const _RouteAnimationControls({
    required this.playing,
    required this.speed,
    required this.onPlayPause,
    required this.onRestart,
    required this.onSpeedChanged,
  });

  final bool playing;
  final double speed;
  final VoidCallback onPlayPause;
  final VoidCallback onRestart;
  final ValueChanged<double> onSpeedChanged;

  @override
  Widget build(BuildContext context) {
    final nextSpeed = speed >= 2 ? 0.5 : speed + 0.5;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xF20B1726),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: .16)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip:
                playing
                    ? 'Pausar recorrido ilustrativo'
                    : 'Reproducir recorrido ilustrativo',
            onPressed: onPlayPause,
            color: Colors.white,
            icon: Icon(
              playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
            ),
          ),
          IconButton(
            tooltip: 'Reiniciar recorrido ilustrativo',
            onPressed: onRestart,
            color: Colors.white,
            icon: const Icon(Icons.replay_rounded),
          ),
          TextButton(
            onPressed: () => onSpeedChanged(nextSpeed),
            child: Text(
              '${speed.toStringAsFixed(speed == speed.roundToDouble() ? 0 : 1)}×',
              style: const TextStyle(
                color: MapConfig.markerColor,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _IllustrativeAnimationBadge extends StatelessWidget {
  const _IllustrativeAnimationBadge();

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xF20B1726),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: MapConfig.markerColor.withValues(alpha: .65)),
      ),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        child: Text(
          'ANIMACIÓN ILUSTRATIVA',
          style: TextStyle(
            color: Color(0xFFFFF8E7),
            fontSize: 9,
            fontWeight: FontWeight.w900,
            letterSpacing: .5,
          ),
        ),
      ),
    ),
  );
}

class _ItineraryPolylineLayer extends StatelessWidget {
  const _ItineraryPolylineLayer({required this.legs});

  final List<ItineraryMapLeg> legs;

  @override
  Widget build(BuildContext context) {
    return PolylineLayer(
      polylines:
          legs
              .map(
                (leg) => Polyline(
                  points: leg.points,
                  strokeWidth:
                      leg.isReverseDuplicate ? 4.8 : MapConfig.routeStrokeWidth,
                  color: MapConfig.routeColor.withValues(alpha: .9),
                  borderStrokeWidth: 1.2,
                  borderColor: Colors.white.withValues(alpha: .68),
                ),
              )
              .toList(),
    );
  }
}

class _AirportMarkerLayer extends StatelessWidget {
  const _AirportMarkerLayer({required this.airports});

  final List<ItineraryAirportPoint> airports;

  @override
  Widget build(BuildContext context) {
    return MarkerLayer(
      markers:
          airports
              .map(
                (airport) => Marker(
                  point: airport.position,
                  width: 76,
                  height: 44,
                  child: Tooltip(
                    message: airport.label,
                    child: Container(
                      key: ValueKey('airport-marker-${airport.identity}'),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: const Color(0xFF101C2D).withValues(alpha: .94),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: MapConfig.markerColor,
                          width: 1.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: .24),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.location_on_rounded,
                            color: MapConfig.markerColor,
                            size: 15,
                          ),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(
                              airport.code,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFFFFF8E7),
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
              .toList(),
    );
  }
}

class _DirectionMarkerLayer extends StatelessWidget {
  const _DirectionMarkerLayer({required this.legs});

  final List<ItineraryMapLeg> legs;

  @override
  Widget build(BuildContext context) {
    return MarkerLayer(
      markers:
          legs
              .map(
                (leg) => Marker(
                  point: _directionPoint(leg),
                  width: 28,
                  height: 28,
                  child: Transform.rotate(
                    angle: _bearingRadians(
                      leg.origin.position,
                      leg.destination.position,
                    ),
                    child: Container(
                      key: ValueKey('direction-marker-${leg.index}'),
                      decoration: BoxDecoration(
                        color: MapConfig.routeColor.withValues(alpha: .92),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 1),
                      ),
                      child: const Icon(
                        Icons.arrow_upward_rounded,
                        color: Colors.white,
                        size: 17,
                      ),
                    ),
                  ),
                ),
              )
              .toList(),
    );
  }

  LatLng _directionPoint(ItineraryMapLeg leg) {
    final points = leg.points;
    if (!leg.isReverseDuplicate || points.length < 3) {
      if (points.length >= 3) return points[1];
      return LatLng(
        (points.first.latitude + points.last.latitude) / 2,
        (points.first.longitude + points.last.longitude) / 2,
      );
    }

    final first = points.first;
    final control = points[1];
    final firstLength = _distance(first, control);
    final secondLength = _distance(control, points.last);
    final target = (firstLength + secondLength) * .35;
    final alongFirst = target / firstLength;
    return LatLng(
      first.latitude + (control.latitude - first.latitude) * alongFirst,
      first.longitude + (control.longitude - first.longitude) * alongFirst,
    );
  }

  double _distance(LatLng first, LatLng second) {
    final latitudeDelta = second.latitude - first.latitude;
    final longitudeDelta = second.longitude - first.longitude;
    return math.sqrt(
      latitudeDelta * latitudeDelta + longitudeDelta * longitudeDelta,
    );
  }

  double _bearingRadians(LatLng from, LatLng to) {
    final lat1 = _rad(from.latitude);
    final lat2 = _rad(to.latitude);
    final dLon = _rad(to.longitude - from.longitude);
    final y = math.sin(dLon) * math.cos(lat2);
    final x =
        math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
    return math.atan2(y, x);
  }

  double _rad(double degrees) => degrees * math.pi / 180;
}

class _MapWarningPill extends StatelessWidget {
  const _MapWarningPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFF101C2D).withValues(alpha: .94),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: MapConfig.markerColor.withValues(alpha: .65)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Text(
          label,
          style: const TextStyle(
            color: Color(0xFFFFF8E7),
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}
