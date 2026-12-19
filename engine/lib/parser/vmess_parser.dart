import 'dart:convert';

import '../models/models.dart';
import 'parser_helpers.dart';

Profile parseVmessUri(
  String rawUri, {
  required String id,
  required DateTime timestamp,
  required ProfileSource source,
  String? subscriptionId,
}) {
  final trimmed = rawUri.trim();
  const prefix = 'vmess://';
  if (trimmed.length <= prefix.length) {
    throw const EngineException(EngineErrorCode.invalidUri, field: 'uri');
  }

  var payload = trimmed.substring(prefix.length);
  String? rawFragment;
  final hashIndex = payload.indexOf('#');
  if (hashIndex != -1) {
    rawFragment = payload.substring(hashIndex + 1);
    payload = payload.substring(0, hashIndex);
  }
  if (payload.trim().isEmpty) {
    throw const EngineException(EngineErrorCode.invalidUri, field: 'uri');
  }

  final decodedJsonText = decodeBase64Safe(payload, field: 'uri');

  final Object? decoded;
  try {
    decoded = jsonDecode(decodedJsonText);
  } catch (_) {
    throw const EngineException(EngineErrorCode.invalidJson, field: 'uri');
  }

  if (decoded is! Map<String, dynamic>) {
    throw const EngineException(EngineErrorCode.invalidJson, field: 'uri');
  }

  final server = validateAndNormalizeHost(_readOptionalString(decoded, 'add'));
  final port = parsePortValue(decoded['port']);

  final uuid = nullIfEmpty(_readOptionalString(decoded, 'id'));
  if (uuid == null) {
    throw const EngineException(
      EngineErrorCode.missingRequiredField,
      field: 'uuid',
    );
  }

  final alterId = _parseOptionalInt(decoded['aid'], field: 'alterId') ?? 0;
  if (alterId < 0) {
    throw const EngineException(EngineErrorCode.invalidJson, field: 'alterId');
  }

  final transport = parseTransportOrThrow(_readOptionalString(decoded, 'net'));
  final rawTls = nullIfEmpty(_readOptionalString(decoded, 'tls'));
  final security = rawTls == null
      ? SecurityType.none
      : parseSecurityOrThrow(rawTls);

  final rawPath = nullIfEmpty(_readOptionalString(decoded, 'path'));
  final transportPath = transport == TransportType.grpc ? null : rawPath;
  final grpcServiceName = transport == TransportType.grpc ? rawPath : null;

  final rawPs = nullIfEmpty(_readOptionalString(decoded, 'ps'));
  final name = rawPs ??
      resolveProfileName(
        rawFragment: rawFragment,
        protocol: VpnProtocol.vmess,
        host: server,
        port: port,
      );

  return Profile(
    id: id,
    name: name,
    protocol: VpnProtocol.vmess,
    source: source,
    subscriptionId: subscriptionId,
    server: server,
    port: port,
    uuid: uuid,
    alterId: alterId,
    vmessSecurity: nullIfEmpty(_readOptionalString(decoded, 'scy')) ?? 'auto',
    transport: transport,
    transportPath: transportPath,
    transportHost: nullIfEmpty(_readOptionalString(decoded, 'host')),
    grpcServiceName: grpcServiceName,
    security: security,
    sni: nullIfEmpty(_readOptionalString(decoded, 'sni')),
    alpn: parseAlpn(_readOptionalString(decoded, 'alpn')),
    fingerprint: nullIfEmpty(_readOptionalString(decoded, 'fp')),
    allowInsecure: _parseOptionalBool(
      decoded['allowInsecure'] ?? decoded['insecure'],
    ),
    createdAt: timestamp,
    updatedAt: timestamp,
  );
}

String? _readOptionalString(Map<String, dynamic> map, String key) {
  final value = map[key];
  if (value == null) return null;
  if (value is String) return value;
  throw EngineException(EngineErrorCode.invalidJson, field: key);
}

int? _parseOptionalInt(Object? raw, {required String field}) {
  if (raw == null) return null;
  if (raw is int) return raw;
  if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    final parsed = int.tryParse(trimmed);
    if (parsed == null) {
      throw EngineException(EngineErrorCode.invalidJson, field: field);
    }
    return parsed;
  }
  throw EngineException(EngineErrorCode.invalidJson, field: field);
}

bool _parseOptionalBool(Object? raw) {
  if (raw == null) return false;
  if (raw is bool) return raw;
  if (raw is int) return raw != 0;
  if (raw is String) return parseBoolFlag(raw);
  return false;
}