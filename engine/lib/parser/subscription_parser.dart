import 'dart:convert';

import '../models/models.dart';
import 'parser_helpers.dart';
import 'parser_limits.dart';
import 'profile_id_generator.dart';
import 'subscription_parse_result.dart';
import 'uri_parser.dart';
import 'xray_json_parser.dart';

class SubscriptionParser {
  SubscriptionParser({
    UriParser? uriParser,
    XrayJsonParser? xrayJsonParser,
    ProfileIdGenerator? idGenerator,
    EngineClock? clock,
  })  : _uriParser = uriParser ??
            UriParser(
              idGenerator: idGenerator,
              clock: clock,
            ),
        _xrayJsonParser = xrayJsonParser ??
            XrayJsonParser(
              idGenerator: idGenerator,
              clock: clock,
            );

  final UriParser _uriParser;
  final XrayJsonParser _xrayJsonParser;

  SubscriptionParseResult parse(
    String rawContent, {
    String? subscriptionId,
  }) {
    final rawByteLength = utf8.encode(rawContent).length;
    if (rawByteLength > ParserLimits.maxSubscriptionBytes) {
      throw const EngineException(
        EngineErrorCode.inputTooLarge,
        field: 'subscription',
      );
    }

    final trimmed = rawContent.trim();
    if (trimmed.isEmpty) {
      throw const EngineException(
        EngineErrorCode.emptySubscription,
        field: 'subscription',
      );
    }

    final resolvedText = _resolvePayloadText(trimmed);
    final resolvedByteLength = utf8.encode(resolvedText).length;
    if (resolvedByteLength > ParserLimits.maxSubscriptionBytes) {
      throw const EngineException(
        EngineErrorCode.inputTooLarge,
        field: 'subscription',
      );
    }

    final resolvedTrimmed = resolvedText.trim();
    if (resolvedTrimmed.isEmpty) {
      throw const EngineException(
        EngineErrorCode.emptySubscription,
        field: 'subscription',
      );
    }

    if (XrayJsonParser.looksLikeJson(resolvedTrimmed)) {
      return _xrayJsonParser.parse(
        resolvedTrimmed,
        source: ProfileSource.subscription,
        subscriptionId: subscriptionId,
      );
    }

    final lines = const LineSplitter().convert(resolvedText);
    if (lines.length > ParserLimits.maxSubscriptionLines) {
      throw const EngineException(
        EngineErrorCode.inputTooLarge,
        field: 'subscription',
      );
    }

    final profiles = <Profile>[];
    final errors = <SubscriptionLineError>[];
    var skippedDuplicates = 0;
    var readableLineCount = 0;

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty || line.startsWith('#')) {
        continue;
      }

      readableLineCount++;
      final lineNumber = i + 1;

      try {
        final parsed = _uriParser.parse(
          line,
          source: ProfileSource.subscription,
          subscriptionId: subscriptionId,
        );

        final isDuplicate = profiles.any(
          (existing) => areConnectionEquivalent(existing, parsed),
        );
        if (isDuplicate) {
          skippedDuplicates++;
        } else {
          profiles.add(parsed);
        }
      } on EngineException catch (e) {
        errors.add(
          SubscriptionLineError(
            lineNumber: lineNumber,
            code: e.code,
            field: e.field,
          ),
        );
      } catch (_) {
        errors.add(
          SubscriptionLineError(
            lineNumber: lineNumber,
            code: EngineErrorCode.unknown,
          ),
        );
      }
    }

    if (readableLineCount == 0) {
      throw const EngineException(
        EngineErrorCode.emptySubscription,
        field: 'subscription',
      );
    }

    return SubscriptionParseResult(
      profiles: profiles,
      errors: errors,
      skippedDuplicates: skippedDuplicates,
    );
  }

  /// Decodes Base64 subscription payloads when applicable; otherwise returns plain text.
  String _resolvePayloadText(String trimmed) {
    if (trimmed.contains('://') ||
        trimmed.startsWith('#') ||
        XrayJsonParser.looksLikeJson(trimmed)) {
      return trimmed;
    }

    try {
      final decoded = decodeBase64Safe(trimmed, field: 'subscription');
      if (_containsUnexpectedControlChars(decoded)) {
        return trimmed;
      }
      return decoded;
    } on EngineException {
      return trimmed;
    }
  }

  bool _containsUnexpectedControlChars(String text) {
    for (var i = 0; i < text.length; i++) {
      final codeUnit = text.codeUnitAt(i);
      if (codeUnit < 0x20 &&
          codeUnit != 0x09 && // \t
          codeUnit != 0x0A && // \n
          codeUnit != 0x0D) {
        // \r
        return true;
      }
    }
    return false;
  }
}
