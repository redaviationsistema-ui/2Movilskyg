import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:red_sky/screens/cliente/empty_legs/empty_leg_components.dart';

void main() {
  testWidgets('route primitive adapts to a compact passenger viewport', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final width in [320.0, 375.0, 393.0, 430.0, 768.0]) {
      tester.view.physicalSize = Size(width * 3, 1800);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EmptyLegGradientBody(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: const [
                  EmptyLegPanel(
                    child: EmptyLegRouteBanner(
                      originCode: 'MEX',
                      originCity: 'Ciudad de México',
                      destinationCode: 'CUN',
                      destinationCity: 'Cancún',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Ciudad de México'), findsOneWidget);
      expect(find.text('Cancún'), findsOneWidget);
      final outlinedCard = find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration! as BoxDecoration).border is Border &&
            ((widget.decoration! as BoxDecoration).border! as Border)
                    .top
                    .color ==
                Colors.white.withValues(alpha: .38),
      );
      expect(outlinedCard, findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'viewport width $width');
    }
  });

  testWidgets('skeleton honors the reduced motion preference', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Scaffold(body: EmptyLegSkeleton()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(EmptyLegSkeleton), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
