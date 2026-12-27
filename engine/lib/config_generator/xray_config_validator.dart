import 'dart:convert';

import '../models/models.dart';

const Set<String> _xrayProxyProtocols = <String>{
  'vless',
  'vmess',
  'trojan',
  'shadowsocks',
  'hysteria',
};

class XrayConfigValidator {
  const XrayConfigValidator();

  /// Parses and validates a raw Xray JSON string without leaking payload in errors.
  void validateJsonString(String rawJson) {
    final Object? decoded;
    try {
      decoded = jsonDecode(rawJson);
    } catch (_) {
      throw const EngineException(EngineErrorCode.invalidJson, field: 'config');
    }

    if (decoded is! Map<String, dynamic>) {
      throw const EngineException(EngineErrorCode.invalidJson, field: 'config');
    }

    validate(decoded);
  }

  /// Validates an Xray-core configuration map.
  void validate(Map<String, dynamic> config) {
    _validateZeroLogging(config);
    _validateOutbounds(config);
    _validateOptionalSections(config);
  }

  void _validateZeroLogging(Map<String, dynamic> config) {
    final rawLog = config['log'];
    if (rawLog is! Map) {
      throw const EngineException(
        EngineErrorCode.loggingNotDisabled,
        field: 'log',
      );
    }

    if (rawLog['loglevel'] != 'none' ||
        rawLog['access'] != 'none' ||
        rawLog['error'] != 'none' ||
        rawLog['dnsLog'] != false) {
      throw const EngineException(
        EngineErrorCode.loggingNotDisabled,
        field: 'log',
      );
    }
  }

