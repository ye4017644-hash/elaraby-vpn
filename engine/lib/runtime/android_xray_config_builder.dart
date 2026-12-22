import 'dart:convert';

import '../config_generator/config_generator.dart';
import '../models/models.dart';
import 'vpn_runtime.dart';

/// Platform-specific Android TUN options for Xray-core native `tun` inbound.
class AndroidXrayTunOptions {
  const AndroidXrayTunOptions({
    this.tunTag = 'tun-in',
    this.interfaceName = 'tun0',
    this.mtu = 1500,
    this.remoteDnsServer = 'https://1.1.1.1/dns-query',
    this.proxyTag = 'proxy',
    this.directTag = 'direct',
    this.dnsOutboundTag = 'dns-out',
  });

  final String tunTag;
  final String interfaceName;
  final int mtu;
  final String remoteDnsServer;
  final String proxyTag;
  final String directTag;
  final String dnsOutboundTag;

  void validate() {
    if (tunTag.trim().isEmpty) {
      throw const EngineException(
        EngineErrorCode.missingRequiredField,
        field: 'tunTag',
      );
    }
    if (interfaceName.trim().isEmpty) {
      throw const EngineException(
        EngineErrorCode.missingRequiredField,
        field: 'interfaceName',
      );
    }
    if (mtu < 1280 || mtu > 9000) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'mtu',
      );
    }
    if (proxyTag.trim().isEmpty ||
        directTag.trim().isEmpty ||
        dnsOutboundTag.trim().isEmpty) {
      throw const EngineException(
        EngineErrorCode.missingRequiredField,
        field: 'tag',
      );
    }
    if (proxyTag.trim() == directTag.trim() ||
        proxyTag.trim() == dnsOutboundTag.trim() ||
        directTag.trim() == dnsOutboundTag.trim()) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'tag',
      );
    }
    _validateRemoteDnsServer(remoteDnsServer);
  }

  static void _validateRemoteDnsServer(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'remoteDnsServer',
      );
    }

    final Uri parsed;
    try {
      parsed = Uri.parse(trimmed);
    } catch (_) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'remoteDnsServer',
      );
    }

    if (parsed.scheme != 'https' ||
        parsed.host.trim().isEmpty ||
        parsed.userInfo.isNotEmpty ||
        parsed.hasQuery ||
        parsed.hasFragment) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'remoteDnsServer',
      );
    }

    if (parsed.hasPort && (parsed.port < 1 || parsed.port > 65535)) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'remoteDnsServer',
      );
    }
  }
}

/// Builds a complete, zero-logging Android Xray-core JSON configuration using
/// Xray's native `tun` inbound (`xray.tun.fd` is injected per start in Kotlin).
class AndroidXrayConfigBuilder implements RuntimeConfigBuilder {
  const AndroidXrayConfigBuilder({
    this.options = const AndroidXrayTunOptions(),
    XrayConfigGenerator generator = const XrayConfigGenerator(),
    XrayConfigValidator validator = const XrayConfigValidator(),
  })  : _generator = generator,
        _validator = validator;

  final AndroidXrayTunOptions options;
  final XrayConfigGenerator _generator;
  final XrayConfigValidator _validator;

  @override
  Map<String, dynamic> build(Profile profile) {
    options.validate();

    final tunTag = options.tunTag.trim();
    final interfaceName = options.interfaceName.trim();
    final proxyTag = options.proxyTag.trim();
    final directTag = options.directTag.trim();
    final dnsOutboundTag = options.dnsOutboundTag.trim();
    final remoteDns = options.remoteDnsServer.trim();

    final inbounds = <Map<String, dynamic>>[
      <String, dynamic>{
        'tag': tunTag,
        'port': 0,
        'protocol': 'tun',
        'settings': <String, dynamic>{
          'name': interfaceName,
          'mtu': options.mtu,
        },
        'sniffing': <String, dynamic>{
          'enabled': true,
          'destOverride': <String>['http', 'tls', 'quic'],
        },
      },
    ];

    final dns = <String, dynamic>{
      'servers': <String>[remoteDns],
      'queryStrategy': 'UseIP',
    };

    final routing = <String, dynamic>{
      'domainStrategy': 'IPIfNonMatch',
      'rules': <Map<String, dynamic>>[
        <String, dynamic>{
          'type': 'field',
          'inboundTag': <String>[tunTag],
          'port': 53,
          'outboundTag': dnsOutboundTag,
        },
        <String, dynamic>{
          'type': 'field',
          'network': 'tcp,udp',
          'outboundTag': proxyTag,
        },
      ],
    };

    final config = _generator.generate(
      profile,
      options: XrayConfigOptions(
        proxyTag: proxyTag,
        includeDirectOutbound: true,
        directTag: directTag,
        inbounds: inbounds,
        dns: dns,
        routing: routing,
      ),
    );

    final outbounds = List<Map<String, dynamic>>.from(
      config['outbounds'] as List<dynamic>,
    )..add(<String, dynamic>{
        'tag': dnsOutboundTag,
        'protocol': 'dns',
      });
    config['outbounds'] = outbounds;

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