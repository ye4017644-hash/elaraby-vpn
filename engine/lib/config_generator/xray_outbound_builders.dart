import '../models/models.dart';
import '../parser/parser_helpers.dart';
import 'outbound_helpers.dart';

Map<String, dynamic> buildXrayVlessOutbound(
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

  final user = <String, dynamic>{
    'id': uuid,
    'encryption': 'none',
  };

  final flow = nullIfEmpty(profile.flow);
  final supportsFlow = profile.transport == TransportType.tcp &&
      (profile.security == SecurityType.tls ||
          profile.security == SecurityType.reality);
  if (flow != null && supportsFlow) {
    user['flow'] = flow;
  }

  return <String, dynamic>{
    'tag': tag,
    'protocol': 'vless',
    'settings': <String, dynamic>{
      'vnext': <Map<String, dynamic>>[
        <String, dynamic>{
          'address': server,
          'port': port,
          'users': <Map<String, dynamic>>[user],
        },
      ],
    },
    'streamSettings': buildXrayStreamSettings(profile, allowReality: true),
  };
}

Map<String, dynamic> buildXrayVmessOutbound(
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

  final alterId = profile.alterId;
  if (alterId < 0) {
    throw const EngineException(
      EngineErrorCode.invalidConfig,
      field: 'alterId',
    );
  }

  final user = <String, dynamic>{
    'id': uuid,
    'alterId': alterId,
    'security': nullIfEmpty(profile.vmessSecurity) ?? 'auto',
  };

  return <String, dynamic>{
    'tag': tag,
    'protocol': 'vmess',
    'settings': <String, dynamic>{
      'vnext': <Map<String, dynamic>>[
        <String, dynamic>{
          'address': server,
          'port': port,
          'users': <Map<String, dynamic>>[user],
        },
      ],
    },
    'streamSettings': buildXrayStreamSettings(profile, allowReality: false),
  };
}

Map<String, dynamic> buildXrayTrojanOutbound(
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

  return <String, dynamic>{
    'tag': tag,
    'protocol': 'trojan',
    'settings': <String, dynamic>{
      'servers': <Map<String, dynamic>>[
        <String, dynamic>{
          'address': server,
          'port': port,
          'password': password,
        },
      ],
    },
    'streamSettings': buildXrayStreamSettings(profile, allowReality: false),
  };
}

Map<String, dynamic> buildXrayShadowsocksOutbound(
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

  final outbound = <String, dynamic>{
    'tag': tag,
    'protocol': 'shadowsocks',
    'settings': <String, dynamic>{
      'servers': <Map<String, dynamic>>[
        <String, dynamic>{
          'address': server,
          'port': port,
          'method': method,
          'password': password,
        },
      ],
    },
  };

  if (profile.transport != TransportType.tcp ||
      profile.security != SecurityType.none) {
    outbound['streamSettings'] =
        buildXrayStreamSettings(profile, allowReality: false);
  }

  return outbound;
}

Map<String, dynamic> buildXrayHysteria2Outbound(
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

  if (profile.security != SecurityType.tls) {
    throw const EngineException(
      EngineErrorCode.unsupportedSecurity,
      field: 'security',
    );
  }

  final obfsType = nullIfEmpty(profile.obfsType)?.toLowerCase();
  String? obfsPassword;
  if (obfsType != null) {
    if (obfsType != 'salamander') {
      throw const EngineException(
        EngineErrorCode.unsupportedFeature,
        field: 'obfs',
      );
    }
    obfsPassword = preserveIfNotBlank(profile.obfsPassword);
    if (obfsPassword == null) {
      throw const EngineException(
        EngineErrorCode.missingRequiredField,
        field: 'obfsPassword',
      );
    }
  }

  final tls = <String, dynamic>{};
  final sni = nullIfEmpty(profile.sni);
  if (sni != null) {
    tls['serverName'] = sni;
  }
  if (profile.allowInsecure) {
    tls['allowInsecure'] = true;
  }
  final alpn = profile.alpn
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toList(growable: false);
  tls['alpn'] = alpn.isNotEmpty ? alpn : <String>['h3'];

  final fingerprint = nullIfEmpty(profile.fingerprint);
  if (fingerprint != null) {
    tls['fingerprint'] = fingerprint;
  }

  final streamSettings = <String, dynamic>{
    'network': 'hysteria',
    'security': 'tls',
    'hysteriaSettings': <String, dynamic>{
      'version': 2,
      'auth': password,
    },
    'tlsSettings': tls,
  };

  if (obfsType == 'salamander' && obfsPassword != null) {
    streamSettings['finalmask'] = <String, dynamic>{
      'udp': <Map<String, dynamic>>[
        <String, dynamic>{
          'type': 'salamander',
          'settings': <String, dynamic>{
            'password': obfsPassword,
          },
        },
      ],
    };
  }

  return <String, dynamic>{
    'tag': tag,
    'protocol': 'hysteria',
    'settings': <String, dynamic>{
      'version': 2,
      'address': server,
      'port': port,
    },
    'streamSettings': streamSettings,
  };
}

