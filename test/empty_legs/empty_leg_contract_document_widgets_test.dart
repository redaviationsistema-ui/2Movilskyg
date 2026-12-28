import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:red_sky/models/empty_legs/empty_leg_contract.dart';
import 'package:red_sky/screens/cliente/empty_legs/empty_leg_format.dart';
import 'package:red_sky/screens/cliente/empty_legs/pantalla_contrato_empty_leg.dart';

EmptyLegContractState contractState({
  Map<String, dynamic> actions = const {},
  bool? integrity = true,
  List<Map<String, dynamic>> signers = const [],
  String status = 'document_available',
  String version = '1.0.2',
}) => EmptyLegContractState.fromResponse({
  'contract_state': {
    'booking_id': 93817,
    'status': status,
    'template': {'status': 'active', 'version': version},
    'eligible': true,
    'generation_status': 'ready',
    'signature_status': 'pending',
    'actions': actions,
    'reasons': [],
    'signing_reasons': [],
    'contract_id': 4402,
    'document_available': true,
    'signed_document_available': false,
    'snapshot_integrity': integrity,
    'generated_at': '2026-12-28T16:25:00Z',
    'signed_at': null,
    'signature_signers': signers,
    'synthetic': false,
    'commercially_valid': true,
  },
});

Widget card(
  EmptyLegContractState state, {
  required VoidCallback onRefresh,
  required VoidCallback onGenerate,
  required VoidCallback onView,
  required VoidCallback onViewSigned,
  required VoidCallback onSign,
}) => MaterialApp(
  theme: ThemeData.dark(),
  home: Scaffold(
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: EmptyLegContractStatusCard(
          state: state,
          loading: false,
          generating: false,
          downloading: false,
          error: null,
          message: null,
          onRefresh: onRefresh,
          onGenerate: onGenerate,
          onView: onView,
          onViewSigned: onViewSigned,
          onSign: onSign,
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('shows one authorized primary document action', (tester) async {
    var opened = 0;
    var signed = 0;
    await tester.pumpWidget(
      card(
        contractState(actions: {'view_document': true}),
        onRefresh: () {},
        onGenerate: () {},
        onView: () => opened++,
        onViewSigned: () {},
        onSign: () => signed++,
      ),
    );
    expect(find.text('Revisar documento'), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);
    await tester.tap(find.byType(FilledButton));
    expect(opened, 1);
    expect(signed, 0);
  });

  testWidgets('uses the contract version returned by Laravel', (tester) async {
    await tester.pumpWidget(
      card(
        contractState(actions: {'generate': true}, version: '4.7.3'),
        onRefresh: () {},
        onGenerate: () {},
        onView: () {},
        onViewSigned: () {},
        onSign: () {},
      ),
    );
    expect(find.text('Versión contractual · 4.7.3'), findsOneWidget);
  });

  testWidgets('signed PDF action is selected from Laravel permissions', (
    tester,
  ) async {
    var downloaded = 0;
    await tester.pumpWidget(
      card(
        contractState(
          actions: {'download_signed_document': true},
          status: 'signed',
        ),
        onRefresh: () {},
        onGenerate: () {},
        onView: () {},
        onViewSigned: () => downloaded++,
        onSign: () {},
      ),
    );
    await tester.tap(find.text('Descargar contrato firmado'));
    expect(downloaded, 1);
  });

  testWidgets(
    'representative signs first; customer signing stays unavailable',
    (tester) async {
      var refreshes = 0;
      var signatures = 0;
      await tester.pumpWidget(
        card(
          contractState(
            actions: {'sign': true},
            signers: [
              {'role': 'representative', 'status': 'sent'},
              {'role': 'client', 'status': 'created'},
            ],
          ),
          onRefresh: () => refreshes++,
          onGenerate: () {},
          onView: () {},
          onViewSigned: () {},
          onSign: () => signatures++,
        ),
      );
      expect(
        find.text('Pendiente de firma del representante.'),
        findsOneWidget,
      );
      expect(find.text('Firmar con DocuSign'), findsNothing);
      await tester.tap(find.text('Consultar firma del representante'));
      expect(refreshes, 1);
      expect(signatures, 0);
    },
  );

  testWidgets('invalid snapshot never opens document and offers refresh', (
    tester,
  ) async {
    var refreshes = 0;
    var opened = 0;
    await tester.pumpWidget(
      card(
        contractState(actions: {'view_document': true}, integrity: false),
        onRefresh: () => refreshes++,
        onGenerate: () {},
        onView: () => opened++,
        onViewSigned: () {},
        onSign: () {},
      ),
    );
    expect(find.text('Revisar documento'), findsNothing);
    expect(find.text('Actualizar disponibilidad'), findsOneWidget);
    await tester.tap(find.text('Actualizar disponibilidad'));
    expect(refreshes, 1);
    expect(opened, 0);
  });

  testWidgets('fits narrow screens and exposes accessible status semantics', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(300, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      card(
        contractState(
          actions: {'generate': true},
          status: 'available_to_generate',
        ),
        onRefresh: () {},
        onGenerate: () {},
        onView: () {},
        onViewSigned: () {},
        onSign: () {},
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Generar contrato'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Tu anticipo')), findsNothing);
  });

  test('formats dates as Spanish local readable text', () {
    expect(
      emptyLegDate(
        DateTime.parse('2026-12-28T16:25:00Z'),
        'America/Mexico_City',
      ),
      'Lunes, 28 de diciembre de 2026 · 10:25 h · GMT−6',
    );
  });
}
