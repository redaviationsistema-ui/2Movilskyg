import 'package:flutter/material.dart';

import '../tema_cliente.dart';

class EmptyLegPanel extends StatelessWidget {
  const EmptyLegPanel({super.key, required this.child, this.padding});

  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final colors = context.clientPalette;
    return Container(
      width: double.infinity,
      padding: padding ?? const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .12),
            blurRadius: 24,
            offset: const Offset(0, 9),
          ),
        ],
      ),
      child: child,
    );
  }
}

class EmptyLegGradientBody extends StatelessWidget {
  const EmptyLegGradientBody({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.clientPalette;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors.appGradient,
        ),
      ),
      child: SafeArea(child: child),
    );
  }
}

class EmptyLegEyebrow extends StatelessWidget {
  const EmptyLegEyebrow(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label.toUpperCase(),
      style: TextStyle(
        color: context.clientPalette.accent,
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.35,
      ),
    );
  }
}

class EmptyLegStatusBadge extends StatelessWidget {
  const EmptyLegStatusBadge({super.key, required this.label, this.positive});
  final String label;
  final bool? positive;

  @override
  Widget build(BuildContext context) {
    final colors = context.clientPalette;
    final color =
        positive == false ? Theme.of(context).colorScheme.error : colors.accent;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .14),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: .38)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w800,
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
  Widget build(BuildContext context) {
    final colors = context.clientPalette;
    final codeStyle = TextStyle(
      color: colors.heroTextPrimary,
      fontSize: compact ? 19 : 24,
      height: 1.05,
      fontWeight: FontWeight.w900,
      letterSpacing: .4,
    );
    final cityStyle = TextStyle(color: colors.heroTextSecondary, fontSize: 12);
    return Container(
      padding: EdgeInsets.all(compact ? 15 : 19),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: colors.heroGradient),
        borderRadius: BorderRadius.circular(19),
        border: Border.all(color: colors.border.withValues(alpha: .9)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('ORIGEN', style: _label(colors.accent)),
                const SizedBox(height: 5),
                Text(
                  originCode,
                  style: codeStyle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  originCity,
                  style: cityStyle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9),
            child: Icon(
              Icons.flight_takeoff_rounded,
              color: colors.accent,
              size: 23,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('DESTINO', style: _label(colors.accent)),
                const SizedBox(height: 5),
                Text(
                  destinationCode,
                  style: codeStyle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  destinationCity,
                  style: cityStyle,
                  textAlign: TextAlign.end,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static TextStyle _label(Color color) => TextStyle(
    color: color,
    fontSize: 9,
    fontWeight: FontWeight.w900,
    letterSpacing: 1.3,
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
    duration: const Duration(milliseconds: 1050),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.clientPalette;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final color =
            Color.lerp(
              colors.surfaceSoft,
              colors.surfaceStrong,
              _controller.value,
            )!;
        return EmptyLegPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _bar(color, 70, 12),
                  const Spacer(),
                  _bar(color, 72, 25),
                ],
              ),
              const SizedBox(height: 17),
              Row(
                children: [
                  Expanded(child: _bar(color, double.infinity, 34)),
                  const SizedBox(width: 12),
                  Expanded(child: _bar(color, double.infinity, 34)),
                ],
              ),
              const SizedBox(height: 17),
              _bar(color, 150, 16),
              const SizedBox(height: 10),
              _bar(color, 210, 12),
            ],
          ),
        );
      },
    );
  }

  Widget _bar(Color color, double width, double height) => Container(
    width: width.isInfinite ? null : width,
    height: height,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(height),
    ),
  );
}
