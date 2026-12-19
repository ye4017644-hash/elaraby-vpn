import 'dart:convert';

import '../models/models.dart';

const Set<String> _proxyOutboundTypes = <String>{
  'vless',
  'vmess',
  'trojan',
  'shadowsocks',
  'hysteria2',
};

class SingboxConfigValidator {
  const SingboxConfigValidator();

  /// Parses and validates a raw JSON string without leaking payload in errors.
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

  /// Validates a sing-box configuration map.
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

    if (rawLog['disabled'] != true) {
      throw const EngineException(
        EngineErrorCode.loggingNotDisabled,
        field: 'log',
      );
    }

    final output = rawLog['output'];
    if (output != null && output.toString().trim().isNotEmpty) {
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

      final type = entry['type'];
      if (type is! String || type.trim().isEmpty) {
        throw const EngineException(
          EngineErrorCode.missingRequiredField,
          field: 'type',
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

      if (_proxyOutboundTypes.contains(type)) {
        hasProxyOutbound = true;
        _validateProxyOutbound(type, entry);
      }
    }

    if (!hasProxyOutbound) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'outbounds',
      );
    }
  }

  void _validateProxyOutbound(String type, Map<dynamic, dynamic> outbound) {
    final server = outbound['server'];
    if (server is! String || server.trim().isEmpty) {
      throw const EngineException(
        EngineErrorCode.missingRequiredField,
        field: 'server',
      );
    }

    final port = outbound['server_port'];
    if (port is! int || port < 1 || port > 65535) {
      throw const EngineException(EngineErrorCode.invalidPort, field: 'port');
    }

    switch (type) {
      case 'vless':
      case 'vmess':
        final uuid = outbound['uuid'];
        if (uuid is! String || uuid.trim().isEmpty) {
          throw const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'uuid',
          );
        }
        break;

      case 'trojan':
        final password = outbound['password'];
        if (password is! String || password.trim().isEmpty) {
          throw const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'password',
          );
        }
        break;

      case 'shadowsocks':
        final method = outbound['method'];
        if (method is! String || method.trim().isEmpty) {
          throw const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'method',
          );
        }
        final password = outbound['password'];
        if (password is! String || password.trim().isEmpty) {
          throw const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'password',
          );
        }
        break;

      case 'hysteria2':
        final password = outbound['password'];
        if (password is! String || password.trim().isEmpty) {
          throw const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'password',
          );
        }
        final tls = outbound['tls'];
        if (tls is! Map || tls['enabled'] != true) {
          throw const EngineException(
            EngineErrorCode.unsupportedSecurity,
            field: 'security',
          );
        }
        break;
    }

    final tls = outbound['tls'];
    if (tls is Map) {
      final reality = tls['reality'];
      if (reality is Map && reality['enabled'] == true) {
        final pubKey = reality['public_key'];
        if (pubKey is! String || pubKey.trim().isEmpty) {
          throw const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'publicKey',
          );
        }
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

    final route = config['route'];
    if (route != null && route is! Map) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'route',
      );
    }
  }
}