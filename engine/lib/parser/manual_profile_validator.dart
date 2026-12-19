import '../models/models.dart';
import 'parser_helpers.dart';
import 'profile_id_generator.dart';

class ManualProfileInput {
  ManualProfileInput({
    required this.name,
    required this.protocol,
    required this.server,
    required this.port,
    this.uuid,
    this.password,
    this.method,
    this.flow,
    this.alterId = 0,
    this.vmessSecurity,
    this.transport = TransportType.tcp,
    this.transportPath,
    this.transportHost,
    this.grpcServiceName,
    this.security = SecurityType.none,
    this.sni,
    List<String> alpn = const <String>[],
    this.fingerprint,
    this.publicKey,
    this.shortId,
    this.spiderX,
    this.allowInsecure = false,
    this.obfsType,
    this.obfsPassword,
  }) : alpn = List<String>.unmodifiable(alpn);

  final String name;
  final VpnProtocol protocol;
  final String server;
  final int port;

  final String? uuid;
  final String? password;
  final String? method;
  final String? flow;
  final int alterId;
  final String? vmessSecurity;

  final TransportType transport;
  final String? transportPath;
  final String? transportHost;
  final String? grpcServiceName;

  final SecurityType security;
  final String? sni;
  final List<String> alpn;
  final String? fingerprint;
  final String? publicKey;
  final String? shortId;
  final String? spiderX;
  final bool allowInsecure;

  final String? obfsType;
  final String? obfsPassword;

  /// Strictly redacted representation to prevent leaking manual input secrets.
  @override
  String toString() {
    return 'ManualProfileInput(protocol: ${protocol.wireName}, [REDACTED])';
  }
}

class ManualProfileValidator {
  ManualProfileValidator({
    ProfileIdGenerator? idGenerator,
    EngineClock? clock,
  })  : _idGenerator = idGenerator ?? generateUuidV4,
        _clock = clock ?? defaultUtcClock;

  final ProfileIdGenerator _idGenerator;
  final EngineClock _clock;

  /// Validates manual profile input and builds a normalized [Profile].
  Profile validateAndBuild(
    ManualProfileInput input, {
    String? existingId,
    DateTime? existingCreatedAt,
  }) {
    final name = nullIfEmpty(input.name);
    if (name == null) {
      throw const EngineException(
        EngineErrorCode.missingRequiredField,
        field: 'name',
      );
    }

    final server = validateAndNormalizeHost(input.server);
    final port = validatePort(input.port);

    final uuid = nullIfEmpty(input.uuid);
    final password = _preserveIfNotBlank(input.password);
    final method = nullIfEmpty(input.method);
    final flow = nullIfEmpty(input.flow);
    final vmessSecurity = nullIfEmpty(input.vmessSecurity);
    final transportPath = nullIfEmpty(input.transportPath);
    final transportHost = nullIfEmpty(input.transportHost);
    final grpcServiceName = nullIfEmpty(input.grpcServiceName);
    final sni = nullIfEmpty(input.sni);
    final fingerprint = nullIfEmpty(input.fingerprint);
    final publicKey = nullIfEmpty(input.publicKey);
    final shortId = nullIfEmpty(input.shortId);
    final spiderX = nullIfEmpty(input.spiderX);
    final rawObfsType = nullIfEmpty(input.obfsType);
    final obfsType = (rawObfsType != null && rawObfsType.toLowerCase() == 'none')
        ? null
        : rawObfsType;
    final obfsPassword = _preserveIfNotBlank(input.obfsPassword);

    final alpn = input.alpn
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList(growable: false);

    final now = _clock().toUtc();
    final createdAt = (existingCreatedAt ?? now).toUtc();
    final id = existingId ?? _idGenerator();

    // Transport-specific fields (only applicable to stream transports)
    final isPathTransport =
        input.transport == TransportType.ws || input.transport == TransportType.http;
    final resolvedTransportPath = isPathTransport ? transportPath : null;
    final resolvedTransportHost = isPathTransport ? transportHost : null;
    final resolvedGrpcServiceName =
        input.transport == TransportType.grpc ? grpcServiceName : null;

    // Security-specific fields
    final hasTlsOrReality = input.security != SecurityType.none;
    final isReality = input.security == SecurityType.reality;
    final resolvedSni = hasTlsOrReality ? sni : null;
    final resolvedAlpn = hasTlsOrReality ? alpn : const <String>[];
    final resolvedFingerprint = hasTlsOrReality ? fingerprint : null;
    final resolvedAllowInsecure = hasTlsOrReality ? input.allowInsecure : false;
    final resolvedPublicKey = isReality ? publicKey : null;
    final resolvedShortId = isReality ? shortId : null;
    final resolvedSpiderX = isReality ? spiderX : null;

    switch (input.protocol) {
      case VpnProtocol.vless:
        if (uuid == null) {
          throw const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'uuid',
          );
        }
        if (isReality && publicKey == null) {
          throw const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'publicKey',
          );
        }
        return Profile(
          id: id,
          name: name,
          protocol: VpnProtocol.vless,
          source: ProfileSource.manual,
          server: server,
          port: port,
          uuid: uuid,
          flow: flow,
          transport: input.transport,
          transportPath: resolvedTransportPath,
          transportHost: resolvedTransportHost,
          grpcServiceName: resolvedGrpcServiceName,
          security: input.security,
          sni: resolvedSni,
          alpn: resolvedAlpn,
          fingerprint: resolvedFingerprint,
          publicKey: resolvedPublicKey,
          shortId: resolvedShortId,
          spiderX: resolvedSpiderX,
          allowInsecure: resolvedAllowInsecure,
          createdAt: createdAt,
          updatedAt: now,
        );

