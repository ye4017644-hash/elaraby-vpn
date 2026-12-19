import '../models/models.dart';
import '../parser/parser_helpers.dart';
import 'outbound_helpers.dart';

Map<String, dynamic> buildVlessOutbound(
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

  final outbound = <String, dynamic>{
    'type': 'vless',
    'tag': tag,
    'server': server,
    'server_port': port,
    'uuid': uuid,
  };

  final flow = nullIfEmpty(profile.flow);
  final supportsFlow = profile.transport == TransportType.tcp &&
      (profile.security == SecurityType.tls ||
          profile.security == SecurityType.reality);
  if (flow != null && supportsFlow) {
    outbound['flow'] = flow;
  }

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