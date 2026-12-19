import '../models/models.dart';
import 'hysteria2_parser.dart';
import 'parser_limits.dart';
import 'profile_id_generator.dart';
import 'shadowsocks_parser.dart';
import 'trojan_parser.dart';
import 'vless_parser.dart';
import 'vmess_parser.dart';

class UriParser {
  UriParser({
    ProfileIdGenerator? idGenerator,
    EngineClock? clock,
  })  : _idGenerator = idGenerator ?? generateUuidV4,
        _clock = clock ?? defaultUtcClock;

  final ProfileIdGenerator _idGenerator;
  final EngineClock _clock;

  Profile parse(
    String rawUri, {
    ProfileSource source = ProfileSource.uri,
    String? subscriptionId,
  }) {
    final trimmed = rawUri.trim();
    if (trimmed.isEmpty) {
      throw const EngineException(EngineErrorCode.invalidUri, field: 'uri');
    }
    if (trimmed.length > ParserLimits.maxUriLength) {
      throw const EngineException(EngineErrorCode.inputTooLarge, field: 'uri');
    }

    final schemeSeparator = trimmed.indexOf('://');
    if (schemeSeparator <= 0) {
      throw const EngineException(EngineErrorCode.invalidUri, field: 'uri');
    }

    final scheme = trimmed.substring(0, schemeSeparator).toLowerCase();
    final protocol = VpnProtocol.tryParse(scheme);
    if (protocol == null) {
      throw const EngineException(
        EngineErrorCode.unsupportedProtocol,
        field: 'protocol',
      );
    }

    final id = _idGenerator();
    final timestamp = _clock().toUtc();

    switch (protocol) {
      case VpnProtocol.vless:
        return parseVlessUri(
          trimmed,
          id: id,
          timestamp: timestamp,
          source: source,
          subscriptionId: subscriptionId,
        );
      case VpnProtocol.vmess:
        return parseVmessUri(
          trimmed,
          id: id,
          timestamp: timestamp,
          source: source,
          subscriptionId: subscriptionId,
        );
      case VpnProtocol.trojan:
        return parseTrojanUri(
          trimmed,
          id: id,
          timestamp: timestamp,
          source: source,
          subscriptionId: subscriptionId,
        );
      case VpnProtocol.shadowsocks:
        return parseShadowsocksUri(
          trimmed,
          id: id,
          timestamp: timestamp,
          source: source,
          subscriptionId: subscriptionId,
        );
      case VpnProtocol.hysteria2:
        return parseHysteria2Uri(
          trimmed,
          id: id,
          timestamp: timestamp,
          source: source,
          subscriptionId: subscriptionId,
        );
    }
  }
}