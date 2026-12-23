import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:red_sky/screens/cliente/widgets/widgets_flujo_movil_cliente.dart';

void main() {
  testWidgets('muestra cuatro destinos equilibrados y cambia selección', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var selected = -1;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: ClientMobileBottomNav(
            currentIndex: 0,
            onSelect: (index) => selected = index,
          ),
        ),
      ),
    );

    expect(find.text('Inicio'), findsOneWidget);
    expect(find.text('Empty Legs'), findsOneWidget);
    expect(find.text('Reservas'), findsOneWidget);
    expect(find.text('Perfil'), findsOneWidget);
    expect(find.byIcon(Icons.home_outlined), findsOneWidget);
    expect(find.byIcon(Icons.confirmation_number_outlined), findsOneWidget);
    expect(find.byIcon(Icons.calendar_month_outlined), findsOneWidget);
    expect(find.byIcon(Icons.person_outline_rounded), findsOneWidget);

    final navBackground = tester.widget<Container>(
      find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration! as BoxDecoration).color ==
                const Color(0xFF102330),
      ),
    );
    final decoration = navBackground.decoration! as BoxDecoration;
    expect(decoration.borderRadius, BorderRadius.circular(40));
    expect((decoration.border! as Border).top.color, const Color(0xFFE8BE75));
    expect((decoration.border! as Border).top.width, 1.2);

    await tester.tap(find.text('Empty Legs'));
    expect(selected, 1);
    await tester.tap(find.text('Reservas'));
    expect(selected, 2);
    expect(tester.takeException(), isNull);
  });
}
