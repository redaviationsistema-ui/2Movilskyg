import 'package:flutter/material.dart';

/// Visual tokens scoped to the Empty Legs feature. These deliberately do not
/// change the client-wide theme or any other area of the application.
abstract final class EmptyLegDesignTokens {
  static const background = Color(0xFF0B141C);
  static const surface = Color(0xFF14222E);
  static const raisedSurface = Color(0xFF1B2D3B);
  static const accent = Color(0xFFC4AC7D);
  static const textPrimary = Color(0xFFD5DDE3);
  static const textSecondary = Color(0xFF8A9AA8);
  static const separator = Color(0xFF253641);
  static const confirmation = Color(0xFF519B82);
  static const warning = Color(0xFFC9A76B);
  static const error = Color(0xFFC77B78);
  static const disabled = Color(0xFF495864);

  static const radiusSmall = 12.0;
  static const radiusCard = 16.0;
  static const radiusPill = 999.0;
  static const spaceSmall = 8.0;
  static const space = 12.0;
  static const spaceLarge = 16.0;
}

class EmptyLegPanel extends StatelessWidget {
  const EmptyLegPanel({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: padding ?? const EdgeInsets.all(EmptyLegDesignTokens.spaceLarge),
    decoration: BoxDecoration(
      color: EmptyLegDesignTokens.surface,
      borderRadius: BorderRadius.circular(EmptyLegDesignTokens.radiusCard),
      border: Border.all(color: EmptyLegDesignTokens.separator),
    ),
    child: child,
  );
}

class EmptyLegGradientBody extends StatelessWidget {
  const EmptyLegGradientBody({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: EmptyLegDesignTokens.background,
    child: SafeArea(child: child),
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
      fontSize: 12,
      fontWeight: FontWeight.w600,
      letterSpacing: .2,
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(EmptyLegDesignTokens.radiusPill),
        border: Border.all(color: color.withValues(alpha: .42)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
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
    padding: EdgeInsets.all(compact ? 12 : 16),
    decoration: BoxDecoration(
      color: EmptyLegDesignTokens.raisedSurface,
      borderRadius: BorderRadius.circular(EmptyLegDesignTokens.radiusCard),
      border: Border.all(color: EmptyLegDesignTokens.separator),
    ),
    child: Row(
      children: [
        Expanded(
          child: _RouteEndpoint(
            label: 'Origen',
            city: originCity,
            code: originCode,
            align: CrossAxisAlignment.start,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Icon(
            Icons.arrow_forward_rounded,
            color: EmptyLegDesignTokens.accent,
            size: compact ? 18 : 20,
            semanticLabel: 'Trayecto hacia el destino',
          ),
        ),
        Expanded(
          child: _RouteEndpoint(
            label: 'Destino',
            city: destinationCity,
            code: destinationCode,
            align: CrossAxisAlignment.end,
          ),
        ),
      ],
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
          color: EmptyLegDesignTokens.textSecondary,
          fontSize: 11,
          fontWeight: FontWeight.w500,
        ),
      ),
      const SizedBox(height: 3),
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
          fontWeight: FontWeight.w600,
        ),
      ),
      const SizedBox(height: 3),
      Text(
        code,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: EmptyLegDesignTokens.textSecondary,
          fontSize: 11,
          letterSpacing: .4,
          fontWeight: FontWeight.w500,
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
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  )..repeat(reverse: true);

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
