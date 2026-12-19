import '../models/models.dart';
import 'parser_helpers.dart';

Profile parseShadowsocksUri(
  String rawUri, {
  required String id,
  required DateTime timestamp,
  required ProfileSource source,
  String? subscriptionId,
}) {
  final trimmed = rawUri.trim();
  const prefix = 'ss://';
  if (trimmed.length <= prefix.length) {
    throw const EngineException(EngineErrorCode.invalidUri, field: 'uri');
  }

  var body = trimmed.substring(prefix.length);
  String? rawFragment;
  final hashIndex = body.indexOf('#');
  if (hashIndex != -1) {
    rawFragment = body.substring(hashIndex + 1);
    body = body.substring(0, hashIndex);
  }

  final queryIndex = body.indexOf('?');
  if (queryIndex != -1) {
    final queryPart = body.substring(queryIndex + 1);
    body = body.substring(0, queryIndex);
    if (_hasQueryParam(queryPart, 'plugin')) {
      throw const EngineException(
        EngineErrorCode.unsupportedFeature,
        field: 'plugin',
      );
    }
  }

  String credentialsPart;
  String hostPortPart;

  final atIndex = body.lastIndexOf('@');
  if (atIndex != -1) {
    // SIP002 format: <userinfo>@<host>:<port>
    final rawUserInfo = body.substring(0, atIndex);
    hostPortPart = body.substring(atIndex + 1);
    if (rawUserInfo.contains(':')) {
      credentialsPart = decodeUriComponentSafe(rawUserInfo, field: 'password');
    } else {
      credentialsPart = decodeBase64Safe(rawUserInfo, field: 'password');
    }
  } else {
    // Legacy format: base64(method:password@host:port)
    final decoded = decodeBase64Safe(body, field: 'uri');
    final decodedAt = decoded.lastIndexOf('@');
    if (decodedAt == -1) {
      throw const EngineException(EngineErrorCode.invalidUri, field: 'uri');
    }
    credentialsPart = decoded.substring(0, decodedAt);
    hostPortPart = decoded.substring(decodedAt + 1);
  }

  final colonIndex = credentialsPart.indexOf(':');
  if (colonIndex <= 0 || colonIndex == credentialsPart.length - 1) {
    throw const EngineException(
      EngineErrorCode.missingRequiredField,
      field: 'method',
    );
  }

  final method = credentialsPart.substring(0, colonIndex).trim();
  final password = credentialsPart.substring(colonIndex + 1);
  if (method.isEmpty) {
    throw const EngineException(
      EngineErrorCode.missingRequiredField,
      field: 'method',
    );
  }
  if (password.isEmpty) {
    throw const EngineException(
      EngineErrorCode.missingRequiredField,
      field: 'password',
    );
  }

  final (server, port) = _splitHostAndPort(hostPortPart);

  final name = resolveProfileName(
    rawFragment: rawFragment,
    protocol: VpnProtocol.shadowsocks,
    host: server,
    port: port,
  );

  return Profile(
    id: id,
    name: name,
    protocol: VpnProtocol.shadowsocks,
    source: source,
    subscriptionId: subscriptionId,
    server: server,
    port: port,
    method: method,
    password: password,
    createdAt: timestamp,
    updatedAt: timestamp,
  );
}

bool _hasQueryParam(String queryPart, String targetKey) {
  if (queryPart.trim().isEmpty) return false;
  final Map<String, String> params;
  try {
    params = Uri.splitQueryString(queryPart);
  } catch (_) {
    throw const EngineException(EngineErrorCode.invalidUri, field: 'uri');
  }
  final targetLower = targetKey.toLowerCase();
  for (final key in params.keys) {
    if (key.toLowerCase() == targetLower) {
      return true;
    }
  }
  return false;
}

(String, int) _splitHostAndPort(String hostPort) {
  final cleaned = hostPort.trim();
  if (cleaned.isEmpty) {
    throw const EngineException(
      EngineErrorCode.missingRequiredField,
      field: 'server',
    );
  }

  // Handle trailing slash if present in SIP002
  final withoutSlash = cleaned.endsWith('/')
      ? cleaned.substring(0, cleaned.length - 1)
      : cleaned;

  String rawHost;
  String rawPort;

  if (withoutSlash.startsWith('[')) {
    final closingBracket = withoutSlash.indexOf(']');
    if (closingBracket == -1 ||
        closingBracket + 1 >= withoutSlash.length ||
        withoutSlash[closingBracket + 1] != ':') {
      throw const EngineException(EngineErrorCode.invalidHost, field: 'server');
    }
    rawHost = withoutSlash.substring(0, closingBracket + 1);
    rawPort = withoutSlash.substring(closingBracket + 2);
  } else {
    final lastColon = withoutSlash.lastIndexOf(':');
    if (lastColon <= 0 || lastColon == withoutSlash.length - 1) {
      throw const EngineException(EngineErrorCode.invalidPort, field: 'port');
    }
    rawHost = withoutSlash.substring(0, lastColon);
    rawPort = withoutSlash.substring(lastColon + 1);
  }

  final server = validateAndNormalizeHost(rawHost);
  final port = parsePortValue(rawPort);
  return (server, port);
}