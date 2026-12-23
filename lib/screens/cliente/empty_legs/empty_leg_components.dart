import 'package:flutter/material.dart';
import 'empty_leg_format.dart';

/// Visual tokens scoped to the Empty Legs feature. These deliberately do not
/// change the client-wide theme or any other area of the application.
abstract final class EmptyLegDesignTokens {
  static const background = Color(0xFF07121D);
  static const backgroundRaised = Color(0xFF0B1A28);
  static const surface = Color(0xFF102438);
  static const raisedSurface = Color(0xFF17334A);
  static const accent = Color(0xFFE0B86E);
  static const accentHighlight = Color(0xFFFFE6A8);
  static const textPrimary = Color(0xFFF5F6F4);
  static const textSecondary = Color(0xFFB8C5D0);
  static const textQuiet = Color(0xFF8EA0AF);
  static const separator = Color(0x335C7690);
  static const confirmation = Color(0xFF5AB996);
  static const warning = Color(0xFFE8BD72);
  static const error = Color(0xFFE18D88);
  static const disabled = Color(0xFF617181);
  static const scrim = Color(0xCC030A11);

  static const radiusSmall = 10.0;
  static const radiusMedium = 16.0;
  static const radiusCard = 22.0;
  static const radiusHero = 28.0;
  static const radiusPill = 999.0;
  static const space2 = 4.0;
  static const spaceSmall = 8.0;
  static const space = 12.0;
  static const spaceMedium = 20.0;
  static const spaceLarge = 24.0;
  static const contentMaxWidth = 640.0;

  static const display = TextStyle(
    fontSize: 32,
    height: 1.08,
    fontWeight: FontWeight.w700,
    letterSpacing: -.8,
  );
  static const headline = TextStyle(
    fontSize: 24,
    height: 1.15,
    fontWeight: FontWeight.w700,
    letterSpacing: -.35,
  );
  static const title = TextStyle(
    fontSize: 18,
    height: 1.25,
    fontWeight: FontWeight.w700,
    letterSpacing: -.15,
  );
  static const body = TextStyle(fontSize: 14, height: 1.45);
  static const caption = TextStyle(fontSize: 12, height: 1.35);

  static ThemeData theme(ThemeData base) {
    final colorScheme = base.colorScheme.copyWith(
      primary: accent,
      secondary: accent,
      surface: surface,
      onPrimary: background,
      onSecondary: background,
      onSurface: textPrimary,
      error: error,
    );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radiusMedium),
    );
    return base.copyWith(
      colorScheme: colorScheme,
      scaffoldBackgroundColor: background,
      dividerColor: separator,
      textTheme: base.textTheme.apply(
        bodyColor: textPrimary,
        displayColor: textPrimary,
      ),
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: background,
        foregroundColor: textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: const TextStyle(
          color: textPrimary,
          fontSize: 19,
          fontWeight: FontWeight.w700,
          letterSpacing: -.25,
        ),
      ),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        filled: true,
        fillColor: backgroundRaised,
        labelStyle: const TextStyle(color: textSecondary),
        hintStyle: const TextStyle(color: textQuiet),
        helperStyle: const TextStyle(color: textSecondary),
        errorStyle: const TextStyle(color: error, height: 1.25),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMedium),
          borderSide: const BorderSide(color: separator),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMedium),
          borderSide: const BorderSide(color: separator),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMedium),
          borderSide: const BorderSide(color: accent, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMedium),
          borderSide: const BorderSide(color: error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radiusMedium),
          borderSide: const BorderSide(color: error, width: 1.4),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: background,
          disabledBackgroundColor: disabled.withValues(alpha: .35),
          disabledForegroundColor: textSecondary,
          minimumSize: const Size(48, 52),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          shape: shape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textPrimary,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
          side: const BorderSide(color: separator),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          shape: shape,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accentHighlight,
          minimumSize: const Size(48, 44),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
          shape: shape,
        ),
      ),
      snackBarTheme: base.snackBarTheme.copyWith(
        backgroundColor: raisedSurface,
        contentTextStyle: const TextStyle(color: textPrimary, fontSize: 14),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMedium),
        ),
      ),
    );
  }
}

