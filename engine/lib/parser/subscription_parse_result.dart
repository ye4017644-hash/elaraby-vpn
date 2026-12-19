import '../models/models.dart';

class SubscriptionLineError {
  const SubscriptionLineError({
    required this.lineNumber,
    required this.code,
    this.field,
  });

  /// 1-based line number inside the resolved subscription payload.
  final int lineNumber;

  /// Standardized machine-readable error code for i18n mapping in the UI.
  final EngineErrorCode code;

  /// Optional non-sensitive schema field name (never raw line text).
  final String? field;

  @override
  String toString() {
    if (field != null && field!.isNotEmpty) {
      return 'SubscriptionLineError('
          'lineNumber: $lineNumber, '
          'code: ${code.name}, '
          'field: $field'
          ')';
    }
    return 'SubscriptionLineError(lineNumber: $lineNumber, code: ${code.name})';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is SubscriptionLineError &&
            other.lineNumber == lineNumber &&
            other.code == code &&
            other.field == field);
  }

  @override
  int get hashCode => Object.hash(lineNumber, code, field);
}

class SubscriptionParseResult {
  SubscriptionParseResult({
    List<Profile> profiles = const <Profile>[],
    List<SubscriptionLineError> errors = const <SubscriptionLineError>[],
    this.skippedDuplicates = 0,
  })  : profiles = List<Profile>.unmodifiable(profiles),
        errors = List<SubscriptionLineError>.unmodifiable(errors);

  final List<Profile> profiles;
  final List<SubscriptionLineError> errors;
  final int skippedDuplicates;

  /// Prints aggregate counts only; never includes profile names, hosts, or URIs.
  @override
  String toString() {
    return 'SubscriptionParseResult('
        'validCount: ${profiles.length}, '
        'errorCount: ${errors.length}, '
        'skippedDuplicates: $skippedDuplicates'
        ')';
  }
}