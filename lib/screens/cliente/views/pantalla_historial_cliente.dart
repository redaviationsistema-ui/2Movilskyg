import 'package:flutter/material.dart';

import '../widgets/lista_vuelos_cliente.dart';

class ClientHistoryScreen extends StatelessWidget {
  const ClientHistoryScreen({
    super.key,
    this.showBackButton = true,
    this.onOpenSearch,
    this.onOpenEmptyLegBookings,
    this.onOpenContract,
    this.onOpenPayment,
    this.onCommercialAccessRequired,
  });

  final bool showBackButton;
  final VoidCallback? onOpenSearch;
  final VoidCallback? onOpenEmptyLegBookings;
  final ValueChanged<Map<String, dynamic>>? onOpenContract;
  final ValueChanged<Map<String, dynamic>>? onOpenPayment;
  final VoidCallback? onCommercialAccessRequired;

  @override
  Widget build(BuildContext context) {
    return ClientFlightsList(
      heading: 'Tus vuelos',
      description: 'Consulta y gestiona tus reservaciones.',
      showBackButton: showBackButton,
      onOpenSearch: onOpenSearch,
      onOpenEmptyLegBookings: onOpenEmptyLegBookings,
      onOpenContract: onOpenContract,
      onOpenPayment: onOpenPayment,
      onCommercialAccessRequired: onCommercialAccessRequired,
    );
  }
}
