import 'dart:convert';

import '../config_generator/config_generator.dart';
import '../models/models.dart';
import 'vpn_runtime.dart';

/// Supported Windows connection modes for Xray-core.
enum WindowsConnectionMode {
  /// Local loopback SOCKS5 + HTTP proxy combined with per-user Windows System
  /// Proxy (no Administrator privileges required).
  systemProxy,

  /// Full-device TUN interface via official Wintun driver and Xray native
  /// `tun` inbound (requires Administrator privileges).
  tun,
}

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

/// Platform-specific Windows TUN options for Xray-core native `tun` inbound
/// powered by Wintun.
class WindowsXrayTunOptions {
  const WindowsXrayTunOptions({
    this.tunTag = 'tun-in',
    this.interfaceName = defaultInterfaceName,
    this.adapterGuid = defaultAdapterGuid,
    this.mtu = 1500,
    this.gatewayAddresses = const <String>[
      '172.19.0.1/30',
      'fdfe:dcba:9876::1/126',
    ],
    this.tunDnsServers = const <String>['1.1.1.1'],
    this.autoSystemRoutingTable = const <String>['0.0.0.0/0', '::/0'],
    this.autoOutboundsInterface = 'auto',
    this.remoteDnsServer = 'https://1.1.1.1/dns-query',
    this.proxyTag = 'proxy',
    this.directTag = 'direct',
    this.blockTag = 'block',
    this.dnsOutboundTag = 'dns-out',
    this.bypassPrivateNetworks = true,
    this.outboundInterfaceName,
  });

  static const String defaultInterfaceName = 'elaraby-tun';
  static const String defaultAdapterGuid =
      'a7c4e9b2-3f18-4d6e-9a21-6c8b5e0f4d12';

  final String tunTag;
  final String interfaceName;
  final String adapterGuid;
  final int mtu;
  final List<String> gatewayAddresses;
  final List<String> tunDnsServers;
  final List<String> autoSystemRoutingTable;
  final String autoOutboundsInterface;
  final String remoteDnsServer;
  final String proxyTag;
  final String directTag;
  final String blockTag;
  final String dnsOutboundTag;
  final bool bypassPrivateNetworks;

  /// Optional physical Windows network interface name bound on the proxy/direct
  /// outbounds (`streamSettings.sockopt.interface`) to prevent routing loops.
  final String? outboundInterfaceName;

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

    final tags = <String>[
      tunTag.trim(),
      proxyTag.trim(),
      directTag.trim(),
      blockTag.trim(),
      dnsOutboundTag.trim(),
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

/// Builds a complete, zero-logging Windows Xray-core JSON configuration for
/// either System Proxy mode (local loopback SOCKS5 + HTTP inbounds) or TUN mode
/// (Wintun-backed native `tun` inbound with DoH DNS routing).
class WindowsXrayConfigBuilder implements RuntimeConfigBuilder {
  const WindowsXrayConfigBuilder({
    this.mode = WindowsConnectionMode.systemProxy,
    this.options = const WindowsXrayProxyOptions(),
    this.tunOptions = const WindowsXrayTunOptions(),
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

  final WindowsConnectionMode mode;
  final WindowsXrayProxyOptions options;
  final WindowsXrayTunOptions tunOptions;
  final XrayConfigGenerator _generator;
  final XrayConfigValidator _validator;

  @override
  Map<String, dynamic> build(Profile profile) {
    return switch (mode) {
      WindowsConnectionMode.systemProxy => _buildSystemProxyConfig(profile),
      WindowsConnectionMode.tun => _buildTunConfig(profile),
    };
  }

  Map<String, dynamic> _buildSystemProxyConfig(Profile profile) {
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

  Map<String, dynamic> _buildTunConfig(Profile profile) {
    tunOptions.validate();

    final tunTag = tunOptions.tunTag.trim();
    final interfaceName = tunOptions.interfaceName.trim();
    final proxyTag = tunOptions.proxyTag.trim();
    final directTag = tunOptions.directTag.trim();
    final blockTag = tunOptions.blockTag.trim();
    final dnsOutboundTag = tunOptions.dnsOutboundTag.trim();
    final remoteDns = tunOptions.remoteDnsServer.trim();
    final bindInterface = tunOptions.outboundInterfaceName?.trim();

    final inbounds = <Map<String, dynamic>>[
      <String, dynamic>{
        'tag': tunTag,
        'port': 0,
        'protocol': 'tun',
        'settings': <String, dynamic>{
          'name': interfaceName,
          if (tunOptions.adapterGuid.trim().isNotEmpty)
            'guid': tunOptions.adapterGuid.trim(),
          'mtu': tunOptions.mtu,
          'gateway': List<String>.from(tunOptions.gatewayAddresses),
          'dns': List<String>.from(tunOptions.tunDnsServers),
          'autoSystemRoutingTable':
              List<String>.from(tunOptions.autoSystemRoutingTable),
          'autoOutboundsInterface': tunOptions.autoOutboundsInterface,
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

    final rules = <Map<String, dynamic>>[
      <String, dynamic>{
        'type': 'field',
        'inboundTag': <String>[tunTag],
        'port': 53,
        'outboundTag': dnsOutboundTag,
      },
      if (tunOptions.bypassPrivateNetworks) ...<Map<String, dynamic>>[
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
        'inboundTag': <String>[tunTag],
        'network': 'tcp,udp',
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
        dns: dns,
        routing: routing,
      ),
    );

    final outbounds = List<Map<String, dynamic>>.from(
      config['outbounds'] as List<dynamic>,
    );

    if (bindInterface != null && bindInterface.isNotEmpty) {
      for (final outbound in outbounds) {
        final tag = outbound['tag'];
        if (tag == proxyTag || tag == directTag) {
          final existingStream = outbound['streamSettings'];
          final streamSettings = existingStream is Map<String, dynamic>
              ? Map<String, dynamic>.from(existingStream)
              : <String, dynamic>{};
          final existingSockopt = streamSettings['sockopt'];
          final sockopt = existingSockopt is Map<String, dynamic>
              ? Map<String, dynamic>.from(existingSockopt)
              : <String, dynamic>{};
          sockopt['interface'] = bindInterface;
          streamSettings['sockopt'] = sockopt;
          outbound['streamSettings'] = streamSettings;
        }
      }
    }

    outbounds.add(<String, dynamic>{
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
