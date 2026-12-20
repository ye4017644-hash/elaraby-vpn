import 'dart:convert';

import '../models/models.dart';
import 'parser_limits.dart';

final RegExp _hostnamePattern = RegExp(r'^[a-zA-Z0-9.-]+$');
final RegExp _whitespaceOrControl = RegExp(r'[\s\x00-\x1F\x7F]');

/// Validates and trims a server host (domain, IPv4, or IPv6).
String validateAndNormalizeHost(String? rawHost) {
  if (rawHost == null) {
    throw const EngineException(
      EngineErrorCode.missingRequiredField,
      field: 'server',
    );
  }
  var host = rawHost.trim();
  if (host.isEmpty) {
    throw const EngineException(
      EngineErrorCode.missingRequiredField,
      field: 'server',
    );
  }
  if (_whitespaceOrControl.hasMatch(host) ||
      host.contains('/') ||
      host.contains('?') ||
      host.contains('#') ||
      host.contains('@')) {
    throw const EngineException(EngineErrorCode.invalidHost, field: 'server');
  }

  if (host.startsWith('[') && host.endsWith(']')) {
    host = host.substring(1, host.length - 1);
  }

  if (host.contains(':')) {
    try {
      Uri.parseIPv6Address(host);
    } catch (_) {
      throw const EngineException(EngineErrorCode.invalidHost, field: 'server');
    }
    return host;
  }

  if (!_hostnamePattern.hasMatch(host) ||
      host.startsWith('.') ||
      host.contains('..')) {
    throw const EngineException(EngineErrorCode.invalidHost, field: 'server');
  }

  final stripped = host.replaceAll('.', '');
  if (stripped.isEmpty) {
    throw const EngineException(EngineErrorCode.invalidHost, field: 'server');
  }

  return host;
}

/// Validates that port is within the valid TCP/UDP range (1..65535).
int validatePort(int? port) {
  if (port == null || port < 1 || port > 65535) {
    throw const EngineException(EngineErrorCode.invalidPort, field: 'port');
  }
  return port;
}

/// Parses a port from int or numeric string safely.
int parsePortValue(Object? rawPort) {
  if (rawPort is int) {
    return validatePort(rawPort);
  }
  if (rawPort is String) {
    final parsed = int.tryParse(rawPort.trim());
    return validatePort(parsed);
  }
  throw const EngineException(EngineErrorCode.invalidPort, field: 'port');
}

/// Normalizes a server host for equivalence comparison:
/// trims whitespace, converts to lowercase, and strips trailing dots.
String normalizeHostForComparison(String host) {
  var normalized = host.trim().toLowerCase();
  while (normalized.endsWith('.')) {
    normalized = normalized.substring(0, normalized.length - 1);
  }
  return normalized;
}

String? _normalizeOptionalHostForComparison(String? host) {
  if (host == null) return null;
  final normalized = normalizeHostForComparison(host);
  return normalized.isEmpty ? null : normalized;
}

/// Compares ALL connection-affecting fields of two profiles without exception.
/// Ignores only: id, name, source, subscriptionId, createdAt, updatedAt.
bool areConnectionEquivalent(Profile a, Profile b) {
  return a.protocol == b.protocol &&
      normalizeHostForComparison(a.server) ==
          normalizeHostForComparison(b.server) &&
      a.port == b.port &&
      a.uuid == b.uuid &&
      a.password == b.password &&
      a.method == b.method &&
      a.flow == b.flow &&
      a.alterId == b.alterId &&
      a.vmessSecurity == b.vmessSecurity &&
      a.transport == b.transport &&
      a.transportPath == b.transportPath &&
      _normalizeOptionalHostForComparison(a.transportHost) ==
          _normalizeOptionalHostForComparison(b.transportHost) &&
      a.grpcServiceName == b.grpcServiceName &&
      a.security == b.security &&
      _normalizeOptionalHostForComparison(a.sni) ==
          _normalizeOptionalHostForComparison(b.sni) &&
      _stringListEquals(a.alpn, b.alpn) &&
      a.fingerprint == b.fingerprint &&
      a.publicKey == b.publicKey &&
      a.shortId == b.shortId &&
      a.spiderX == b.spiderX &&
      a.allowInsecure == b.allowInsecure &&
      a.obfsType == b.obfsType &&
      a.obfsPassword == b.obfsPassword;
}

