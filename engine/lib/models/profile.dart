import 'engine_error.dart';
import 'vpn_protocol.dart';

class Profile {
  Profile({
    required this.id,
    required this.name,
    required this.protocol,
    required this.server,
    required this.port,
    this.source = ProfileSource.manual,
    this.subscriptionId,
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
    required DateTime createdAt,
    required DateTime updatedAt,
  })  : alpn = List<String>.unmodifiable(alpn),
        createdAt = createdAt.toUtc(),
        updatedAt = updatedAt.toUtc();

  final String id;
  final String name;
  final VpnProtocol protocol;
  final ProfileSource source;
  final String? subscriptionId;

  final String server;
  final int port;

  // Protocol credentials and specific options
  final String? uuid;
  final String? password;
  final String? method;
  final String? flow;
  final int alterId;
  final String? vmessSecurity;

  // Transport settings
  final TransportType transport;
  final String? transportPath;
  final String? transportHost;
  final String? grpcServiceName;

  // TLS / Reality settings
  final SecurityType security;
  final String? sni;
  final List<String> alpn;
  final String? fingerprint;
  final String? publicKey;
  final String? shortId;
  final String? spiderX;
  final bool allowInsecure;

  // Hysteria2 obfuscation settings
  final String? obfsType;
  final String? obfsPassword;

  final DateTime createdAt;
  final DateTime updatedAt;

  Profile copyWith({
    String? id,
    String? name,
    VpnProtocol? protocol,
    ProfileSource? source,
    String? subscriptionId,
    String? server,
    int? port,
    String? uuid,
    String? password,
    String? method,
    String? flow,
    int? alterId,
    String? vmessSecurity,
    TransportType? transport,
    String? transportPath,
    String? transportHost,
    String? grpcServiceName,
    SecurityType? security,
    String? sni,
    List<String>? alpn,
    String? fingerprint,
    String? publicKey,
    String? shortId,
    String? spiderX,
    bool? allowInsecure,
    String? obfsType,
    String? obfsPassword,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Profile(
      id: id ?? this.id,
      name: name ?? this.name,
      protocol: protocol ?? this.protocol,
      source: source ?? this.source,
      subscriptionId: subscriptionId ?? this.subscriptionId,
      server: server ?? this.server,
      port: port ?? this.port,
      uuid: uuid ?? this.uuid,
      password: password ?? this.password,
      method: method ?? this.method,
      flow: flow ?? this.flow,
      alterId: alterId ?? this.alterId,
      vmessSecurity: vmessSecurity ?? this.vmessSecurity,
      transport: transport ?? this.transport,
      transportPath: transportPath ?? this.transportPath,
      transportHost: transportHost ?? this.transportHost,
      grpcServiceName: grpcServiceName ?? this.grpcServiceName,
      security: security ?? this.security,
      sni: sni ?? this.sni,
      alpn: alpn ?? this.alpn,
      fingerprint: fingerprint ?? this.fingerprint,
      publicKey: publicKey ?? this.publicKey,
      shortId: shortId ?? this.shortId,
      spiderX: spiderX ?? this.spiderX,
      allowInsecure: allowInsecure ?? this.allowInsecure,
      obfsType: obfsType ?? this.obfsType,
      obfsPassword: obfsPassword ?? this.obfsPassword,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'protocol': protocol.wireName,
      'source': source.wireName,
      'subscriptionId': subscriptionId,
      'server': server,
      'port': port,
      'uuid': uuid,
      'password': password,
      'method': method,
      'flow': flow,
      'alterId': alterId,
      'vmessSecurity': vmessSecurity,
      'transport': transport.wireName,
      'transportPath': transportPath,
      'transportHost': transportHost,
      'grpcServiceName': grpcServiceName,
      'security': security.wireName,
      'sni': sni,
      'alpn': alpn,
      'fingerprint': fingerprint,
      'publicKey': publicKey,
      'shortId': shortId,
      'spiderX': spiderX,
      'allowInsecure': allowInsecure,
      'obfsType': obfsType,
      'obfsPassword': obfsPassword,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };
  }

  factory Profile.fromJson(Map<String, dynamic> json) {
    final id = _requireString(json, 'id');
    final name = _requireString(json, 'name');
    final server = _requireString(json, 'server');

    final rawPort = json['port'];
    if (rawPort is! int || rawPort < 1 || rawPort > 65535) {
      throw const EngineException(EngineErrorCode.invalidPort, field: 'port');
    }

    final rawProtocol = _optionalString(json, 'protocol');
    final protocol = VpnProtocol.tryParse(rawProtocol);
    if (protocol == null) {
      throw const EngineException(
        EngineErrorCode.unsupportedProtocol,
        field: 'protocol',
      );
    }

    final rawSource = _optionalString(json, 'source');
    final source = rawSource == null
        ? ProfileSource.manual
        : ProfileSource.tryParse(rawSource);
    if (source == null) {
      throw const EngineException(EngineErrorCode.invalidJson, field: 'source');
    }

    final rawTransport = _optionalString(json, 'transport');
    final transport = rawTransport == null
        ? TransportType.tcp
        : TransportType.tryParse(rawTransport);
    if (transport == null) {
      throw const EngineException(
        EngineErrorCode.unsupportedTransport,
        field: 'transport',
      );
    }

    final rawSecurity = _optionalString(json, 'security');
    final security = rawSecurity == null
        ? SecurityType.none
        : SecurityType.tryParse(rawSecurity);
    if (security == null) {
      throw const EngineException(
        EngineErrorCode.unsupportedSecurity,
        field: 'security',
      );
    }

    final rawAlpn = json['alpn'];
    final alpnList = <String>[];
    if (rawAlpn != null) {
      if (rawAlpn is! List) {
        throw const EngineException(EngineErrorCode.invalidJson, field: 'alpn');
      }
      for (final item in rawAlpn) {
        if (item is! String) {
          throw const EngineException(EngineErrorCode.invalidJson, field: 'alpn');
        }
        alpnList.add(item);
      }
    }

    return Profile(
      id: id,
      name: name,
      protocol: protocol,
      source: source,
      subscriptionId: _optionalString(json, 'subscriptionId'),
      server: server,
      port: rawPort,
      uuid: _optionalString(json, 'uuid'),
      password: _optionalString(json, 'password'),
      method: _optionalString(json, 'method'),
      flow: _optionalString(json, 'flow'),
      alterId: _optionalInt(json, 'alterId') ?? 0,
      vmessSecurity: _optionalString(json, 'vmessSecurity'),
      transport: transport,
      transportPath: _optionalString(json, 'transportPath'),
      transportHost: _optionalString(json, 'transportHost'),
      grpcServiceName: _optionalString(json, 'grpcServiceName'),
      security: security,
      sni: _optionalString(json, 'sni'),
      alpn: alpnList,
      fingerprint: _optionalString(json, 'fingerprint'),
      publicKey: _optionalString(json, 'publicKey'),
      shortId: _optionalString(json, 'shortId'),
      spiderX: _optionalString(json, 'spiderX'),
      allowInsecure: _optionalBool(json, 'allowInsecure') ?? false,
      obfsType: _optionalString(json, 'obfsType'),
      obfsPassword: _optionalString(json, 'obfsPassword'),
      createdAt: _requireDateTime(json, 'createdAt'),
      updatedAt: _requireDateTime(json, 'updatedAt'),
    );
  }

  /// Strictly redacted representation to prevent sensitive data leakage in logs.
  @override
  String toString() {
    return 'Profile(id: $id, protocol: ${protocol.wireName}, '
        'source: ${source.wireName}, [REDACTED])';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is Profile &&
            other.id == id &&
            other.name == name &&
            other.protocol == protocol &&
            other.source == source &&
            other.subscriptionId == subscriptionId &&
            other.server == server &&
            other.port == port &&
            other.uuid == uuid &&
            other.password == password &&
            other.method == method &&
            other.flow == flow &&
            other.alterId == alterId &&
            other.vmessSecurity == vmessSecurity &&
            other.transport == transport &&
            other.transportPath == transportPath &&
            other.transportHost == transportHost &&
            other.grpcServiceName == grpcServiceName &&
            other.security == security &&
            other.sni == sni &&
            _listEquals(other.alpn, alpn) &&
            other.fingerprint == fingerprint &&
            other.publicKey == publicKey &&
            other.shortId == shortId &&
            other.spiderX == spiderX &&
            other.allowInsecure == allowInsecure &&
            other.obfsType == obfsType &&
            other.obfsPassword == obfsPassword &&
            other.createdAt == createdAt &&
            other.updatedAt == updatedAt);
  }

