import '../models/models.dart';
import 'parser_helpers.dart';

Profile parseVlessUri(
  String rawUri, {
  required String id,
  required DateTime timestamp,
  required ProfileSource source,
  String? subscriptionId,
}) {
  final uri = parseUriSafe(rawUri);
  final rawUuid = nullIfEmpty(uri.userInfo);
  if (rawUuid == null) {
    throw const EngineException(
      EngineErrorCode.missingRequiredField,
      field: 'uuid',
    );
  }
  final uuid = decodeUriComponentSafe(rawUuid, field: 'uuid').trim();
  if (uuid.isEmpty) {
    throw const EngineException(
      EngineErrorCode.missingRequiredField,
      field: 'uuid',
    );
  }

  final server = validateAndNormalizeHost(uri.host);
  if (!uri.hasPort) {
    throw const EngineException(EngineErrorCode.invalidPort, field: 'port');
  }
  final port = validatePort(uri.port);

  final q = uri.queryParameters;
  final transport = parseTransportOrThrow(q['type']);
  final security = parseSecurityOrThrow(q['security']);

  final publicKey = nullIfEmpty(q['pbk']);
  if (security == SecurityType.reality && publicKey == null) {
    throw const EngineException(
      EngineErrorCode.missingRequiredField,
      field: 'publicKey',
    );
  }

  final name = resolveProfileName(
    rawFragment: uri.fragment,
    protocol: VpnProtocol.vless,
    host: server,
    port: port,
  );

  return Profile(
    id: id,
    name: name,
    protocol: VpnProtocol.vless,
    source: source,
    subscriptionId: subscriptionId,
    server: server,
    port: port,
    uuid: uuid,
    flow: nullIfEmpty(q['flow']),
    transport: transport,
    transportPath: nullIfEmpty(q['path']),
    transportHost: nullIfEmpty(q['host']),
    grpcServiceName: nullIfEmpty(q['serviceName']),
    security: security,
    sni: nullIfEmpty(q['sni']),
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