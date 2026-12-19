enum EngineErrorCode {
  invalidUri,
  inputTooLarge,
  unsupportedProtocol,
  unsupportedTransport,
  unsupportedSecurity,
  unsupportedFeature,
  missingRequiredField,
  invalidHost,
  invalidPort,
  invalidEncoding,
  invalidJson,
  emptySubscription,
  invalidConfig,
  loggingNotDisabled,
  invalidStorageKey,
  storageDecryptionFailed,
  storageCorrupted,
  storageReadFailed,
  storageWriteFailed,
  runtimeStartFailed,
  runtimeStopFailed,
  unknown,
}

class EngineException implements Exception {
  const EngineException(
    this.code, {
    this.field,
  });

  /// Standardized machine-readable error code for i18n mapping in the UI.
  final EngineErrorCode code;

  /// Optional non-sensitive schema field name (e.g. 'port', 'server').
  /// Never store raw user values, URLs, credentials, or keys here.
  final String? field;

  @override
  String toString() {
    if (field != null && field!.isNotEmpty) {
      return 'EngineException(code: ${code.name}, field: $field)';
    }
    return 'EngineException(code: ${code.name})';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is EngineException &&
            other.code == code &&
            other.field == field);
  }

  @override
  int get hashCode => Object.hash(code, field);
}