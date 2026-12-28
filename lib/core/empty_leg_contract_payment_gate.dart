import '../models/empty_legs/empty_leg_payment.dart';

bool emptyLegContractAllowsSettlement({
  required bool contractSigned,
  required bool availabilityFresh,
  required int bookingId,
  required EmptyLegPaymentAvailability? availability,
}) {
  if (!contractSigned || !availabilityFresh || availability == null) {
    return false;
  }
  if (availability.bookingId != bookingId ||
      !availability.isConsistent ||
      !availability.paymentsEnabled ||
      !availability.paymentsAvailable) {
    return false;
  }
  final balance = availability.actions['balance'];
  return balance != null && balance.amountMinor > 0;
}