Map<String, dynamic> buildXrayStreamSettings(
  Profile profile, {
  bool allowReality = true,
}) {
  final stream = <String, dynamic>{
    'network': _xrayNetworkName(profile.transport),
    'security': _xraySecurityName(profile.security, allowReality: allowReality),
  };

  switch (profile.transport) {
    case TransportType.tcp:
      stream['tcpSettings'] = <String, dynamic>{};
      break;

    case TransportType.ws:
      final ws = <String, dynamic>{};
      final path = nullIfEmpty(profile.transportPath);
      if (path != null) {
        ws['path'] = path;
      }
      final host = nullIfEmpty(profile.transportHost);
      if (host != null) {
        ws['headers'] = <String, String>{'Host': host};
      }
      stream['wsSettings'] = ws;
      break;

    case TransportType.grpc:
      final grpc = <String, dynamic>{};
      final serviceName = nullIfEmpty(profile.grpcServiceName);
      if (serviceName != null) {
        grpc['serviceName'] = serviceName;
      }
      stream['grpcSettings'] = grpc;
      break;

    case TransportType.http:
      final http = <String, dynamic>{};
      final host = nullIfEmpty(profile.transportHost);
      if (host != null) {
        http['host'] = <String>[host];
      }
      final path = nullIfEmpty(profile.transportPath);
      if (path != null) {
        http['path'] = path;
      }
      stream['httpSettings'] = http;
      break;
  }

  switch (profile.security) {
    case SecurityType.none:
      break;

    case SecurityType.tls:
      final tls = <String, dynamic>{};
      final sni = nullIfEmpty(profile.sni);
      if (sni != null) {
        tls['serverName'] = sni;
      }
      if (profile.allowInsecure) {
        tls['allowInsecure'] = true;
      }
      final alpn = profile.alpn
          .map((item) => item.trim())
          .where((item) => item.isNotEmpty)
          .toList(growable: false);
      if (alpn.isNotEmpty) {
        tls['alpn'] = alpn;
      }
      final fingerprint = nullIfEmpty(profile.fingerprint);
      if (fingerprint != null) {
        tls['fingerprint'] = fingerprint;
      }
      stream['tlsSettings'] = tls;
      break;

    case SecurityType.reality:
      final publicKey = nullIfEmpty(profile.publicKey);
      if (publicKey == null) {
        throw const EngineException(
          EngineErrorCode.missingRequiredField,
          field: 'publicKey',
        );
      }

      final reality = <String, dynamic>{
        'password': publicKey,
        'fingerprint': nullIfEmpty(profile.fingerprint) ?? 'chrome',
      };
      final sni = nullIfEmpty(profile.sni);
      if (sni != null) {
        reality['serverName'] = sni;
      }
      final shortId = nullIfEmpty(profile.shortId);
      if (shortId != null) {
        reality['shortId'] = shortId;
      }
      final spiderX = nullIfEmpty(profile.spiderX);
      if (spiderX != null) {
        reality['spiderX'] = spiderX;
      }
      stream['realitySettings'] = reality;
      break;
  }

  return stream;
}

String _xrayNetworkName(TransportType transport) {
  switch (transport) {
    case TransportType.tcp:
      return 'tcp';
    case TransportType.ws:
      return 'ws';
    case TransportType.grpc:
      return 'grpc';
    case TransportType.http:
      return 'http';
  }
}

String _xraySecurityName(
  SecurityType security, {
  required bool allowReality,
}) {
  switch (security) {
    case SecurityType.none:
      return 'none';
    case SecurityType.tls:
      return 'tls';
    case SecurityType.reality:
      if (!allowReality) {
        throw const EngineException(
          EngineErrorCode.unsupportedSecurity,
          field: 'security',
        );
      }
      return 'reality';
  }
}
