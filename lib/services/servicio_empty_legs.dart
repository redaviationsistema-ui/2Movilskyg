import '../core/cliente_api.dart';
import '../models/aeropuerto.dart';
import '../models/empty_legs/empty_leg.dart';

class EmptyLegService {
  EmptyLegService({ApiClient? api}) : _api = api ?? ApiClient.instance;

  final ApiClient _api;
  static const _path = '/client/empty-legs';

  Future<EmptyLegPage> list({
    int? originId,
    int? destinationId,
    int? afterId,
  }) async {
    final payload = await _api.get(
      _path,
      authenticated: true,
      query: {
        'limit': '20',
        if (originId != null) 'origin_airport_id': '$originId',
        if (destinationId != null) 'destination_airport_id': '$destinationId',
        if (afterId != null) 'after_id': '$afterId',
      },
    );
    return EmptyLegPage.fromJson(payload);
  }

  Future<EmptyLeg> detail(int id) async {
    final payload = await _api.get('$_path/$id', authenticated: true);
    final result = EmptyLeg.fromJson(payload['empty_leg']);
    if (result == null || result.id != id) {
      throw const FormatException('Invalid Empty Leg detail');
    }
    return result;
  }

  Future<List<Airport>> airports() async {
    final payload = await _api.getAirports();
    return payload
        .map(Airport.fromJson)
        .where((airport) => (airport.id ?? 0) > 0)
        .toList(growable: false);
  }
}
