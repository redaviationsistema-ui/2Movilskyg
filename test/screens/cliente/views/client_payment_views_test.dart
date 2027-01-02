import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:red_sky/screens/cliente/views/client_access_payment_view.dart';
import 'package:red_sky/screens/cliente/views/client_flight_payment_view.dart';
import 'package:red_sky/screens/cliente/views/client_payment_shared_widgets.dart';

void main() {
  group('Client payment views', () {
    testWidgets('renders access payment flow in its own view', (tester) async {
      final emailController = TextEditingController(text: 'red@gmail.com');
      addTearDown(emailController.dispose);

      var primaryTapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: ClientAccessPaymentView(
            showBackButton: true,
            hasCustomBack: false,
            onBack: () {},
            commercialAccessActive: false,
            headline: 'Reactiva tu acceso comercial',
            subheadline: 'Tu acceso vencio el 29 julio 2026',
            statusCaption:
                'Completa el pago mediante Stripe para volver a cotizar y reservar vuelos.',
            amount: 'USD \$299.00',
            paymentBreakdown: const [
              PaymentBreakdownItem(
                label: 'Plan mensual',
                value: 'USD \$299.00',
              ),
            ],
            checkoutDescription: 'Checkout listo para acceso comercial.',
            checkoutStatus: 'Listo para pagar',
            paymentMethodSummaryLabel: 'Stripe Checkout externo',
            showCommercialCardPaymentOption: true,
            paymentMethod: 'link',
            cardPaymentPanel: const SizedBox.shrink(),
            linkPaymentPanel: const SizedBox.shrink(),
            onSelectCard: () {},
            onSelectLink: () {},
            inlineMessage: '',
            messageColor: Colors.green,
            emailController: emailController,
            ctaLabel: 'Continuar con Stripe',
            onPrimaryAction: () {
              primaryTapped = true;
            },
            isPrimaryEnabled: true,
            isLoading: false,
          ),
        ),
      );

      expect(find.text('Reactiva tu acceso comercial.'), findsOneWidget);
      expect(find.text('Tu acceso vencio el 29 julio 2026.'), findsOneWidget);
      expect(
        find.text(
          'Completa el pago mediante Stripe para volver a cotizar y reservar vuelos.',
        ),
        findsOneWidget,
      );
      expect(find.text('Continuar al pago'), findsOneWidget);

      await tester.tap(find.text('Continuar al pago'));
      await tester.pump();

      expect(primaryTapped, isTrue);
    });

    testWidgets('renders flight payment flow in its own view', (tester) async {
      final emailController = TextEditingController(text: 'red@gmail.com');
      addTearDown(emailController.dispose);

      var primaryTapped = false;

      await tester.pumpWidget(
        MaterialApp(
          home: ClientFlightPaymentView(
            showBackButton: true,
            hasCustomBack: false,
            onBack: () {},
            request: const <String, dynamic>{},
            route: 'Toluca -> Monterrey',
            passengerCount: '1',
            aircraftLabel: 'Learjet 45',
            departureLabel: '30/07/2026 10:00',
            paymentBreakdown: const [
              PaymentBreakdownItem(
                label: 'Total reserva',
                value: 'USD \$15990.00',
                total: true,
              ),
            ],
            checkoutDescription:
                'El cobro se completa fuera de la app en Stripe.',
            checkoutStatus: 'Listo para abrir enlace seguro',
            reservationPaymentConfirmed: true,
            waitingForReservationCheckoutReturn: false,
            submitting: false,
            paymentMethod: 'link',
            inlineMessage: '',
            messageColor: Colors.green,
            emailController: emailController,
            cardPaymentPanel: const SizedBox.shrink(),
            linkPaymentPanel: const SizedBox.shrink(),
            onSelectCard: () {},
            onSelectLink: () {},
            showTripsShortcut: true,
            onOpenTrips: () {},
            ctaLabel: 'Ir a Mis vuelos chárter',
            onPrimaryAction: () {
              primaryTapped = true;
            },
            isPrimaryEnabled: true,
            isLoading: false,
          ),
        ),
      );

      expect(find.text('Pago seguro'), findsOneWidget);
      final tripsShortcut = find.text(
        'Ir a Mis vuelos chárter',
        skipOffstage: false,
      );
      await tester.scrollUntilVisible(tripsShortcut, 200);

      await tester.tap(tripsShortcut);
      await tester.pump();

      expect(primaryTapped, isTrue);
    });

    testWidgets(
      'shows both round trip segments with their own dates and times',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: ClientFlightPaymentView(
              showBackButton: false,
              hasCustomBack: false,
              onBack: () {},
              request: {
                'trip_type': 'round_trip',
                'passengers': 5,
                'legs': [
                  {
                    'origin_icao': 'MMTO',
                    'origin_city': 'Toluca',
                    'destination_icao': 'MMTY',
                    'destination_city': 'Monterrey',
                    'departure_datetime': '2026-12-31T09:30:00',
                  },
                  {
                    'origin_icao': 'MMTY',
                    'origin_city': 'Monterrey',
                    'destination_icao': 'MMTO',
                    'destination_city': 'Toluca',
                    'departure_datetime': '2027-01-02T17:15:00',
                  },
                ],
              },
              route: 'Toluca -> Monterrey',
              passengerCount: '5',
              aircraftLabel: 'Learjet 45',
              departureLabel: '31 dic 2026',
              paymentBreakdown: const [],
              checkoutDescription: '',
              checkoutStatus: 'Pago pendiente',
              reservationPaymentConfirmed: false,
              waitingForReservationCheckoutReturn: false,
              submitting: false,
              paymentMethod: 'link',
              inlineMessage: '',
              messageColor: Colors.amber,
              emailController: controller,
              cardPaymentPanel: const SizedBox.shrink(),
              linkPaymentPanel: const SizedBox.shrink(),
              onSelectCard: () {},
              onSelectLink: () {},
              showTripsShortcut: false,
              onOpenTrips: () {},
              ctaLabel: 'Actualizar información',
              onPrimaryAction: () {},
              isPrimaryEnabled: true,
              isLoading: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Viaje redondo'), findsOneWidget);
        expect(find.text('Vuelo de ida'), findsOneWidget);
        expect(find.text('Vuelo de regreso'), findsOneWidget);
        expect(find.textContaining('31 dic 2026'), findsOneWidget);
        expect(find.textContaining('2 ene 2027'), findsOneWidget);
        expect(find.textContaining('17:15'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'expands five ordered destinations and skips repositioning legs',
      (tester) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        Map<String, dynamic> leg(int n) => {
          'origin_icao': 'M${n}TO',
          'origin_city': 'Ciudad $n',
          'destination_icao': 'M${n + 1}PR',
          'destination_city': 'Ciudad ${n + 1}',
          'departure_datetime':
              '2027-01-${(n + 1).toString().padLeft(2, '0')}T10:00:00',
        };
        await tester.pumpWidget(
          MaterialApp(
            home: ClientFlightPaymentView(
              showBackButton: false,
              hasCustomBack: false,
              onBack: () {},
              request: {
                'trip_type': 'multi_leg',
                'legs': [
                  leg(0),
                  {
                    'origin_icao': 'MMTO',
                    'destination_icao': 'MMTO',
                    'is_repositioning': true,
                  },
                  leg(1),
                  leg(2),
                  leg(3),
                  leg(4),
                ],
              },
              route: 'Itinerario multidestino',
              passengerCount: '4',
              aircraftLabel: 'Jet privado',
              departureLabel: '1 ene 2027',
              paymentBreakdown: const [],
              checkoutDescription: '',
              checkoutStatus: 'Pago pendiente',
              reservationPaymentConfirmed: false,
              waitingForReservationCheckoutReturn: false,
              submitting: false,
              paymentMethod: 'link',
              inlineMessage: '',
              messageColor: Colors.amber,
              emailController: controller,
              cardPaymentPanel: const SizedBox.shrink(),
              linkPaymentPanel: const SizedBox.shrink(),
              onSelectCard: () {},
              onSelectLink: () {},
              showTripsShortcut: false,
              onOpenTrips: () {},
              ctaLabel: 'Actualizar información',
              onPrimaryAction: () {},
              isPrimaryEnabled: true,
              isLoading: false,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Tramo 1'), findsOneWidget);
        expect(find.text('Tramo 2'), findsOneWidget);
        expect(find.text('Tramo 3'), findsNothing);
        final expand = find.text('Ver itinerario completo');
        await tester.ensureVisible(expand);
        await tester.tap(expand);
        await tester.pumpAndSettle();
        for (var n = 1; n <= 5; n++) {
          expect(find.text('Tramo $n'), findsOneWidget);
        }
        expect(find.text('MMTO'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('shows all three multi city segments after expansion', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      Map<String, dynamic> leg(String from, String to, String date) => {
        'origin_icao': from,
        'origin_city': from == 'MMTO' ? 'Toluca' : 'Monterrey',
        'destination_icao': to,
        'destination_city': to == 'MMTO' ? 'Toluca' : 'Monterrey',
        'departure_datetime': date,
      };
      await tester.pumpWidget(
        MaterialApp(
          home: ClientFlightPaymentView(
            showBackButton: false,
            hasCustomBack: false,
            onBack: () {},
            request: {
              'trip_type': 'multi_leg',
              'legs': [
                leg('MMTO', 'MMTY', '2026-12-31T08:00:00'),
                leg('MMTY', 'MMPR', '2027-01-01T12:30:00'),
                leg('MMPR', 'MMTO', '2027-01-03T19:15:00'),
              ],
            },
            route: 'Toluca -> Monterrey -> Puerto Vallarta',
            passengerCount: '3',
            aircraftLabel: 'Citation CJ3',
            departureLabel: '31 dic 2026',
            paymentBreakdown: const [],
            checkoutDescription: '',
            checkoutStatus: 'Pago pendiente',
            reservationPaymentConfirmed: false,
            waitingForReservationCheckoutReturn: false,
            submitting: false,
            paymentMethod: 'link',
            inlineMessage: '',
            messageColor: Colors.amber,
            emailController: controller,
            cardPaymentPanel: const SizedBox.shrink(),
            linkPaymentPanel: const SizedBox.shrink(),
            onSelectCard: () {},
            onSelectLink: () {},
            showTripsShortcut: false,
            onOpenTrips: () {},
            ctaLabel: 'Actualizar información',
            onPrimaryAction: () {},
            isPrimaryEnabled: true,
            isLoading: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Tramo 1'), findsOneWidget);
      expect(find.text('Tramo 2'), findsOneWidget);
      expect(find.text('Tramo 3'), findsNothing);
      final expand = find.text('Ver itinerario completo');
      await tester.ensureVisible(expand);
      await tester.tap(expand);
      await tester.pumpAndSettle();
      expect(find.text('Tramo 3'), findsOneWidget);
      expect(find.textContaining('3 ene 2027'), findsOneWidget);
      expect(find.text('Llegada'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('keeps the fixed payment action usable at a narrow width', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: ClientFlightPaymentView(
            showBackButton: false,
            hasCustomBack: false,
            onBack: () {},
            request: const {},
            route: 'Toluca -> Monterrey',
            passengerCount: '5',
            aircraftLabel: 'Learjet 45',
            departureLabel: '19 ene 2027 12:00',
            paymentBreakdown: const [],
            checkoutDescription: '',
            checkoutStatus: 'Pago pendiente',
            reservationPaymentConfirmed: false,
            waitingForReservationCheckoutReturn: false,
            submitting: false,
            paymentMethod: 'link',
            inlineMessage: '',
            messageColor: Colors.amber,
            emailController: controller,
            cardPaymentPanel: const SizedBox.shrink(),
            linkPaymentPanel: const SizedBox.shrink(),
            onSelectCard: () {},
            onSelectLink: () {},
            showTripsShortcut: false,
            onOpenTrips: () {},
            ctaLabel: 'Pagar · \$8,682.86 USD',
            onPrimaryAction: () {},
            isPrimaryEnabled: true,
            isLoading: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Pagar · \$8,682.86 USD'), findsOneWidget);
      final layoutError = tester.takeException();
      expect(layoutError, isNull, reason: layoutError?.toString());
    });
  });
}
