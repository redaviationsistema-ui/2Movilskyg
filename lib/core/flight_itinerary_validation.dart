import 'package:flutter/material.dart';

bool isCompatibleReturnFlightTime({
  required DateTime? departureDate,
  required TimeOfDay? departureTime,
  required DateTime? returnDate,
  required TimeOfDay? returnTime,
}) {
  if (departureDate == null || returnDate == null || returnTime == null) {
    return false;
  }

  final departure = DateTime(
    departureDate.year,
    departureDate.month,
    departureDate.day,
    departureTime?.hour ?? departureDate.hour,
    departureTime?.minute ?? departureDate.minute,
  );
  final returning = DateTime(
    returnDate.year,
    returnDate.month,
    returnDate.day,
    returnTime.hour,
    returnTime.minute,
  );

  return returning.isAfter(departure);
}
