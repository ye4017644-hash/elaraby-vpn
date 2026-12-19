import '../models/models.dart';
import '../parser/parser_helpers.dart';
import 'outbound_helpers.dart';

Map<String, dynamic> buildShadowsocksOutbound(
  Profile profile, {
  required String tag,
}) {
  final (server, port) = validateOutboundEndpoint(profile);

  final method = nullIfEmpty(profile.method)?.toLowerCase();
  if (method == null) {
    throw const EngineException(
      EngineErrorCode.missingRequiredField,
      field: 'method',
    );
  }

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

  if (profile.security != SecurityType.none) {
    throw const EngineException(
      EngineErrorCode.unsupportedSecurity,
      field: 'security',
    );
  }

  return <String, dynamic>{
    'type': 'shadowsocks',
    'tag': tag,
    'server': server,
    'server_port': port,
    'method': method,
    'password': password,
  };
}