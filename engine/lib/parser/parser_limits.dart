abstract final class ParserLimits {
  /// Maximum allowed length (in UTF-16 code units) for a single proxy URI.
  static const int maxUriLength = 8192;

  /// Maximum allowed byte size for a subscription payload (2 MiB).
  static const int maxSubscriptionBytes = 2 * 1024 * 1024;

  /// Maximum allowed number of lines in a subscription payload.
  static const int maxSubscriptionLines = 5000;
}