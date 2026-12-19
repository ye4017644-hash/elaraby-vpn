import 'dart:convert';

import '../models/models.dart';
import 'config_validator.dart';
import 'hysteria2_outbound_builder.dart';
import 'shadowsocks_outbound_builder.dart';
import 'trojan_outbound_builder.dart';
import 'vless_outbound_builder.dart';
import 'vmess_outbound_builder.dart';

class SingboxConfigOptions {
  const SingboxConfigOptions({
    this.proxyTag = 'proxy',
    this.includeDirectOutbound = true,
    this.directTag = 'direct',
    this.inbounds,
    this.dns,
    this.route,
  });

  final String proxyTag;
  final bool includeDirectOutbound;
  final String directTag;

  /// Optional platform-specific sections supplied by Android/Windows runtimes later.
  final List<Map<String, dynamic>>? inbounds;
  final Map<String, dynamic>? dns;
  final Map<String, dynamic>? route;
}

class SingboxConfigGenerator {
  const SingboxConfigGenerator({
    SingboxConfigValidator validator = const SingboxConfigValidator(),
  }) : _validator = validator;

  final SingboxConfigValidator _validator;

  /// Builds only the proxy outbound object for the given [profile].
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
        return buildVlessOutbound(profile, tag: normalizedTag);
      case VpnProtocol.vmess:
        return buildVmessOutbound(profile, tag: normalizedTag);
      case VpnProtocol.trojan:
        return buildTrojanOutbound(profile, tag: normalizedTag);
      case VpnProtocol.shadowsocks:
        return buildShadowsocksOutbound(profile, tag: normalizedTag);
      case VpnProtocol.hysteria2:
        return buildHysteria2Outbound(profile, tag: normalizedTag);
    }
  }

  /// Generates and validates a platform-agnostic sing-box configuration map.
  Map<String, dynamic> generate(
    Profile profile, {
    SingboxConfigOptions options = const SingboxConfigOptions(),
  }) {
    final proxyOutbound = buildProxyOutbound(profile, tag: options.proxyTag);

    final outbounds = <Map<String, dynamic>>[
      proxyOutbound,
      if (options.includeDirectOutbound)
        <String, dynamic>{
          'type': 'direct',
          'tag': options.directTag,
        },
    ];

    final config = <String, dynamic>{
      // Mandatory zero-logging policy; cannot be disabled via options.
      'log': <String, dynamic>{
        'disabled': true,
      },
      if (options.dns != null) 'dns': options.dns,
      if (options.inbounds != null && options.inbounds!.isNotEmpty)
        'inbounds': options.inbounds,
      'outbounds': outbounds,
      if (options.route != null) 'route': options.route,
    };

    _validator.validate(config);
    return config;
  }

  /// Generates, validates, and serializes a sing-box configuration as JSON.
  String generateJson(
    Profile profile, {
    SingboxConfigOptions options = const SingboxConfigOptions(),
    bool pretty = false,
  }) {
    final config = generate(profile, options: options);
    if (pretty) {
      return const JsonEncoder.withIndent('  ').convert(config);
    }
    return jsonEncode(config);
  }
}