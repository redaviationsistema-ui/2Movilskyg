import 'package:intl/intl.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

final _date = DateFormat('dd/MM/yyyy · HH:mm');
final _whole = NumberFormat.decimalPattern('en_US');
bool _zonesReady = false;

String emptyLegDate(DateTime? instant, String? zone) {
  if (instant == null) return '—';
  if (zone != null && zone.isNotEmpty) {
    if (!_zonesReady) {
      zones.initializeTimeZones();
      _zonesReady = true;
    }
    try {
      final local = tz.TZDateTime.from(instant, tz.getLocation(zone));
      return '${_date.format(local)} · $zone';
    } on tz.LocationNotFoundException {
      // The catalog may contain missing or legacy zone labels.
    }
  }
  return '${_date.format(instant.toUtc())} · UTC';
}

String emptyLegMoney(int? minor, String? currency) {
  if (minor == null || minor < 0 || currency == null) return '—';
  if (currency != 'MXN' && currency != 'USD') {
    return '${_whole.format(minor)} unidades menores ($currency)';
  }
  final major = _whole.format(minor ~/ 100);
  final fraction = (minor % 100).toString().padLeft(2, '0');
  return '$major.$fraction $currency';
}

String emptyLegDuration(Duration? duration) {
  if (duration == null) return '—';
  return '${duration.inHours} h ${duration.inMinutes.remainder(60)} min';
}
