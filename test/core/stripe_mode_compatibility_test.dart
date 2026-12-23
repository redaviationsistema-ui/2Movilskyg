import 'package:flutter_test/flutter_test.dart';
import 'package:red_sky/core/stripe_mode_compatibility.dart';

void main() {
  test('accepts only a Laravel mode matching its publishable key', () {
    expect(
      StripeModeCompatibility.matches('test', 'pk_test_example123'),
      isTrue,
    );
    expect(
      StripeModeCompatibility.matches('live', 'pk_live_example123'),
      isTrue,
    );
    expect(
      StripeModeCompatibility.matches('live', 'pk_test_example123'),
      isFalse,
    );
    expect(
      StripeModeCompatibility.matches('test', 'pk_live_example123'),
      isFalse,
    );
    expect(
      StripeModeCompatibility.matches('unknown', 'pk_test_example123'),
      isFalse,
    );
    expect(StripeModeCompatibility.matches('test', ''), isFalse);
  });
}
