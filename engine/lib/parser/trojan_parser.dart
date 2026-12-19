import '../models/models.dart';
import 'parser_helpers.dart';

Profile parseTrojanUri(
  String rawUri, {
  required String id,
  required DateTime timestamp,
  required ProfileSource source,
  String? subscriptionId,
}) {
  final uri = parseUriSafe(rawUri);
  final rawPassword = nullIfEmpty(uri.userInfo);
  if (rawPassword == null) {
    throw const EngineException(
      EngineErrorCode.missingRequiredField,
      field: 'password',
    );
  }
  final password = decodeUriComponentSafe(rawPassword, field: 'password');
  if (password.trim().isEmpty) {
    throw const EngineException(
      EngineErrorCode.missingRequiredField,
      field: 'password',
    );
  }

  final server = validateAndNormalizeHost(uri.host);
  if (!uri.hasPort) {
    throw const EngineException(EngineErrorCode.invalidPort, field: 'port');
  }
  final port = validatePort(uri.port);

  final q = uri.queryParameters;
  final transport = parseTransportOrThrow(q['type']);
  final security = parseSecurityOrThrow(
    q['security'],
    fallback: SecurityType.tls,
  );

  final publicKey = nullIfEmpty(q['pbk']);
  if (security == SecurityType.reality && publicKey == null) {
    throw const EngineException(
      EngineErrorCode.missingRequiredField,
      field: 'publicKey',
    );
  }

  final name = resolveProfileName(
    rawFragment: uri.fragment,
    protocol: VpnProtocol.trojan,
    host: server,
    port: port,
  );

  return Profile(
    id: id,
    name: name,
    protocol: VpnProtocol.trojan,
    source: source,
    subscriptionId: subscriptionId,
    server: server,
    port: port,
    password: password,
    transport: transport,
    transportPath: nullIfEmpty(q['path']),
    transportHost: nullIfEmpty(q['host']),
    grpcServiceName: nullIfEmpty(q['serviceName']),
    security: security,
    sni: nullIfEmpty(q['sni'] ?? q['peer']),
    alpn: parseAlpn(q['alpn']),
    fingerprint: nullIfEmpty(q['fp']),
    publicKey: publicKey,
    shortId: nullIfEmpty(q['sid']),
    spiderX: nullIfEmpty(q['spx']),
    allowInsecure: parseBoolFlag(q['allowInsecure'] ?? q['insecure']),
    createdAt: timestamp,
    updatedAt: timestamp,
  );
}