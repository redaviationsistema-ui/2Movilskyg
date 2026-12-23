import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:red_sky/screens/cliente/widgets/widgets_flujo_movil_cliente.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('client bottom navigation on iPhone simulator', (tester) async {
    var selected = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: const ColoredBox(color: Color(0xFF07111D)),
          bottomNavigationBar: ClientMobileBottomNav(
            currentIndex: selected,
            onSelect: (index) => selected = index,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Inicio'), findsOneWidget);
    expect(find.text('Empty Legs'), findsOneWidget);
    expect(find.text('Reservas'), findsOneWidget);
    expect(find.text('Perfil'), findsOneWidget);
    await IntegrationTestWidgetsFlutterBinding.instance.takeScreenshot(
      'client-bottom-navigation-four-tabs',
    );
    await tester.tap(find.text('Empty Legs'));
    await tester.pumpAndSettle();
    expect(selected, 1);
    expect(tester.takeException(), isNull);
  });
}