  void _validateOutbounds(Map<String, dynamic> config) {
    final rawOutbounds = config['outbounds'];
    if (rawOutbounds is! List || rawOutbounds.isEmpty) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'outbounds',
      );
    }

    final seenTags = <String>{};
    var hasProxyOutbound = false;

    for (final entry in rawOutbounds) {
      if (entry is! Map) {
        throw const EngineException(
          EngineErrorCode.invalidConfig,
          field: 'outbounds',
        );
      }

      final protocol = entry['protocol'];
      if (protocol is! String || protocol.trim().isEmpty) {
        throw const EngineException(
          EngineErrorCode.missingRequiredField,
          field: 'protocol',
        );
      }

      final tag = entry['tag'];
      if (tag is! String || tag.trim().isEmpty) {
        throw const EngineException(
          EngineErrorCode.missingRequiredField,
          field: 'tag',
        );
      }

      if (!seenTags.add(tag)) {
        throw const EngineException(
          EngineErrorCode.invalidConfig,
          field: 'tag',
        );
      }

      if (_xrayProxyProtocols.contains(protocol)) {
        hasProxyOutbound = true;
        _validateProxyOutbound(protocol, entry);
      }
    }

    if (!hasProxyOutbound) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'outbounds',
      );
    }
  }

  void _validateProxyOutbound(String protocol, Map<dynamic, dynamic> outbound) {
    final settings = outbound['settings'];
    if (settings is! Map) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'settings',
      );
    }

    final streamSettings = outbound['streamSettings'];
    switch (protocol) {
      case 'vless':
      case 'vmess':
        _validateVnextSettings(protocol, settings);
        break;
      case 'trojan':
        _validateTrojanSettings(settings);
        break;
      case 'shadowsocks':
        _validateShadowsocksSettings(settings);
        break;
      case 'hysteria':
        _validateHysteriaSettings(settings, streamSettings);
        break;
    }

    if (streamSettings != null) {
      if (streamSettings is! Map) {
        throw const EngineException(
          EngineErrorCode.invalidConfig,
          field: 'streamSettings',
        );
      }
      _validateStreamSettings(streamSettings);
    }
  }

  void _validateVnextSettings(
    String protocol,
    Map<dynamic, dynamic> settings,
  ) {
    final vnext = settings['vnext'];
    if (vnext is! List || vnext.isEmpty) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'vnext',
      );
    }

    for (final item in vnext) {
      if (item is! Map) {
        throw const EngineException(
          EngineErrorCode.invalidConfig,
          field: 'vnext',
        );
      }

      _validateServerAndPort(item);

      final users = item['users'];
      if (users is! List || users.isEmpty) {
        throw const EngineException(
          EngineErrorCode.missingRequiredField,
          field: 'uuid',
        );
      }

      for (final user in users) {
        if (user is! Map) {
          throw const EngineException(
            EngineErrorCode.invalidConfig,
            field: 'users',
          );
        }
        final id = user['id'];
        if (id is! String || id.trim().isEmpty) {
          throw const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'uuid',
          );
        }
        if (protocol == 'vless') {
          final encryption = user['encryption'];
          if (encryption is! String || encryption.trim().isEmpty) {
            throw const EngineException(
              EngineErrorCode.missingRequiredField,
              field: 'encryption',
            );
          }
        }
      }
    }
  }

  void _validateTrojanSettings(Map<dynamic, dynamic> settings) {
    final servers = settings['servers'];
    if (servers is! List || servers.isEmpty) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'servers',
      );
    }

    for (final item in servers) {
      if (item is! Map) {
        throw const EngineException(
          EngineErrorCode.invalidConfig,
          field: 'servers',
        );
      }
      _validateServerAndPort(item);

      final password = item['password'];
      if (password is! String || password.trim().isEmpty) {
        throw const EngineException(
          EngineErrorCode.missingRequiredField,
          field: 'password',
        );
      }
    }
  }

  void _validateShadowsocksSettings(Map<dynamic, dynamic> settings) {
    final servers = settings['servers'];
    if (servers is! List || servers.isEmpty) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'servers',
      );
    }

    for (final item in servers) {
      if (item is! Map) {
        throw const EngineException(
          EngineErrorCode.invalidConfig,
          field: 'servers',
        );
      }
      _validateServerAndPort(item);

      final method = item['method'];
      if (method is! String || method.trim().isEmpty) {
        throw const EngineException(
          EngineErrorCode.missingRequiredField,
          field: 'method',
        );
      }
      final password = item['password'];
      if (password is! String || password.trim().isEmpty) {
        throw const EngineException(
          EngineErrorCode.missingRequiredField,
          field: 'password',
        );
      }
    }
  }

  void _validateHysteriaSettings(
    Map<dynamic, dynamic> settings,
    Object? streamSettings,
  ) {
    if (settings['version'] != 2) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'version',
      );
    }
    _validateServerAndPort(settings);

    if (streamSettings is! Map) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'streamSettings',
      );
    }

    if (streamSettings['network'] != 'hysteria') {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'network',
      );
    }

    if (streamSettings['security'] != 'tls') {
      throw const EngineException(
        EngineErrorCode.unsupportedSecurity,
        field: 'security',
      );
    }

    final hysteriaSettings = streamSettings['hysteriaSettings'];
    if (hysteriaSettings is! Map || hysteriaSettings['version'] != 2) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'hysteriaSettings',
      );
    }

    final auth = hysteriaSettings['auth'];
    if (auth is! String || auth.trim().isEmpty) {
      throw const EngineException(
        EngineErrorCode.missingRequiredField,
        field: 'password',
      );
    }

    final finalmask = streamSettings['finalmask'];
    if (finalmask != null && finalmask is! Map) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'finalmask',
      );
    }
  }

  void _validateServerAndPort(Map<dynamic, dynamic> endpoint) {
    final address = endpoint['address'];
    if (address is! String || address.trim().isEmpty) {
      throw const EngineException(
        EngineErrorCode.missingRequiredField,
        field: 'server',
      );
    }

    final port = endpoint['port'];
    if (port is! int || port < 1 || port > 65535) {
      throw const EngineException(EngineErrorCode.invalidPort, field: 'port');
    }
  }

  void _validateStreamSettings(Map<dynamic, dynamic> streamSettings) {
    final security = streamSettings['security'];
    if (security == 'reality') {
      final reality = streamSettings['realitySettings'];
      if (reality is! Map) {
        throw const EngineException(
          EngineErrorCode.missingRequiredField,
          field: 'publicKey',
        );
      }
      final key = reality['password'] ?? reality['publicKey'];
      if (key is! String || key.trim().isEmpty) {
        throw const EngineException(
          EngineErrorCode.missingRequiredField,
          field: 'publicKey',
        );
      }
    } else if (security == 'tls') {
      final tls = streamSettings['tlsSettings'];
      if (tls != null && tls is! Map) {
        throw const EngineException(
          EngineErrorCode.invalidConfig,
          field: 'tlsSettings',
        );
      }
    }
  }

  void _validateOptionalSections(Map<String, dynamic> config) {
    final inbounds = config['inbounds'];
    if (inbounds != null) {
      if (inbounds is! List || inbounds.any((item) => item is! Map)) {
        throw const EngineException(
          EngineErrorCode.invalidConfig,
          field: 'inbounds',
        );
      }
    }

    final dns = config['dns'];
    if (dns != null && dns is! Map) {
      throw const EngineException(EngineErrorCode.invalidConfig, field: 'dns');
    }

    final routing = config['routing'];
    if (routing != null && routing is! Map) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'routing',
      );
    }

    final env = config['env'];
    if (env != null) {
      if (env is! Map) {
        throw const EngineException(
          EngineErrorCode.invalidConfig,
          field: 'env',
        );
      }
      for (final entry in env.entries) {
        if (entry.key is! String ||
            (entry.key as String).trim().isEmpty ||
            entry.value is! String) {
          throw const EngineException(
            EngineErrorCode.invalidConfig,
            field: 'env',
          );
        }
      }
    }
  }
}
