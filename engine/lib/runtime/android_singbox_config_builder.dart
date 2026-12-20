import 'dart:convert';

import '../config_generator/config_generator.dart';
import '../models/models.dart';
import 'vpn_runtime.dart';

class AndroidTunOptions {
  const AndroidTunOptions({
    this.interfaceName = 'tun0',
    this.ipv4Address = '172.19.0.1/30',
    this.ipv6Address = 'fdfe:dcba:9876::1/126',
    this.mtu = 9000,
    this.remoteDnsAddress = 'https://1.1.1.1/dns-query',
    this.proxyTag = 'proxy',
  });

  final String interfaceName;
  final String ipv4Address;
  final String ipv6Address;
  final int mtu;

  /// Encrypted DNS endpoint (`https://` or `tls://`) routed strictly through the proxy tunnel.
  final String remoteDnsAddress;

  final String proxyTag;
}

/// Builds a validated Android sing-box configuration on top of [SingboxConfigGenerator].
///
/// Security & zero-leak guarantees:
/// - `log.disabled` is strictly `true` (enforced by [SingboxConfigGenerator] and [SingboxConfigValidator]).
/// - Both IPv4 and IPv6 addresses are assigned to the TUN interface so IPv6 traffic
///   cannot bypass the tunnel.
/// - No `direct` outbound and no plain/local external DNS servers are included.
/// - All DNS traffic is hijacked and routed via `detour: proxyTag`.
/// - All remaining traffic is routed via `route.final: proxyTag` with `strict_route: true`.
///
/// NOTE (Phase 4c - libbox integration):
/// Domain resolver bootstrap for resolving a profile's own server hostname (when
/// `profile.server` is a domain name rather than an IP address) still needs to be
/// finalized and verified on a real Android device with `libbox` in step 4c
/// (e.g. via platform/protected socket resolution or a dedicated bootstrap resolver)
/// to ensure domain-based profiles connect cleanly without DNS bootstrap loops.
class AndroidSingboxConfigBuilder implements RuntimeConfigBuilder {
  const AndroidSingboxConfigBuilder({
    this.options = const AndroidTunOptions(),
    SingboxConfigGenerator generator = const SingboxConfigGenerator(),
    SingboxConfigValidator validator = const SingboxConfigValidator(),
  })  : _generator = generator,
        _validator = validator;

  final AndroidTunOptions options;
  final SingboxConfigGenerator _generator;
  final SingboxConfigValidator _validator;

  @override
  Map<String, dynamic> build(Profile profile) {
    _validateOptions();

    final proxyTag = options.proxyTag.trim();
    final interfaceName = options.interfaceName.trim();
    final ipv4Address = options.ipv4Address.trim();
    final ipv6Address = options.ipv6Address.trim();
    final remoteDnsAddress = options.remoteDnsAddress.trim();

    final inbounds = <Map<String, dynamic>>[
      <String, dynamic>{
        'type': 'tun',
        'tag': 'tun-in',
        'interface_name': interfaceName,
        'address': <String>[ipv4Address, ipv6Address],
        'mtu': options.mtu,
        'auto_route': true,
        'strict_route': true,
        'stack': 'system',
      },
    ];

    // NOTE (4c): Bootstrap DNS resolution for domain-based profile servers will be
    // finalized and tested against real `libbox` behavior on Android in step 4c.
    final dns = <String, dynamic>{
      'servers': <Map<String, dynamic>>[
        <String, dynamic>{
          'tag': 'remote-dns',
          'address': remoteDnsAddress,
          'detour': proxyTag,
        },
      ],
      'final': 'remote-dns',
      'independent_cache': true,
    };

    final route = <String, dynamic>{
      'rules': <Map<String, dynamic>>[
        <String, dynamic>{'action': 'sniff'},
        <String, dynamic>{
          'protocol': 'dns',
          'action': 'hijack-dns',
        },
      ],
      'final': proxyTag,
      'auto_detect_interface': true,
    };

    final config = _generator.generate(
      profile,
      options: SingboxConfigOptions(
        proxyTag: proxyTag,
        includeDirectOutbound: false,
        inbounds: inbounds,
        dns: dns,
        route: route,
      ),
    );

    _validator.validate(config);
    return config;
  }

  @override
  String buildJson(Profile profile, {bool pretty = false}) {
    final config = build(profile);
    final jsonText = pretty
        ? const JsonEncoder.withIndent('  ').convert(config)
        : jsonEncode(config);
    _validator.validateJsonString(jsonText);
    return jsonText;
  }

  void _validateOptions() {
    if (options.interfaceName.trim().isEmpty) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'interfaceName',
      );
    }
    if (options.ipv4Address.trim().isEmpty) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'ipv4Address',
      );
    }
    if (options.ipv6Address.trim().isEmpty) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'ipv6Address',
      );
    }
    if (options.mtu < 1280 || options.mtu > 65535) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'mtu',
      );
    }

    final dnsAddress = options.remoteDnsAddress.trim();
    final dnsLower = dnsAddress.toLowerCase();
    if (dnsAddress.isEmpty ||
        (!dnsLower.startsWith('https://') && !dnsLower.startsWith('tls://'))) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'dns',
      );
    }

    if (options.proxyTag.trim().isEmpty) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'tag',
      );
    }
  }
}