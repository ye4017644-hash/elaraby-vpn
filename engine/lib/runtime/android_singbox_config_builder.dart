import 'dart:convert';

import '../config_generator/config_generator.dart';
import '../models/models.dart';
import '../parser/parser_helpers.dart';
import 'vpn_runtime.dart';

final RegExp _dnsWhitespaceOrControl = RegExp(r'[\s\x00-\x1F\x7F]');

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
  /// Supports IPv4, domain, or bracketed IPv6 hosts (e.g. `https://[2606:4700:4700::1111]/dns-query`).
  final String remoteDnsAddress;

  final String proxyTag;
}

class _ParsedRemoteDns {
  const _ParsedRemoteDns({
    required this.type,
    required this.server,
    required this.serverPort,
    this.path,
  });

  final String type;
  final String server;
  final int serverPort;
  final String? path;
}

/// Builds a validated Android sing-box 1.14.10 configuration on top of [SingboxConfigGenerator].
///
/// Security & zero-leak guarantees:
/// - `log.disabled` is strictly `true` (enforced by [SingboxConfigGenerator] and [SingboxConfigValidator]).
/// - Both IPv4 and IPv6 addresses are assigned to the TUN interface so IPv6 traffic
///   cannot bypass the tunnel.
/// - No `direct` outbound and no plain/local external DNS servers are included.
/// - Uses sing-box 1.14.10 typed DNS server syntax (`type` / `server` / `server_port`)
///   with all DNS traffic hijacked and routed via `detour: proxyTag`.
/// - All remaining traffic is routed via `route.final: proxyTag` with `strict_route: true`.
///
/// MANDATORY OPEN DECISION BEFORE 4d (Real-device connection test):
/// Before running the real-device connection test in 4d, we must make an explicit
/// architectural decision on how sing-box 1.14.10 resolves domain-based profile
/// servers (`domain_resolver` / `default_domain_resolver` or protected platform
/// socket resolution) so domain-based profiles connect without DNS bootstrap loops
/// and without leaking user DNS traffic outside the tunnel.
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
    final parsedDns = _validateAndParseOptions();

    final proxyTag = options.proxyTag.trim();
    final interfaceName = options.interfaceName.trim();
    final ipv4Address = options.ipv4Address.trim();
    final ipv6Address = options.ipv6Address.trim();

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

    final dnsServer = <String, dynamic>{
      'type': parsedDns.type,
      'tag': 'remote-dns',
      'server': parsedDns.server,
      'server_port': parsedDns.serverPort,
      if (parsedDns.path != null) 'path': parsedDns.path,
      'detour': proxyTag,
    };

    final dns = <String, dynamic>{
      'servers': <Map<String, dynamic>>[dnsServer],
      'final': 'remote-dns',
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

  _ParsedRemoteDns _validateAndParseOptions() {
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
    if (options.proxyTag.trim().isEmpty) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'tag',
      );
    }

    return _parseRemoteDnsAddress(options.remoteDnsAddress);
  }

  _ParsedRemoteDns _parseRemoteDnsAddress(String rawAddress) {
    final dnsAddress = rawAddress.trim();
    if (dnsAddress.isEmpty ||
        _dnsWhitespaceOrControl.hasMatch(dnsAddress) ||
        dnsAddress.contains('?') ||
        dnsAddress.contains('#')) {
      throw const EngineException(EngineErrorCode.invalidConfig, field: 'dns');
    }

    final lower = dnsAddress.toLowerCase();
    final String scheme;
    if (lower.startsWith('https://')) {
      scheme = 'https';
    } else if (lower.startsWith('tls://')) {
      scheme = 'tls';
    } else {
      throw const EngineException(EngineErrorCode.invalidConfig, field: 'dns');
    }

    final afterScheme = dnsAddress.substring(scheme.length + 3);
    final slashIndex = afterScheme.indexOf('/');
    final authority =
        slashIndex == -1 ? afterScheme : afterScheme.substring(0, slashIndex);
    if (authority.isEmpty ||
        authority.contains('@') ||
        authority.endsWith(':')) {
      throw const EngineException(EngineErrorCode.invalidConfig, field: 'dns');
    }

    final Uri uri;
    final int serverPort;
    try {
      final parsed = Uri.tryParse(dnsAddress);
      if (parsed == null ||
          parsed.userInfo.isNotEmpty ||
          parsed.hasQuery ||
          parsed.hasFragment ||
          parsed.host.isEmpty) {
        throw const EngineException(
          EngineErrorCode.invalidConfig,
          field: 'dns',
        );
      }
      uri = parsed;

      if (uri.hasPort) {
        final port = uri.port;
        if (port < 1 || port > 65535) {
          throw const EngineException(
            EngineErrorCode.invalidConfig,
            field: 'dns',
          );
        }
        serverPort = port;
      } else {
        serverPort = scheme == 'https' ? 443 : 853;
      }
    } on EngineException {
      rethrow;
    } catch (_) {
      throw const EngineException(EngineErrorCode.invalidConfig, field: 'dns');
    }

    final String server;
    try {
      server = validateAndNormalizeHost(uri.host);
    } on EngineException {
      throw const EngineException(EngineErrorCode.invalidConfig, field: 'dns');
    }

    if (scheme == 'tls') {
      if (uri.path.isNotEmpty) {
        throw const EngineException(
          EngineErrorCode.invalidConfig,
          field: 'dns',
        );
      }
      return _ParsedRemoteDns(
        type: 'tls',
        server: server,
        serverPort: serverPort,
      );
    }

    final resolvedPath = uri.path.isEmpty ? '/dns-query' : uri.path;
    return _ParsedRemoteDns(
      type: 'https',
      server: server,
      serverPort: serverPort,
      path: resolvedPath,
    );
  }
}