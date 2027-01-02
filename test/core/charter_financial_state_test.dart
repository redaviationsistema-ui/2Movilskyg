import 'package:flutter_test/flutter_test.dart';
import 'package:red_sky/core/charter_financial_state.dart';
import 'package:red_sky/core/client_workflow_status.dart';

void main() {
  group('CharterFinancialState', () {
    test('labels a completed TEST simulation without calling it paid', () {
      final state = CharterFinancialState.resolve({
        'payment_mode': 'test',
        'payment_state': 'test_simulation_completed',
        'payment_completed': true,
        'commercial_settlement': false,
      });

      expect(state?.kind, CharterFinancialStateKind.testCompleted);
      expect(state?.label, 'Pago de prueba completado');
    });

    test('ignores historical TEST completion after switching to LIVE', () {
      final state = CharterFinancialState.resolve({
        'payment_mode': 'live',
        'payment_state': 'pending',
        'payment_completed': false,
        'test_simulation': {'status': 'succeeded'},
      });

      expect(state?.kind, CharterFinancialStateKind.pending);
      expect(state?.label, 'Pago pendiente');
    });

    test('uses commercial paid state only in LIVE mode', () {
      final state = CharterFinancialState.resolve({
        'payment_mode': 'live',
        'payment_state': 'paid',
        'financial_status': 'covered',
      });

      expect(state?.kind, CharterFinancialStateKind.paid);
      expect(state?.label, 'Pagado');
    });

    test('maps processing, partial, failure, and refund states', () {
      expect(
        CharterFinancialState.resolve({'payment_state': 'processing'})?.kind,
        CharterFinancialStateKind.processing,
      );
      expect(
        CharterFinancialState.resolve({
          'payment_state': 'partially_paid',
        })?.kind,
        CharterFinancialStateKind.partial,
      );
      expect(
        CharterFinancialState.resolve({
          'payment_state': 'payment_failed',
        })?.kind,
        CharterFinancialStateKind.failed,
      );
      expect(
        CharterFinancialState.resolve({'refund_status': 'refunded'})?.kind,
        CharterFinancialStateKind.refunded,
      );
    });

    test('resolves canonical state from nested reservation and summary', () {
      expect(
        CharterFinancialState.resolve({
          'reservation': {
            'financial_summary': {
              'payment_mode': 'test',
              'payment_state': 'test_simulation_completed',
            },
          },
        })?.kind,
        CharterFinancialStateKind.testCompleted,
      );
    });

    test('shows TEST completion without advancing flight workflow', () {
      final request = {
        'workflow_status': 'contract_signed',
        'payment_mode': 'test',
        'payment_state': 'test_simulation_completed',
        'payment_completed': true,
      };

      expect(resolveClientWorkflowLabel(request), 'Pago de prueba completado');
      expect(resolveClientWorkflowStage(request), 'contract_signed');
    });
  });
}