class EmptyLegPanel extends StatelessWidget {
  const EmptyLegPanel({
    super.key,
    required this.child,
    this.padding,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween<double>(begin: .97, end: 1),
    duration:
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 280),
    curve: Curves.easeOutCubic,
    child: Container(
      width: double.infinity,
      padding: padding ?? const EdgeInsets.all(EmptyLegDesignTokens.spaceLarge),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            EmptyLegDesignTokens.raisedSurface,
            EmptyLegDesignTokens.surface,
          ],
        ),
        borderRadius: BorderRadius.circular(EmptyLegDesignTokens.radiusCard),
        border: Border.all(
          color: borderColor ?? Colors.white.withValues(alpha: .38),
          width: borderColor == null ? 1.2 : 1.1,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x26000000),
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: child,
    ),
    builder:
        (context, scale, child) => Opacity(
          opacity: scale.clamp(0, 1),
          child: Transform.scale(scale: scale, child: child),
        ),
  );
}

class EmptyLegGradientBody extends StatelessWidget {
  const EmptyLegGradientBody({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Theme(
    data: EmptyLegDesignTokens.theme(Theme.of(context)),
    child: DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0, .58, 1],
          colors: [
            EmptyLegDesignTokens.backgroundRaised,
            EmptyLegDesignTokens.background,
            EmptyLegDesignTokens.background,
          ],
        ),
      ),
      child: SafeArea(child: child),
    ),
  );
}

class EmptyLegEyebrow extends StatelessWidget {
  const EmptyLegEyebrow(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) => Text(
    label,
    style: const TextStyle(
      color: EmptyLegDesignTokens.accent,
      fontSize: 10,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.15,
    ),
  );
}

class EmptyLegStatusBadge extends StatelessWidget {
  const EmptyLegStatusBadge({super.key, required this.label, this.positive});
  final String label;
  final bool? positive;

  @override
  Widget build(BuildContext context) {
    final color = switch (positive) {
      true => EmptyLegDesignTokens.confirmation,
      false => EmptyLegDesignTokens.error,
      null => EmptyLegDesignTokens.warning,
    };
    final icon = switch (positive) {
      true => Icons.check_circle_rounded,
      false => Icons.info_rounded,
      null => Icons.schedule_rounded,
    };
    return Semantics(
      label: label,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(EmptyLegDesignTokens.radiusPill),
          border: Border.all(color: color.withValues(alpha: .28)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  height: 1.15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class EmptyLegRouteBanner extends StatelessWidget {
  const EmptyLegRouteBanner({
    super.key,
    required this.originCode,
    required this.originCity,
    required this.destinationCode,
    required this.destinationCity,
    this.compact = false,
  });

  final String originCode;
  final String originCity;
  final String destinationCode;
  final String destinationCity;
  final bool compact;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.all(compact ? 14 : 19),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF1B3A50), EmptyLegDesignTokens.raisedSurface],
      ),
      borderRadius: BorderRadius.circular(EmptyLegDesignTokens.radiusCard),
      border: Border.all(color: Colors.white.withValues(alpha: .24)),
    ),
    child: Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _RouteEndpoint(
                label: 'ORIGEN',
                city: originCity,
                code: originCode,
                align: CrossAxisAlignment.start,
              ),
            ),
            Expanded(
              child: _RouteEndpoint(
                label: 'DESTINO',
                city: destinationCity,
                code: destinationCode,
                align: CrossAxisAlignment.end,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _RouteDot(color: EmptyLegDesignTokens.accent),
            const SizedBox(width: 7),
            Expanded(
              child: Row(
                children: [
                  for (var index = 0; index < 13; index++) ...[
                    Expanded(
                      child: Container(
                        height: 1,
                        color: Colors.white.withValues(alpha: .12),
                      ),
                    ),
                    if (index < 12) const SizedBox(width: 4),
                  ],
                ],
              ),
            ),
            Container(
              width: compact ? 30 : 34,
              height: compact ? 30 : 34,
              decoration: BoxDecoration(
                color: EmptyLegDesignTokens.accent.withValues(alpha: .13),
                shape: BoxShape.circle,
                border: Border.all(
                  color: EmptyLegDesignTokens.accent.withValues(alpha: .35),
                ),
              ),
              child: Icon(
                Icons.flight_rounded,
                size: compact ? 16 : 18,
                color: EmptyLegDesignTokens.accentHighlight,
                semanticLabel: 'Trayecto aéreo',
              ),
            ),
            Expanded(
              child: Row(
                children: [
                  for (var index = 0; index < 13; index++) ...[
                    Expanded(
                      child: Container(
                        height: 1,
                        color: Colors.white.withValues(alpha: .12),
                      ),
                    ),
                    if (index < 12) const SizedBox(width: 4),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 7),
            _RouteDot(color: EmptyLegDesignTokens.textQuiet),
          ],
        ),
      ],
    ),
  );
}

