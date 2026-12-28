import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:red_sky/core/cliente_api.dart';
import 'package:red_sky/core/empty_leg_contract_payment_gate.dart';
import 'package:red_sky/models/empty_legs/empty_leg_contract.dart';
import 'package:red_sky/models/empty_legs/empty_leg_payment.dart';
import 'package:red_sky/services/servicio_contratos_empty_legs.dart';

void main() {
  test(
    'shows balance only after verified signature and fresh Laravel action',
    () {
      EmptyLegPaymentAvailability availability(int bookingId, Map actions) =>
          EmptyLegPaymentAvailability.fromJson({
            'booking_id': bookingId,
            'payment_mode': 'test',
            'payments_enabled': true,
            'payments_available': actions.isNotEmpty,
            'currency': 'USD',
            'actions': actions,
          });

      final balance = availability(216, {
        'balance': {'allowed': true, 'amount_minor': 850000},
      });
      expect(
        emptyLegContractAllowsSettlement(
          contractSigned: true,
          availabilityFresh: true,
          bookingId: 216,
          availability: balance,
        ),
        isTrue,
      );
      expect(
        emptyLegContractAllowsSettlement(
          contractSigned: false,
          availabilityFresh: true,
          bookingId: 216,
          availability: balance,
        ),
        isFalse,
      );
      expect(
        emptyLegContractAllowsSettlement(
          contractSigned: true,
          availabilityFresh: false,
          bookingId: 216,
          availability: balance,
        ),
        isFalse,
      );
      expect(
        emptyLegContractAllowsSettlement(
          contractSigned: true,
          availabilityFresh: true,
          bookingId: 216,
          availability: availability(216, {
            'deposit': {'allowed': true, 'amount_minor': 850000},
          }),
        ),
        isFalse,
      );
      expect(
        emptyLegContractAllowsSettlement(
          contractSigned: true,
          availabilityFresh: true,
          bookingId: 216,
          availability: availability(217, {
            'balance': {'allowed': true, 'amount_minor': 850000},
          }),
        ),
        isFalse,
      );
    },
  );

  group('EmptyLegContractState', () {
    test('reads automatic generation mode from Laravel independently of signature actions', () {
      final state = EmptyLegContractState.fromResponse({
        'contract_state': {
          'booking_id': 23,
          'status': 'available_to_generate',
          'template': {'status': 'active', 'version': 'template-returned-by-laravel'},
          'eligible': true,
          'automatic_generation': true,
          'actions': {'generate': true, 'sign': false},
          'reasons': <String>[],
        },
      });

      expect(state.automaticGeneration, isTrue);
      expect(state.actions.sign, isFalse);
    });

    test(
      'keeps signing readiness separate from contract generation blockers',
      () {
        final state = EmptyLegContractState.fromResponse({
          'contract_state': {
            'booking_id': 18,
            'status': 'document_available',
            'template': {'status': 'active', 'version': 'v1'},
            'eligible': true,
            'actions': {'view_document': true, 'sign': false},
            'reasons': <String>[],
            'signing_reasons': ['docusign_test_unavailable'],
            'document_available': true,
            'signed_document_available': false,
          },
        });

        expect(state.eligible, isTrue);
        expect(state.reasons, isEmpty);
        expect(state.signingReasons, ['docusign_test_unavailable']);
        expect(state.actions.sign, isFalse);
      },
    );

    test(
      'parses nullable fields and empty or object actions conservatively',
      () {
        final state = EmptyLegContractState.fromResponse({
          'contract_state': {
            'booking_id': '216',
            'contract_id': null,
            'contract': null,
            'status': 'template_pending',
            'eligible': true,
            'generation_status': 'not_started',
            'signature_status': 'not_started',
            'actions': <String, Object?>{},
            'reasons': ['approved_template_unavailable'],
            'document_available': false,
            'signed_document_available': false,
            'snapshot_integrity': null,
            'generated_at': null,
            'signed_at': null,
            'template': {'status': 'pending', 'version': null},
          },
        });
        expect(state.bookingId, 216);
        expect(state.templatePending, isTrue);
        expect(state.contractId, isNull);
        expect(state.actions.generate, isFalse);
        expect(state.actions.sign, isFalse);
        expect(state.generatedAt, isNull);
      },
    );

    test('maps only explicit Laravel actions and signed state', () {
      final state = EmptyLegContractState.fromResponse({
        'contract_state': {
          'booking_id': 13,
          'status': 'signed',
          'contract': {'id': 9, 'status': 'signed', 'document_version': 2},
          'template': {'status': 'approved', 'version': 'v3'},
          'actions': {
            'generate': false,
            'view_document': true,
            'download_signed_document': true,
            'sign': false,
          },
          'reasons': [],
          'document_available': true,
          'signed_document_available': true,
          'snapshot_integrity': true,
          'eligible': true,
        },
      });
      expect(state.signed, isTrue);
      expect(state.actions.viewDocument, isTrue);
      expect(state.actions.downloadSignedDocument, isTrue);
      expect(state.actions.sign, isFalse);
    });

    test('reads persisted signer order and completed DocuSign signature', () {
      final pending = EmptyLegContractState.fromResponse({
        'contract_state': {
          'booking_id': 22,
          'status': 'document_available',
          'signature_status': 'sent',
          'signature_signers': [
            {'role': 'representative', 'status': 'sent'},
            {'role': 'client', 'status': 'sent'},
          ],
          'template': {'status': 'active', 'version': 'v2'},
          'actions': {'view_document': true, 'sign': false},
          'reasons': [],
          'document_available': true,
          'signed_document_available': false,
        },
      });

      expect(pending.representativePending, isTrue);
      expect(pending.clientPending, isTrue);
      expect(pending.signed, isFalse);

      final signed = EmptyLegContractState.fromResponse({
        'contract_state': {
          'booking_id': 22,
          'status': 'signed',
          'signature_status': 'completed',
          'signature_signers': [
            {'role': 'representative', 'status': 'completed'},
            {'role': 'client', 'status': 'completed'},
          ],
          'template': {'status': 'active', 'version': 'v2'},
          'actions': {'download_signed_document': true},
          'reasons': [],
          'document_available': true,
          'signed_document_available': true,
        },
      });

      expect(signed.representativePending, isFalse);
      expect(signed.clientPending, isFalse);
      expect(signed.signed, isTrue);
    });
  });

  test('uses Empty Legs endpoints and idempotency header', () async {
    final requests = <http.Request>[];
    final api = ApiClient.forTesting(
      baseUrl: 'https://local.test/api/v1',
      httpClient: MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/contract/pdf')) {
          return http.Response.bytes(
            [37, 80, 68, 70],
            200,
            headers: {'content-type': 'application/pdf'},
          );
        }
        return http.Response(
          jsonEncode({'contract_state': _contractState()}),
          request.url.path.endsWith('/generate') ? 201 : 200,
          headers: {'content-type': 'application/json'},
        );
      }),
    )..setToken('synthetic-token');
    final service = EmptyLegContractService(api: api);

    expect((await service.state(216)).bookingId, 216);
    await service.generate(216, idempotencyKey: 'stable-key');
    expect(await service.document(216), [37, 80, 68, 70]);
    expect(requests.map((request) => request.url.path), [
      '/api/v1/client/empty-leg-bookings/216/contract',
      '/api/v1/client/empty-leg-bookings/216/contract/generate',
      '/api/v1/client/empty-leg-bookings/216/contract/pdf',
    ]);
    expect(requests[1].headers['idempotency-key'], 'stable-key');
    expect(
      requests.every(
        (request) =>
            request.headers['authorization'] == 'Bearer synthetic-token',
      ),
      isTrue,
    );
  });

  test(
    'keeps the client blocked until a representative-first DocuSign signer completes',
    () async {
      final api = ApiClient.forTesting(
        baseUrl: 'https://local.test/api/v1',
        httpClient: MockClient(
          (request) async => http.Response(
            jsonEncode({
              'signature': {
                'waiting_for_representative': true,
                'signing_url': null,
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          ),
        ),
      )..setToken('synthetic-token');

      final result = await EmptyLegContractService(
        api: api,
      ).startSignature(216);

      expect(result.waitingForRepresentative, isTrue);
      expect(result.uri, isNull);
    },
  );

  test(
    'requests a rejected-contract cancellation through Laravel idempotently',
    () async {
      final requests = <http.Request>[];
      final api = ApiClient.forTesting(
        baseUrl: 'https://local.test/api/v1',
        httpClient: MockClient((request) async {
          requests.add(request);
          return http.Response(
            jsonEncode({
              'cancellation': {
                'status': 'pending_policy',
                'financial_scope': 'test',
                'proposed_refund_minor': null,
                'refund_status': null,
              },
            }),
            request.method == 'POST' ? 201 : 200,
            headers: {'content-type': 'application/json'},
          );
        }),
      )..setToken('synthetic-token');
      final service = EmptyLegContractService(api: api);

      expect(await service.cancellation(216), {
        'status': 'pending_policy',
        'financial_scope': 'test',
        'proposed_refund_minor': null,
        'refund_status': null,
      });
      final cancellation = await service.requestCancellation(
        216,
        reason: 'El cliente rechaza los términos del contrato',
        idempotencyKey: 'stable-cancellation-key',
      );
      expect(cancellation['refund_status'], isNull);
      expect(requests.map((request) => request.url.path), [
        '/api/v1/client/empty-leg-bookings/216/cancellation',
        '/api/v1/client/empty-leg-bookings/216/cancellation-requests',
      ]);
      expect(
        requests.last.headers['idempotency-key'],
        'stable-cancellation-key',
      );
      expect(jsonDecode(requests.last.body), {
        'reason': 'El cliente rechaza los términos del contrato',
      });
    },
  );
}

Map<String, dynamic> _contractState() => {
  'booking_id': 216,
  'status': 'available_to_generate',
  'contract': null,
  'template': {'status': 'approved', 'version': 'v1'},
  'actions': {'generate': true},
  'reasons': [],
  'document_available': false,
  'signed_document_available': false,
  'eligible': true,
};
