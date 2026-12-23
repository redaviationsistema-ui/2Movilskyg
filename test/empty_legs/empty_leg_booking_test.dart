import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:red_sky/core/cliente_api.dart';
import 'package:red_sky/models/empty_legs/empty_leg.dart';
import 'package:red_sky/models/empty_legs/empty_leg_booking.dart';
import 'package:red_sky/providers/proveedor_reservas_empty_legs.dart';
import 'package:red_sky/services/servicio_reservas_empty_legs.dart';

class _Journal extends EmptyLegIntentStore {
  EmptyLegIntent? value;

  @override
  Future<EmptyLegIntent?> read() async => value;

  @override
  Future<void> write(EmptyLegIntent? intent) async => value = intent;
}

Map<String, Object?> _booking({
  int id = 42,
  String status = 'held',
  List<String> actions = const ['replace_passengers', 'cancel'],
  List<String> names = const [],
  int percentage = 50,
}) => {
  'id': id,
  'folio': 'EL-TEST',
  'quantity': 2,
  'status': status,
  'expires_at': '2040-01-01T00:00:10.000000Z',
  'currency': 'MXN',
  'unit_price_minor': 245000,
  'total_minor': 490000,
  'deposit_percent': percentage,
  'deposit_minor': 4900 * percentage,
  'balance_minor': 4900 * (100 - percentage),
  'actions': actions,
  'empty_leg': {
    'id': 9,
    'aircraft': {'model': 'Local'},
  },
  'passengers': [
    for (final (i, name) in names.indexed)
      {'position': i + 1, 'full_name': name},
  ],
};

Map<String, Object?> _receipt(
  Map<String, Object?> booking, [
  String now = '2040-01-01T00:00:00Z',
]) => {'success': true, 'booking': booking, 'server_time': now};

http.Response _json(Object json, [int status = 200]) => http.Response(
  jsonEncode(json),
  status,
  headers: {'content-type': 'application/json'},
);

EmptyLegBookingProvider _provider(_Journal journal, MockClientHandler handler) {
  final api = ApiClient.forTesting(
    baseUrl: 'https://example.test/api/v1',
    httpClient: MockClient((request) {
      expect(request.headers['authorization'], 'Bearer fixture');
      expect(request.url.path, startsWith('/api/v1/client/empty-leg'));
      expect(request.url.path, isNot(contains('pay')));
      return handler(request);
    }),
  )..setToken('fixture');
  final provider = EmptyLegBookingProvider(
    service: EmptyLegBookingService(api: api),
    store: journal,
  );
  addTearDown(provider.dispose);
  return provider;
}

