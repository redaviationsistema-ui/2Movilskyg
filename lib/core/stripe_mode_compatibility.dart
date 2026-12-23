/// Validates only the public Stripe key mode supplied by Laravel.
/// The app environment and API host never select TEST or LIVE.
class StripeModeCompatibility {
  StripeModeCompatibility._();

  static String keyMode(String publishableKey) {
    final match = RegExp(
      r'^pk_(test|live)_[A-Za-z0-9]+$',
    ).firstMatch(publishableKey.trim());
    return match?.group(1) ?? '';
  }

  static bool matches(String paymentMode, String publishableKey) =>
      const {'test', 'live'}.contains(paymentMode) &&
      keyMode(publishableKey) == paymentMode;
}
