import '../models/models.dart';
import '../parser/parser_helpers.dart';
import 'outbound_helpers.dart';

Map<String, dynamic> buildHysteria2Outbound(
  Profile profile, {
  required String tag,
}) {
  final (server, port) = validateOutboundEndpoint(profile);

  final password = preserveIfNotBlank(profile.password);
  if (password == null) {
    throw const EngineException(
      EngineErrorCode.missingRequiredField,
      field: 'password',
    );
  }

  if (profile.transport != TransportType.tcp) {
    throw const EngineException(
      EngineErrorCode.unsupportedTransport,
      field: 'transport',
    );
  }

  if (profile.security != SecurityType.tls) {
    throw const EngineException(
      EngineErrorCode.unsupportedSecurity,
      field: 'security',
    );
  }

  final rawObfsType = nullIfEmpty(profile.obfsType)?.toLowerCase();
  final obfsType = (rawObfsType == 'none') ? null : rawObfsType;
  final obfsPassword = preserveIfNotBlank(profile.obfsPassword);
  if (obfsType != null && obfsPassword == null) {
    throw const EngineException(
      EngineErrorCode.missingRequiredField,
      field: 'obfsPassword',
    );
  }

  final tls = buildTlsConfig(profile, allowReality: false);
  if (tls == null) {
    throw const EngineException(
      EngineErrorCode.unsupportedSecurity,
      field: 'security',
    );
  }

  final outbound = <String, dynamic>{
    'type': 'hysteria2',
    'tag': tag,
    'server': server,
    'server_port': port,
    'password': password,
    'tls': tls,
  };

  if (obfsType != null) {
    outbound['obfs'] = <String, dynamic>{
      'type': obfsType,
      'password': obfsPassword,
    };
  }

  return outbound;
}