void main() {
  test(
    'carga todo el historial paginado antes de resolver titularidad',
    () async {
      final requestedPages = <int>[];
      final provider = _provider(_Journal(), (request) async {
        final page = int.parse(request.url.queryParameters['page']!);
        requestedPages.add(page);
        return _json({
          'bookings': {
            'data': [_booking(id: 40 + page)],
            'current_page': page,
            'last_page': 2,
          },
        });
      });
      await provider.bindAccount('a');
      await Future.wait([provider.loadAllHistory(), provider.loadAllHistory()]);
      expect(requestedPages, [1, 2]);
      expect(provider.history.map((booking) => booking.id), [41, 42]);
      expect(provider.historyFullyLoaded, isTrue);
    },
  );

  test(
    'inventario distingue cero, ofrecidos y can_book falso con cupo disponible',
    () {
      final inventory = EmptyLegInventory.fromJson({
        'held_seats': 2,
        'confirmed_seats': 1,
        'available_seats': 0,
        'can_book': false,
      });
      expect(
        (
          inventory.held,
          inventory.confirmed,
          inventory.available,
          inventory.canBook,
        ),
        (2, 1, 0, false),
      );
      expect(
        EmptyLegInventory.fromJson({
          'available_seats': 2,
          'can_book': false,
        }).canBook,
        false,
      );
    },
  );

  test(
    'detalle deserializa folio, pasajeros, estados y anticipos pactados',
    () {
      for (final p in [0, 50, 100]) {
        final result = EmptyLegBookingDetail.fromJson(
          _receipt(_booking(percentage: p, names: ['名字', 'Éva Šimo'])),
        );
        expect(result.booking.folio, 'EL-TEST');
        expect(result.booking.amounts.depositPercent, p);
        expect(result.booking.amounts.deposit, 4900 * p);
        expect(result.booking.amounts.balance, 4900 * (100 - p));
        expect(result.booking.passengers.last.fullName, 'Éva Šimo');
        expect(result.booking.status, EmptyLegBookingStatus.held);
        expect(result.serverTime.isUtc, true);
      }
      for (final status in ['expired', 'cancelled', 'confirmed', 'completed']) {
        expect(
          EmptyLegBooking.fromJson(_booking(status: status)).status.name,
          status,
        );
      }
    },
  );

  test(
    'valida cantidad, bloquea doble pulsación y verifica detalle con reloj de servidor',
    () async {
      final gate = Completer<void>();
      final journal = _Journal();
      var posts = 0;
      final provider = _provider(journal, (request) async {
        if (request.method == 'POST') {
          posts++;
          expect(request.url.path, '/api/v1/client/empty-legs/9/bookings');
          expect(jsonDecode(request.body), {'quantity': 2});
          expect(request.headers['idempotency-key'], journal.value!.key);
          await gate.future;
          return _json(_receipt(_booking()), 201);
        }
        expect(request.url.path, '/api/v1/client/empty-leg-bookings/42');
        return _json(_receipt(_booking()));
      });
      await provider.bindAccount('a');
      expect(
        await provider.submit(legId: 9, quantity: 0, available: 3),
        isNull,
      );
      expect(
        await provider.submit(legId: 9, quantity: 4, available: 3),
        isNull,
      );
      expect(posts, 0);
      final first = provider.submit(legId: 9, quantity: 2, available: 3);
      expect(
        await provider.submit(legId: 9, quantity: 2, available: 3),
        isNull,
      );
      gate.complete();
      expect((await first)!.id, 42);
      expect(posts, 1);
      expect(journal.value, isNull);
      expect(provider.remaining.inSeconds, inInclusiveRange(8, 10));
      expect(provider.allows('cancel', 42), true);
      await provider.refreshDetail(42);
      expect(provider.remaining.inSeconds, lessThanOrEqualTo(9));
    },
  );

  test(
    'recupera timeout entre arranques con el mismo payload y detecta replay vencido',
    () async {
      final journal = _Journal();
      final keys = <String?>[];
      bool expired = true;
      int details = 0;
      Future<http.Response> handler(http.Request request) async {
        if (request.method == 'POST') {
          keys.add(request.headers['idempotency-key']);
          expect(jsonDecode(request.body), {'quantity': 2});
          if (keys.length == 1) throw TimeoutException('lost');
          return _json(_receipt(_booking()), 201);
        }
        details++;
        return _json(
          expired
              ? _receipt(
                _booking(status: 'expired', actions: []),
                '2040-01-01T00:00:15Z',
              )
              : _receipt(_booking()),
        );
      }

      final first = _provider(journal, handler);
      await first.bindAccount('a');
      expect(await first.submit(legId: 9, quantity: 2, available: 3), isNull);
      final restarted = _provider(journal, handler);
      await restarted.bindAccount('a');
      expect(
        await restarted.submit(legId: 10, quantity: 1, available: 3),
        isNull,
      );
      expect(keys, hasLength(1));
      expect((await restarted.submit())!.status, EmptyLegBookingStatus.expired);
      expect(restarted.remaining, Duration.zero);
      expect(restarted.allows('cancel', 42), false);
      expect(keys[0], keys[1]);
      expect(details, 1);
      expect(journal.value, isNull);
      expired = false;
      expect(
        await restarted.submit(legId: 9, quantity: 2, available: 3),
        isNotNull,
      );
      expect(keys[2], isNot(keys[0]));
    },
  );

  test('id conocido solo reintenta la consulta de detalle', () async {
    final journal = _Journal();
    var posts = 0;
    var reads = 0;
    final provider = _provider(journal, (request) async {
      if (request.method == 'POST') {
        posts++;
        return _json(_receipt(_booking()), 201);
      }
      if (reads++ == 0) throw TimeoutException('lost detail');
      return _json(_receipt(_booking()));
    });
    await provider.bindAccount('a');
    expect(await provider.submit(legId: 9, quantity: 2, available: 3), isNull);
    expect(journal.value!.bookingId, 42);
    expect((await provider.submit())!.id, 42);
    expect(posts, 1);
  });

  test(
    'inventario 409 se publica y conflicto de clave requiere descarte explícito',
    () async {
      final journal = _Journal();
      var posts = 0;
      final provider = _provider(journal, (request) async {
        posts++;
        return _json(
          posts == 1
              ? {
                'code': 'EMPTY_LEG_INSUFFICIENT_SEATS',
                'inventory': {'available_seats': 1, 'held_seats': 2},
              }
              : {'code': 'IDEMPOTENCY_KEY_REUSED'},
          409,
        );
      });
      await provider.bindAccount('a');
      await provider.submit(legId: 9, quantity: 2, available: 3);
      expect(provider.conflictInventory!.available, 1);
      expect(provider.createError, contains('solo queda 1 lugar'));
      expect(journal.value, isNull);
      await provider.submit(legId: 9, quantity: 2, available: 3);
      expect(provider.keyConflict, true);
      expect(journal.value, isNotNull);
      await provider.submit();
      expect(posts, 2);
      await provider.dismissKeyConflict();
      expect(journal.value, isNull);
    },
  );

  test(
    'paginación, recuperación, lista parcial, corrección y cancelación',
    () async {
      final journal = _Journal();
      var names = <String>[];
      var cancelled = false;
      var cancelRequests = 0;
      final provider = _provider(journal, (request) async {
        final path = request.url.path;
        if (path.endsWith('/passengers')) {
          names =
              (jsonDecode(request.body)['passengers'] as List)
                  .map((p) => p['full_name'] as String)
                  .toList();
        } else if (path.endsWith('/cancel')) {
          cancelled = true;
          cancelRequests++;
        } else if (request.url.queryParameters['page'] case final String page) {
          return _json({
            'bookings': {
              'data': [_booking(id: page == '1' ? 42 : 41)],
              'current_page': int.parse(page),
              'last_page': 2,
            },
          });
        }
        return _json(
          _receipt(
            _booking(
              names: names,
              status: cancelled ? 'cancelled' : 'held',
              actions: cancelled ? [] : ['replace_passengers', 'cancel'],
            ),
          ),
        );
      });
      await provider.bindAccount('a');
      await provider.loadHistory();
      expect(provider.hasMore, true);
      await provider.loadHistory(more: true);
      expect(provider.history.map((item) => item.id), [42, 41]);
      expect(provider.hasMore, false);
      await provider.refreshDetail(42);
      expect(await provider.passengers(42, ['X', 'Y', 'Z']), false);
      expect(await provider.passengers(42, ['Éva']), true);
      expect(provider.detail!.passengers.single.fullName, 'Éva');
      expect(await provider.passengers(42, ['Éva Šimo', '名字']), true);
      expect(provider.detail!.passengers.length, 2);
      expect(await provider.cancel(42), true);
      expect(await provider.cancel(42), false);
      expect(cancelRequests, 1);
      expect(provider.history.first.status, EmptyLegBookingStatus.cancelled);
      expect(provider.allows('replace_passengers', 42), false);
    },
  );

  test(
    '401 y 503 recuperables, cambio de usuario descarta datos y respuestas viejas',
    () async {
      final journal = _Journal();
      final gate = Completer<void>();
      final requested = Completer<void>();
      var calls = 0;
      final provider = _provider(journal, (request) async {
        if (++calls == 1) return _json({}, 503);
        if (calls == 2) return _json({}, 401);
        requested.complete();
        await gate.future;
        return _json(_receipt(_booking()), 201);
      });
      await provider.bindAccount('a');
      await provider.submit(legId: 9, quantity: 1, available: 2);
      expect(provider.createError, contains('no están disponibles'));
      expect(journal.value, isNotNull);
      await provider.submit();
      expect(provider.createError, contains('sesión'));
      final old = provider.submit();
      await requested.future;
      await provider.bindAccount('b');
      gate.complete();
      expect(await old, isNull);
      expect(provider.detail, isNull);
      expect(provider.pending, isNull);
      expect(journal.value, isNull);
      await provider.bindAccount(null);
      expect(provider.history, isEmpty);
    },
  );
}
