import 'package:elaraby_engine/models/models.dart';

import '../core/subscription_fetcher.dart';
import 'app_localizations.dart';

/// Exhaustive, zero-leakage mappers from [EngineErrorCode] and
/// [SubscriptionFetchErrorCode] to localized UI copy.
extension EngineErrorCodeL10n on AppLocalizations {
  String localizeEngineError(EngineErrorCode code) {
    return switch (code) {
      EngineErrorCode.invalidUri => errorInvalidUri,
      EngineErrorCode.inputTooLarge => errorInputTooLarge,
      EngineErrorCode.unsupportedProtocol => errorUnsupportedProtocol,
      EngineErrorCode.unsupportedTransport => errorUnsupportedTransport,
      EngineErrorCode.unsupportedSecurity => errorUnsupportedSecurity,
      EngineErrorCode.unsupportedFeature => errorUnsupportedFeature,
      EngineErrorCode.missingRequiredField => errorMissingRequiredField,
      EngineErrorCode.invalidHost => errorInvalidHost,
      EngineErrorCode.invalidPort => errorInvalidPort,
      EngineErrorCode.invalidEncoding => errorInvalidEncoding,
      EngineErrorCode.invalidJson => errorInvalidJson,
      EngineErrorCode.emptySubscription => errorEmptySubscription,
      EngineErrorCode.invalidConfig => errorInvalidConfig,
      EngineErrorCode.loggingNotDisabled => errorLoggingNotDisabled,
      EngineErrorCode.invalidStorageKey => errorInvalidStorageKey,
      EngineErrorCode.storageDecryptionFailed => errorStorageDecryptionFailed,
      EngineErrorCode.storageCorrupted => errorStorageCorrupted,
      EngineErrorCode.storageReadFailed => errorStorageReadFailed,
      EngineErrorCode.storageWriteFailed => errorStorageWriteFailed,
      EngineErrorCode.runtimeStartFailed => errorRuntimeStartFailed,
      EngineErrorCode.runtimeStopFailed => errorRuntimeStopFailed,
      EngineErrorCode.unknown => errorUnknown,
    };
  }

  String localizeEngineException(EngineException exception) {
    return localizeEngineError(exception.code);
  }

  String localizeFetchError(
    SubscriptionFetchErrorCode code, {
    int? statusCode,
    SubscriptionFetchStage? stage,
  }) {
    return switch (code) {
      SubscriptionFetchErrorCode.invalidUrl => errorSubscriptionInvalidUrl,
      SubscriptionFetchErrorCode.responseTooLarge => errorInputTooLarge,
      SubscriptionFetchErrorCode.fetchFailed => _localizeFetchFailed(
          statusCode: statusCode,
          stage: stage,
        ),
    };
  }

  String localizeFetchException(SubscriptionFetchException exception) {
    return localizeFetchError(
      exception.code,
      statusCode: exception.statusCode,
      stage: exception.stage,
    );
  }

  String _localizeFetchFailed({
    int? statusCode,
    SubscriptionFetchStage? stage,
  }) {
    final tag = _formatFetchDiagnosticTag(
      statusCode: statusCode,
      stage: stage,
    );
    if (tag == null) {
      return errorSubscriptionFetchFailed;
    }
    return '$errorSubscriptionFetchFailed \u2066($tag)\u2069';
  }

  String? _formatFetchDiagnosticTag({
    int? statusCode,
    SubscriptionFetchStage? stage,
  }) {
    if (statusCode != null) {
      return 'HTTP $statusCode';
    }
    if (stage == null) {
      return null;
    }
    return switch (stage) {
      SubscriptionFetchStage.dns => 'DNS',
      SubscriptionFetchStage.tcp => 'TCP',
      SubscriptionFetchStage.tls => 'TLS',
      SubscriptionFetchStage.http => 'HTTP',
    };
  }
}