      case VpnProtocol.vmess:
        if (uuid == null) {
          throw const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'uuid',
          );
        }
        if (input.alterId < 0) {
          throw const EngineException(
            EngineErrorCode.invalidConfig,
            field: 'alterId',
          );
        }
        if (isReality) {
          throw const EngineException(
            EngineErrorCode.unsupportedSecurity,
            field: 'security',
          );
        }
        return Profile(
          id: id,
          name: name,
          protocol: VpnProtocol.vmess,
          source: ProfileSource.manual,
          server: server,
          port: port,
          uuid: uuid,
          alterId: input.alterId,
          vmessSecurity: vmessSecurity ?? 'auto',
          transport: input.transport,
          transportPath: resolvedTransportPath,
          transportHost: resolvedTransportHost,
          grpcServiceName: resolvedGrpcServiceName,
          security: input.security,
          sni: resolvedSni,
          alpn: resolvedAlpn,
          fingerprint: resolvedFingerprint,
          allowInsecure: resolvedAllowInsecure,
          createdAt: createdAt,
          updatedAt: now,
        );

      case VpnProtocol.trojan:
        if (password == null) {
          throw const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'password',
          );
        }
        if (isReality && publicKey == null) {
          throw const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'publicKey',
          );
        }
        return Profile(
          id: id,
          name: name,
          protocol: VpnProtocol.trojan,
          source: ProfileSource.manual,
          server: server,
          port: port,
          password: password,
          transport: input.transport,
          transportPath: resolvedTransportPath,
          transportHost: resolvedTransportHost,
          grpcServiceName: resolvedGrpcServiceName,
          security: input.security,
          sni: resolvedSni,
          alpn: resolvedAlpn,
          fingerprint: resolvedFingerprint,
          publicKey: resolvedPublicKey,
          shortId: resolvedShortId,
          spiderX: resolvedSpiderX,
          allowInsecure: resolvedAllowInsecure,
          createdAt: createdAt,
          updatedAt: now,
        );

      case VpnProtocol.shadowsocks:
        if (method == null) {
          throw const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'method',
          );
        }
        if (password == null) {
          throw const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'password',
          );
        }
        if (input.transport != TransportType.tcp) {
          throw const EngineException(
            EngineErrorCode.unsupportedTransport,
            field: 'transport',
          );
        }
        if (input.security != SecurityType.none) {
          throw const EngineException(
            EngineErrorCode.unsupportedSecurity,
            field: 'security',
          );
        }
        return Profile(
          id: id,
          name: name,
          protocol: VpnProtocol.shadowsocks,
          source: ProfileSource.manual,
          server: server,
          port: port,
          method: method,
          password: password,
          transport: TransportType.tcp,
          security: SecurityType.none,
          createdAt: createdAt,
          updatedAt: now,
        );

      case VpnProtocol.hysteria2:
        if (password == null) {
          throw const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'password',
          );
        }
        if (input.transport != TransportType.tcp) {
          throw const EngineException(
            EngineErrorCode.unsupportedTransport,
            field: 'transport',
          );
        }
        if (input.security != SecurityType.tls) {
          throw const EngineException(
            EngineErrorCode.unsupportedSecurity,
            field: 'security',
          );
        }
        if (obfsType != null && obfsPassword == null) {
          throw const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'obfsPassword',
          );
        }
        return Profile(
          id: id,
          name: name,
          protocol: VpnProtocol.hysteria2,
          source: ProfileSource.manual,
          server: server,
          port: port,
          password: password,
          transport: TransportType.tcp,
          security: SecurityType.tls,
          sni: sni,
          alpn: alpn,
          allowInsecure: input.allowInsecure,
          obfsType: obfsType,
          obfsPassword: obfsType != null ? obfsPassword : null,
          createdAt: createdAt,
          updatedAt: now,
        );
    }
  }

  /// Preserves exact string (including leading/trailing spaces) unless blank.
  String? _preserveIfNotBlank(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    return value;
  }
}