  @override
  int get hashCode => Object.hashAll(<Object?>[
        id,
        name,
        protocol,
        source,
        subscriptionId,
        server,
        port,
        uuid,
        password,
        method,
        flow,
        alterId,
        vmessSecurity,
        transport,
        transportPath,
        transportHost,
        grpcServiceName,
        security,
        sni,
        Object.hashAll(alpn),
        fingerprint,
        publicKey,
        shortId,
        spiderX,
        allowInsecure,
        obfsType,
        obfsPassword,
        createdAt,
        updatedAt,
      ]);
}

String _requireString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String || value.trim().isEmpty) {
    throw EngineException(EngineErrorCode.missingRequiredField, field: key);
  }
  return value;
}

String? _optionalString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! String) {
    throw EngineException(EngineErrorCode.invalidJson, field: key);
  }
  return value;
}

int? _optionalInt(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! int) {
    throw EngineException(EngineErrorCode.invalidJson, field: key);
  }
  return value;
}

bool? _optionalBool(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! bool) {
    throw EngineException(EngineErrorCode.invalidJson, field: key);
  }
  return value;
}

DateTime _requireDateTime(Map<String, dynamic> json, String key) {
  final raw = _requireString(json, key);
  final parsed = DateTime.tryParse(raw);
  if (parsed == null) {
    throw EngineException(EngineErrorCode.invalidJson, field: key);
  }
  return parsed.toUtc();
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}