import '../models/models.dart';
import '../parser/parser_helpers.dart';
import 'outbound_helpers.dart';

Map<String, dynamic> buildVmessOutbound(
  Profile profile, {
  required String tag,
}) {
  final (server, port) = validateOutboundEndpoint(profile);
  final uuid = nullIfEmpty(profile.uuid);
  if (uuid == null) {
    throw const EngineException(
      EngineErrorCode.missingRequiredField,
      field: 'uuid',
    );
  }

  if (profile.alterId < 0) {
    throw const EngineException(
      EngineErrorCode.invalidConfig,
      field: 'alterId',
    );
  }

  final tls = buildTlsConfig(profile, allowReality: false);
  final transport = buildTransportConfig(profile);

  final outbound = <String, dynamic>{
    'type': 'vmess',
    'tag': tag,
    'server': server,
    'server_port': port,
    'uuid': uuid,
    'security': nullIfEmpty(profile.vmessSecurity) ?? 'auto',
    'alter_id': profile.alterId,
  };

  if (tls != null) {
    outbound['tls'] = tls;
  }

  if (transport != null) {
    outbound['transport'] = transport;
  }

  return outbound;
}