import '../models/models.dart';
import 'outbound_helpers.dart';

Map<String, dynamic> buildTrojanOutbound(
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

  final outbound = <String, dynamic>{
    'type': 'trojan',
    'tag': tag,
    'server': server,
    'server_port': port,
    'password': password,
  };

  final tls = buildTlsConfig(profile, allowReality: true);
  if (tls != null) {
    outbound['tls'] = tls;
  }

  final transport = buildTransportConfig(profile);
  if (transport != null) {
    outbound['transport'] = transport;
  }

  return outbound;
}