/// Safely enforces max URI length and parses a URI without leaking raw text on error.
Uri parseUriSafe(String rawUri) {
  final trimmed = rawUri.trim();
  if (trimmed.isEmpty) {
    throw const EngineException(EngineErrorCode.invalidUri, field: 'uri');
  }
  if (trimmed.length > ParserLimits.maxUriLength) {
    throw const EngineException(EngineErrorCode.inputTooLarge, field: 'uri');
  }
  try {
    return Uri.parse(trimmed);
  } catch (_) {
    throw const EngineException(EngineErrorCode.invalidUri, field: 'uri');
  }
}

/// Decodes standard or URL-safe Base64 into UTF-8 text without leaking input on error.
String decodeBase64Safe(String input, {String? field}) {
  final cleaned = input.replaceAll(RegExp(r'\s+'), '');
  if (cleaned.isEmpty) {
    throw EngineException(EngineErrorCode.invalidEncoding, field: field);
  }
  final normalized = cleaned.replaceAll('-', '+').replaceAll('_', '/');
  final remainder = normalized.length % 4;
  if (remainder == 1) {
    throw EngineException(EngineErrorCode.invalidEncoding, field: field);
  }
  final padded = remainder == 0
      ? normalized
      : normalized.padRight(normalized.length + (4 - remainder), '=');

  try {
    final bytes = base64Decode(padded);
    return utf8.decode(bytes);
  } catch (_) {
    throw EngineException(EngineErrorCode.invalidEncoding, field: field);
  }
}

/// Percent-decodes a URI component safely without leaking raw text on error.
String decodeUriComponentSafe(String input, {String? field}) {
  try {
    return Uri.decodeComponent(input);
  } catch (_) {
    throw EngineException(EngineErrorCode.invalidUri, field: field);
  }
}

String? nullIfEmpty(String? value) {
  if (value == null) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

List<String> parseAlpn(String? raw) {
  final cleaned = nullIfEmpty(raw);
  if (cleaned == null) return const <String>[];
  return cleaned
      .split(',')
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toList(growable: false);
}

bool parseBoolFlag(String? raw, {bool defaultValue = false}) {
  final cleaned = nullIfEmpty(raw)?.toLowerCase();
  if (cleaned == null) return defaultValue;
  if (cleaned == '1' || cleaned == 'true' || cleaned == 'yes') return true;
  if (cleaned == '0' || cleaned == 'false' || cleaned == 'no') return false;
  return defaultValue;
}

TransportType parseTransportOrThrow(
  String? raw, {
  TransportType fallback = TransportType.tcp,
}) {
  final cleaned = nullIfEmpty(raw);
  if (cleaned == null) return fallback;
  final parsed = TransportType.tryParse(cleaned);
  if (parsed == null) {
    throw const EngineException(
      EngineErrorCode.unsupportedTransport,
      field: 'transport',
    );
  }
  return parsed;
}

SecurityType parseSecurityOrThrow(
  String? raw, {
    SecurityType fallback = SecurityType.none,
}) {
  final cleaned = nullIfEmpty(raw);
  if (cleaned == null) return fallback;
  final parsed = SecurityType.tryParse(cleaned);
  if (parsed == null) {
    throw const EngineException(
      EngineErrorCode.unsupportedSecurity,
      field: 'security',
    );
  }
  return parsed;
}

String resolveProfileName({
  required String? rawFragment,
  required VpnProtocol protocol,
  required String host,
  required int port,
}) {
  if (rawFragment != null && rawFragment.trim().isNotEmpty) {
    final decoded = decodeUriComponentSafe(rawFragment, field: 'name').trim();
    if (decoded.isNotEmpty) return decoded;
  }
  return '${protocol.wireName.toUpperCase()} $host:$port';
}

bool _stringListEquals(List<String> a, List<String> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}