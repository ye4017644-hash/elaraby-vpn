import 'dart:convert';

import '../config_generator/config_generator.dart';
import '../models/models.dart';
import 'vpn_runtime.dart';

/// Platform-specific Windows System Proxy options for Xray-core local
/// SOCKS5 and HTTP inbounds.
///
/// Security invariants:
/// - Always binds strictly to loopback (`127.0.0.1` or `::1`) so local proxy
///   ports are never exposed to the LAN.
/// - Uses explicit CIDR ranges instead of `geoip:`/`geosite:` so Xray never
///   requires external data files.
class WindowsXrayProxyOptions {
  const WindowsXrayProxyOptions({
    this.listenAddress = '127.0.0.1',
    this.socksTag = 'socks-in',
    this.socksPort = defaultSocksPort,
    this.httpTag = 'http-in',
    this.httpPort = defaultHttpPort,
    this.proxyTag = 'proxy',
    this.directTag = 'direct',
    this.blockTag = 'block',
    this.bypassPrivateNetworks = true,
  });

  static const int defaultSocksPort = 10808;
  static const int defaultHttpPort = 10809;

  static const Set<String> _allowedLoopbackAddresses = <String>{
    '127.0.0.1',
    '::1',
  };

  final String listenAddress;
  final String socksTag;
  final int socksPort;
  final String httpTag;
  final int httpPort;
  final String proxyTag;
  final String directTag;
  final String blockTag;
  final bool bypassPrivateNetworks;

  void validate() {
    final normalizedListen = listenAddress.trim();
    if (!_allowedLoopbackAddresses.contains(normalizedListen)) {
      throw const EngineException(
        EngineErrorCode.invalidHost,
        field: 'listenAddress',
      );
    }

    if (socksPort < 1 || socksPort > 65535) {
      throw const EngineException(
        EngineErrorCode.invalidPort,
        field: 'socksPort',
      );
    }

    if (httpPort < 1 || httpPort > 65535) {
      throw const EngineException(
        EngineErrorCode.invalidPort,
        field: 'httpPort',
      );
    }

    if (socksPort == httpPort) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'port',
      );
    }

    final tags = <String>[
      socksTag.trim(),
      httpTag.trim(),
      proxyTag.trim(),
      directTag.trim(),
      blockTag.trim(),
    ];
    if (tags.any((String tag) => tag.isEmpty)) {
      throw const EngineException(
        EngineErrorCode.missingRequiredField,
        field: 'tag',
      );
    }
    if (tags.toSet().length != tags.length) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'tag',
      );
    }
  }
}

/// Builds a complete, zero-logging Windows Xray-core JSON configuration for
/// System Proxy mode (local loopback SOCKS5 + HTTP inbounds).
class WindowsXrayConfigBuilder implements RuntimeConfigBuilder {
  const WindowsXrayConfigBuilder({
    this.options = const WindowsXrayProxyOptions(),
    XrayConfigGenerator generator = const XrayConfigGenerator(),
    XrayConfigValidator validator = const XrayConfigValidator(),
  })  : _generator = generator,
        _validator = validator;

  static const List<String> privateNetworkCidrs = <String>[
    '127.0.0.0/8',
    '10.0.0.0/8',
    '172.16.0.0/12',
    '192.168.0.0/16',
    '169.254.0.0/16',
    '::1/128',
    'fc00::/7',
    'fe80::/10',
  ];

  final WindowsXrayProxyOptions options;
  final XrayConfigGenerator _generator;
  final XrayConfigValidator _validator;

  @override
  Map<String, dynamic> build(Profile profile) {
    options.validate();

    final listen = options.listenAddress.trim();
    final socksTag = options.socksTag.trim();
    final httpTag = options.httpTag.trim();
    final proxyTag = options.proxyTag.trim();
    final directTag = options.directTag.trim();
    final blockTag = options.blockTag.trim();

    final inbounds = <Map<String, dynamic>>[
      <String, dynamic>{
        'tag': socksTag,
        'listen': listen,
        'port': options.socksPort,
        'protocol': 'socks',
        'settings': <String, dynamic>{
          'auth': 'noauth',
          'udp': true,
        },
        'sniffing': <String, dynamic>{
          'enabled': true,
          'destOverride': <String>['http', 'tls', 'quic'],
        },
      },
      <String, dynamic>{
        'tag': httpTag,
        'listen': listen,
        'port': options.httpPort,
        'protocol': 'http',
        'settings': <String, dynamic>{
          'allowTransparent': false,
        },
        'sniffing': <String, dynamic>{
          'enabled': true,
          'destOverride': <String>['http', 'tls', 'quic'],
        },
      },
    ];

    final rules = <Map<String, dynamic>>[
      if (options.bypassPrivateNetworks) ...<Map<String, dynamic>>[
        <String, dynamic>{
          'type': 'field',
          'domain': <String>['localhost'],
          'outboundTag': directTag,
        },
        <String, dynamic>{
          'type': 'field',
          'ip': List<String>.from(privateNetworkCidrs),
          'outboundTag': directTag,
        },
      ],
      <String, dynamic>{
        'type': 'field',
        'inboundTag': <String>[socksTag, httpTag],
        'outboundTag': proxyTag,
      },
    ];

    final routing = <String, dynamic>{
      'domainStrategy': 'IPIfNonMatch',
      'rules': rules,
    };

    final config = _generator.generate(
      profile,
      options: XrayConfigOptions(
        proxyTag: proxyTag,
        includeDirectOutbound: true,
        directTag: directTag,
        includeBlockOutbound: true,
        blockTag: blockTag,
        inbounds: inbounds,
        routing: routing,
      ),
    );

    _validator.validate(config);
    return config;
  }

  @override
  String buildJson(Profile profile, {bool pretty = false}) {
    final config = build(profile);
    final encoded = pretty
        ? const JsonEncoder.withIndent('  ').convert(config)
        : jsonEncode(config);
    _validator.validateJsonString(encoded);
    return encoded;
  }
}
