import '../models/models.dart';
import '../parser/parser_helpers.dart';

/// Preserves exact string (including edge spaces) unless null or blank.
String? preserveIfNotBlank(String? value) {
  if (value == null || value.trim().isEmpty) return null;
  return value;
}

/// Validates and returns normalized (server, port) for an outbound.
(String, int) validateOutboundEndpoint(Profile profile) {
  final server = validateAndNormalizeHost(profile.server);
  final port = validatePort(profile.port);
  return (server, port);
}

/// Builds a sing-box `tls` object for TLS or Reality, or returns null for `none`.
Map<String, dynamic>? buildTlsConfig(
  Profile profile, {
  bool allowReality = true,
}) {
  if (profile.security == SecurityType.none) {
    return null;
  }

  if (profile.security == SecurityType.reality && !allowReality) {
    throw const EngineException(
      EngineErrorCode.unsupportedSecurity,
      field: 'security',
    );
  }

  final tls = <String, dynamic>{
    'enabled': true,
  };

  final sni = nullIfEmpty(profile.sni);
  if (sni != null) {
    tls['server_name'] = sni;
  }

  if (profile.allowInsecure) {
    tls['insecure'] = true;
  }

  final alpn = profile.alpn
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toList(growable: false);
  if (alpn.isNotEmpty) {
    tls['alpn'] = alpn;
  }

  final fingerprint = nullIfEmpty(profile.fingerprint);
  if (profile.security == SecurityType.reality) {
    final publicKey = nullIfEmpty(profile.publicKey);
    if (publicKey == null) {
      throw const EngineException(
        EngineErrorCode.missingRequiredField,
        field: 'publicKey',
      );
    }

    // sing-box Reality requires uTLS to be enabled.
    tls['utls'] = <String, dynamic>{
      'enabled': true,
      'fingerprint': fingerprint ?? 'chrome',
    };

    final reality = <String, dynamic>{
      'enabled': true,
      'public_key': publicKey,
    };
    final shortId = nullIfEmpty(profile.shortId);
    if (shortId != null) {
      reality['short_id'] = shortId;
    }
    tls['reality'] = reality;
  } else if (fingerprint != null) {
    tls['utls'] = <String, dynamic>{
      'enabled': true,
      'fingerprint': fingerprint,
    };
  }

  return tls;
}

/// Builds a sing-box `transport` object, or returns null for plain TCP.
Map<String, dynamic>? buildTransportConfig(Profile profile) {
  switch (profile.transport) {
    case TransportType.tcp:
      return null;

    case TransportType.ws:
      final ws = <String, dynamic>{'type': 'ws'};
      final path = nullIfEmpty(profile.transportPath);
      if (path != null) {
        ws['path'] = path;
      }
      final host = nullIfEmpty(profile.transportHost);
      if (host != null) {
        ws['headers'] = <String, String>{'Host': host};
      }
      return ws;

    case TransportType.grpc:
      final grpc = <String, dynamic>{'type': 'grpc'};
      final serviceName = nullIfEmpty(profile.grpcServiceName);
      if (serviceName != null) {
        grpc['service_name'] = serviceName;
      }
      return grpc;

    case TransportType.http:
      final http = <String, dynamic>{'type': 'http'};
      final host = nullIfEmpty(profile.transportHost);
      if (host != null) {
        http['host'] = <String>[host];
      }
      final path = nullIfEmpty(profile.transportPath);
      if (path != null) {
        http['path'] = path;
      }
      return http;
  }
}