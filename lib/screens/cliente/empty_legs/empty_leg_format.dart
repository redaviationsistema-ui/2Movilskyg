import 'package:intl/intl.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

bool _zonesReady = false;

class EmptyLegLocalDateTime {
  const EmptyLegLocalDateTime({
    required this.year,
    required this.month,
    required this.day,
    required this.hour,
    required this.minute,
    required this.zoneLabel,
  });

  final int year, month, day, hour, minute;
  final String zoneLabel;

  String get dateLabel {
    const weekdays = [
      'lunes',
      'martes',
      'miércoles',
      'jueves',
      'viernes',
      'sábado',
      'domingo',
    ];
    const months = [
      'enero',
      'febrero',
      'marzo',
      'abril',
      'mayo',
      'junio',
      'julio',
      'agosto',
      'septiembre',
      'octubre',
      'noviembre',
      'diciembre',
    ];
    final weekday = DateTime.utc(year, month, day).weekday;
    final capitalizedWeekday =
        '${weekdays[weekday - 1][0].toUpperCase()}${weekdays[weekday - 1].substring(1)}';
    return '$capitalizedWeekday, $day de ${months[month - 1]} de $year';
  }

  String get timeLabel =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  bool isSameLocalDay(EmptyLegLocalDateTime other) =>
      year == other.year && month == other.month && day == other.day;
}

EmptyLegLocalDateTime? emptyLegLocalDateTime(DateTime? instant, String? zone) {
  if (instant == null) return null;
  var local = instant.toUtc();
  var offsetMinutes = 0;
  var resolvedZone = 'UTC';
  final normalizedZone = zone?.trim() ?? '';
  if (normalizedZone.isNotEmpty) {
    if (!_zonesReady) {
      zones.initializeTimeZones();
      _zonesReady = true;
    }
    try {
      final zoned = tz.TZDateTime.from(instant, tz.getLocation(normalizedZone));
      local = DateTime.utc(
        zoned.year,
        zoned.month,
        zoned.day,
        zoned.hour,
        zoned.minute,
      );
      offsetMinutes = zoned.timeZoneOffset.inMinutes;
      resolvedZone = _formatOffset(offsetMinutes);
    } on tz.LocationNotFoundException {
      // Fall back to the timestamp's explicit UTC instant, never device time.
    }
  }
  return EmptyLegLocalDateTime(
    year: local.year,
    month: local.month,
    day: local.day,
    hour: local.hour,
    minute: local.minute,
    zoneLabel: resolvedZone,
  );
}

String _formatOffset(int minutes) {
  final sign = minutes < 0 ? '−' : '+';
  final absolute = minutes.abs();
  final hours = absolute ~/ 60;
  final remainder = absolute % 60;
  return remainder == 0
      ? 'GMT$sign$hours'
      : 'GMT$sign$hours:${remainder.toString().padLeft(2, '0')}';
}

String emptyLegDate(DateTime? instant, String? zone) {
  final value = emptyLegLocalDateTime(instant, zone);
  if (value == null) return '—';
  return '${value.dateLabel} · ${value.timeLabel} h · ${value.zoneLabel}';
}

String emptyLegMoney(int? minor, String? currency) {
  if (minor == null || minor < 0 || currency == null) return '—';
  if (currency != 'MXN' && currency != 'USD') {
    return '${NumberFormat.decimalPattern('en_US').format(minor)} unidades menores ($currency)';
  }
  final major = NumberFormat.decimalPattern('en_US').format(minor ~/ 100);
  final fraction = (minor % 100).toString().padLeft(2, '0');
  return '$major.$fraction $currency';
}

String emptyLegDuration(Duration? duration) {
  if (duration == null || duration.isNegative) return '—';
  final days = duration.inDays;
  final hours = duration.inHours.remainder(24);
  final minutes = duration.inMinutes.remainder(60);
  if (days > 0) {
    return '$days d $hours h ${minutes.toString().padLeft(2, '0')} min';
  }
  return '$hours h ${minutes.toString().padLeft(2, '0')} min';
}
