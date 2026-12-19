import '../models/models.dart';
import 'parser_helpers.dart';

Profile parseHysteria2Uri(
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
  if (q.keys.any((key) => key.toLowerCase() == 'pinsha256')) {
    throw const EngineException(
      EngineErrorCode.unsupportedFeature,
      field: 'pinSHA256',
    );
  }

  final rawObfs = nullIfEmpty(q['obfs']);
  final obfsType =
      (rawObfs != null && rawObfs.toLowerCase() == 'none') ? null : rawObfs;
  final obfsPassword = nullIfEmpty(q['obfs-password']);

  if (obfsType != null && obfsPassword == null) {
    throw const EngineException(
      EngineErrorCode.missingRequiredField,
      field: 'obfsPassword',
    );
  }

  final name = resolveProfileName(
    rawFragment: uri.fragment,
    protocol: VpnProtocol.hysteria2,
    host: server,
    port: port,
  );

  return Profile(
    id: id,
    name: name,
    protocol: VpnProtocol.hysteria2,
    source: source,
    subscriptionId: subscriptionId,
    server: server,
    port: port,
    password: password,
    security: SecurityType.tls,
    sni: nullIfEmpty(q['sni']),
    alpn: parseAlpn(q['alpn']),
    allowInsecure: parseBoolFlag(q['insecure'] ?? q['allowInsecure']),
    obfsType: obfsType,
    obfsPassword: obfsPassword,
    createdAt: timestamp,
    updatedAt: timestamp,
  );
}