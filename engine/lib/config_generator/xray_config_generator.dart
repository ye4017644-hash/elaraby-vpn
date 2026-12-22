import 'dart:convert';

import '../models/models.dart';
import 'xray_config_validator.dart';
import 'xray_outbound_builders.dart';

class XrayConfigOptions {
  const XrayConfigOptions({
    this.proxyTag = 'proxy',
    this.includeDirectOutbound = true,
    this.directTag = 'direct',
    this.includeBlockOutbound = false,
    this.blockTag = 'block',
    this.inbounds,
    this.dns,
    this.routing,
    this.env,
  });

  final String proxyTag;
  final bool includeDirectOutbound;
  final String directTag;
  final bool includeBlockOutbound;
  final String blockTag;

  /// Optional platform-specific sections supplied by Android/Windows runtimes.
  final List<Map<String, dynamic>>? inbounds;
  final Map<String, dynamic>? dns;
  final Map<String, dynamic>? routing;
  final Map<String, String>? env;
}

class XrayConfigGenerator {
  const XrayConfigGenerator({
    XrayConfigValidator validator = const XrayConfigValidator(),
  }) : _validator = validator;

  final XrayConfigValidator _validator;

  /// Builds only the Xray proxy outbound object for the given [profile].
  Map<String, dynamic> buildProxyOutbound(
    Profile profile, {
    String tag = 'proxy',
  }) {
    final normalizedTag = tag.trim();
    if (normalizedTag.isEmpty) {
      throw const EngineException(
        EngineErrorCode.missingRequiredField,
        field: 'tag',
      );
    }

    switch (profile.protocol) {
      case VpnProtocol.vless:
        return buildXrayVlessOutbound(profile, tag: normalizedTag);
      case VpnProtocol.vmess:
        return buildXrayVmessOutbound(profile, tag: normalizedTag);
      case VpnProtocol.trojan:
        return buildXrayTrojanOutbound(profile, tag: normalizedTag);
      case VpnProtocol.shadowsocks:
        return buildXrayShadowsocksOutbound(profile, tag: normalizedTag);
      case VpnProtocol.hysteria2:
        throw const EngineException(
          EngineErrorCode.unsupportedProtocol,
          field: 'protocol',
        );
    }
  }

  /// Generates and validates a platform-agnostic Xray-core configuration map.
  Map<String, dynamic> generate(
    Profile profile, {
    XrayConfigOptions options = const XrayConfigOptions(),
  }) {
    final proxyOutbound = buildProxyOutbound(profile, tag: options.proxyTag);

    final outbounds = <Map<String, dynamic>>[
      proxyOutbound,
      if (options.includeDirectOutbound)
        <String, dynamic>{
          'tag': options.directTag,
          'protocol': 'freedom',
          'settings': <String, dynamic>{},
        },
      if (options.includeBlockOutbound)
        <String, dynamic>{
          'tag': options.blockTag,
          'protocol': 'blackhole',
          'settings': <String, dynamic>{},
        },
    ];

    final config = <String, dynamic>{
      // Mandatory zero-logging policy; cannot be overridden via options.
      'log': <String, dynamic>{
        'loglevel': 'none',
        'access': 'none',
        'error': 'none',
        'dnsLog': false,
      },
      if (options.env != null && options.env!.isNotEmpty)
        'env': Map<String, String>.from(options.env!),
      if (options.dns != null) 'dns': options.dns,
      if (options.inbounds != null && options.inbounds!.isNotEmpty)
        'inbounds': options.inbounds,
      'outbounds': outbounds,
      if (options.routing != null) 'routing': options.routing,
    };

    _validator.validate(config);
    return config;
  }

  /// Generates, validates, and serializes an Xray-core configuration as JSON.
  String generateJson(
    Profile profile, {
    XrayConfigOptions options = const XrayConfigOptions(),
    bool pretty = false,
  }) {
    final config = generate(profile, options: options);
    if (pretty) {
      return const JsonEncoder.withIndent('  ').convert(config);
    }
    return jsonEncode(config);
  }
}