class EmptyLegFlightSchedule extends StatelessWidget {
  const EmptyLegFlightSchedule({
    super.key,
    required this.departure,
    required this.arrival,
    required this.originTimezone,
    required this.destinationTimezone,
    required this.duration,
  });

  final DateTime? departure, arrival;
  final String? originTimezone, destinationTimezone;
  final Duration? duration;

  @override
  Widget build(BuildContext context) {
    final start = emptyLegLocalDateTime(departure, originTimezone);
    final end = emptyLegLocalDateTime(arrival, destinationTimezone);
    final sameDay = start != null && end != null && start.isSameLocalDay(end);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (sameDay)
          Text(
            start.dateLabel,
            style: const TextStyle(
              color: EmptyLegDesignTokens.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          )
        else if (start != null || end != null)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (start != null)
                Expanded(
                  child: _ScheduleDate(label: 'SALIDA', date: start.dateLabel),
                ),
              if (end != null)
                Expanded(
                  child: _ScheduleDate(
                    label: start != null ? 'LLEGADA · OTRO DÍA' : 'LLEGADA',
                    date: end.dateLabel,
                    alignEnd: true,
                  ),
                ),
            ],
          ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: _ScheduleTime(label: 'Salida', value: start)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Icon(
                Icons.flight_rounded,
                color: EmptyLegDesignTokens.accent,
                size: 18,
                semanticLabel: 'Vuelo',
              ),
            ),
            Expanded(
              child: _ScheduleTime(
                label: 'Llegada',
                value: end,
                alignEnd: true,
              ),
            ),
          ],
        ),
        const SizedBox(height: 9),
        Center(
          child: Text(
            emptyLegDuration(duration),
            style: const TextStyle(
              color: EmptyLegDesignTokens.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class EmptyLegDeadlineSummary extends StatelessWidget {
  const EmptyLegDeadlineSummary({
    super.key,
    required this.label,
    required this.instant,
    required this.timezone,
  });

  final String label;
  final DateTime? instant;
  final String? timezone;

  @override
  Widget build(BuildContext context) {
    final value = emptyLegLocalDateTime(instant, timezone);
    if (value == null) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      decoration: BoxDecoration(
        color: EmptyLegDesignTokens.warning.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(EmptyLegDesignTokens.radiusMedium),
        border: Border.all(
          color: EmptyLegDesignTokens.warning.withValues(alpha: .18),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.event_available_rounded,
            color: EmptyLegDesignTokens.warning,
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: EmptyLegDesignTokens.textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  value.dateLabel,
                  style: const TextStyle(
                    color: EmptyLegDesignTokens.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${value.timeLabel} h · ${value.zoneLabel}',
                  style: const TextStyle(
                    color: EmptyLegDesignTokens.warning,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ScheduleDate extends StatelessWidget {
  const _ScheduleDate({
    required this.label,
    required this.date,
    this.alignEnd = false,
  });
  final String label, date;
  final bool alignEnd;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment:
        alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(
          color: EmptyLegDesignTokens.textQuiet,
          fontSize: 9,
          fontWeight: FontWeight.w800,
          letterSpacing: .75,
        ),
      ),
      const SizedBox(height: 3),
      Text(
        date,
        textAlign: alignEnd ? TextAlign.end : TextAlign.start,
        style: const TextStyle(
          color: EmptyLegDesignTokens.textSecondary,
          fontSize: 11,
          height: 1.3,
        ),
      ),
    ],
  );
}

class _ScheduleTime extends StatelessWidget {
  const _ScheduleTime({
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
        style: const TextStyle(
          color: EmptyLegDesignTokens.textQuiet,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: 2),
      Text(
        value?.timeLabel ?? '—',
        maxLines: 1,
        softWrap: false,
        style: const TextStyle(
          color: EmptyLegDesignTokens.textPrimary,
          fontSize: 24,
          height: 1.1,
          fontWeight: FontWeight.w700,
          letterSpacing: -.3,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
      const SizedBox(height: 3),
      Text(
        value?.zoneLabel ?? 'Zona local no disponible',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: EmptyLegDesignTokens.accentHighlight,
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
    ],
  );
}

class _RouteDot extends StatelessWidget {
  const _RouteDot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 8,
    height: 8,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      boxShadow: [BoxShadow(color: color.withValues(alpha: .4), blurRadius: 8)],
    ),
  );
}

class _RouteEndpoint extends StatelessWidget {
  const _RouteEndpoint({
    required this.label,
    required this.city,
    required this.code,
    required this.align,
  });

  final String label;
  final String city;
  final String code;
  final CrossAxisAlignment align;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: align,
    children: [
      Text(
        label,
        style: const TextStyle(
          color: EmptyLegDesignTokens.textQuiet,
          fontSize: 9,
          fontWeight: FontWeight.w800,
          letterSpacing: .85,
        ),
      ),
      const SizedBox(height: 5),
      Text(
        city,
        textAlign:
            align == CrossAxisAlignment.end ? TextAlign.end : TextAlign.start,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: EmptyLegDesignTokens.textPrimary,
          fontSize: 15,
          height: 1.15,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        code,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: EmptyLegDesignTokens.accentHighlight,
          fontSize: 11,
          letterSpacing: .8,
          fontWeight: FontWeight.w800,
        ),
      ),
    ],
  );
}

class EmptyLegSkeleton extends StatefulWidget {
  const EmptyLegSkeleton({super.key});

  @override
  State<EmptyLegSkeleton> createState() => _EmptyLegSkeletonState();
}

class _EmptyLegSkeletonState extends State<EmptyLegSkeleton>
    with SingleTickerProviderStateMixin {
  bool _reduceMotion = false;
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  )..repeat(reverse: true);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion == _reduceMotion) return;
    _reduceMotion = reduceMotion;
    if (reduceMotion) {
      _controller.stop();
    } else {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (context, _) {
      final color =
          Color.lerp(
            EmptyLegDesignTokens.surface,
            EmptyLegDesignTokens.raisedSurface,
            _controller.value,
          )!;
      return EmptyLegPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _bar(color, 70, 10),
                const Spacer(),
                _bar(color, 66, 22),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(child: _bar(color, double.infinity, 30)),
                const SizedBox(width: 12),
                Expanded(child: _bar(color, double.infinity, 30)),
              ],
            ),
            const SizedBox(height: 14),
            _bar(color, 150, 13),
            const SizedBox(height: 9),
            _bar(color, 210, 10),
          ],
        ),
      );
    },
  );

  Widget _bar(Color color, double width, double height) => Container(
    width: width.isInfinite ? null : width,
    height: height,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(height),
    ),
  );
}
