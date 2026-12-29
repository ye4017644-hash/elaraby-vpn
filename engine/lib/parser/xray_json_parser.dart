import 'dart:convert';

import '../models/models.dart';
import 'parser_helpers.dart';
import 'parser_limits.dart';
import 'profile_id_generator.dart';
import 'subscription_parse_result.dart';

/// Parses standard Xray JSON configurations (single config object, array of
/// config objects, or standalone outbound object) into validated [Profile]
/// instances using only protocols, transports, and features supported by the
/// ELARABY Xray runtime.
class XrayJsonParser {
  XrayJsonParser({
    ProfileIdGenerator? idGenerator,
    EngineClock? clock,
  })  : _idGenerator = idGenerator ?? generateUuidV4,
        _clock = clock ?? defaultUtcClock;

  static const Set<String> _ignoredInternalProtocols = <String>{
    'freedom',
    'blackhole',
    'dns',
    'loopback',
  };

  final ProfileIdGenerator _idGenerator;
  final EngineClock _clock;

  /// Returns true when [trimmed] begins with a JSON object or array delimiter.
  static bool looksLikeJson(String trimmed) {
    return trimmed.startsWith('{') || trimmed.startsWith('[');
  }

  /// Parses an Xray JSON payload into deduplicated [Profile] entries and
  /// non-sensitive [SubscriptionLineError] records.
  SubscriptionParseResult parse(
    String rawJson, {
    ProfileSource source = ProfileSource.subscription,
    String? subscriptionId,
  }) {
    final byteLength = utf8.encode(rawJson).length;
    if (byteLength > ParserLimits.maxSubscriptionBytes) {
      throw const EngineException(
        EngineErrorCode.inputTooLarge,
        field: 'subscription',
      );
    }

    final trimmed = rawJson.trim();
    if (trimmed.isEmpty) {
      throw const EngineException(
        EngineErrorCode.emptySubscription,
        field: 'subscription',
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      throw const EngineException(
        EngineErrorCode.invalidJson,
        field: 'json',
      );
    }

    final List<_OutboundEntry> entries;
    if (decoded is List<dynamic>) {
      if (decoded.length > ParserLimits.maxSubscriptionLines) {
        throw const EngineException(
          EngineErrorCode.inputTooLarge,
          field: 'subscription',
        );
      }
      entries = _extractEntriesFromList(decoded);
    } else if (decoded is Map<String, dynamic>) {
      entries = _extractEntriesFromObject(decoded, entryIndex: 1);
    } else {
      throw const EngineException(
        EngineErrorCode.invalidJson,
        field: 'json',
      );
    }

    if (entries.length > ParserLimits.maxSubscriptionLines) {
      throw const EngineException(
        EngineErrorCode.inputTooLarge,
        field: 'subscription',
      );
    }

    final profiles = <Profile>[];
    final errors = <SubscriptionLineError>[];
    var skippedDuplicates = 0;
    var candidateCount = 0;

    for (final entry in entries) {
      if (entry.parseError != null) {
        candidateCount++;
        errors.add(
          SubscriptionLineError(
            lineNumber: entry.index,
            code: entry.parseError!.code,
            field: entry.parseError!.field,
          ),
        );
        continue;
      }

      final outbound = entry.outbound!;
      final rawProtocol = _optionalTrimmedString(outbound['protocol']);
      if (rawProtocol != null &&
          _ignoredInternalProtocols.contains(rawProtocol.toLowerCase())) {
        continue;
      }

      candidateCount++;
      try {
        final parsed = _parseOutbound(
          outbound: outbound,
          remarks: entry.remarks,
          source: source,
          subscriptionId: subscriptionId,
        );

        final isDuplicate = profiles.any(
          (Profile existing) => areConnectionEquivalent(existing, parsed),
        );
        if (isDuplicate) {
          skippedDuplicates++;
        } else {
          profiles.add(parsed);
        }
      } on EngineException catch (e) {
        errors.add(
          SubscriptionLineError(
            lineNumber: entry.index,
            code: e.code,
            field: e.field,
          ),
        );
      } catch (_) {
        errors.add(
          SubscriptionLineError(
            lineNumber: entry.index,
            code: EngineErrorCode.unknown,
          ),
        );
      }
    }

    if (candidateCount == 0) {
      throw const EngineException(
        EngineErrorCode.emptySubscription,
        field: 'subscription',
      );
    }

    return SubscriptionParseResult(
      profiles: profiles,
      errors: errors,
      skippedDuplicates: skippedDuplicates,
    );
  }

  List<_OutboundEntry> _extractEntriesFromList(List<dynamic> items) {
    final result = <_OutboundEntry>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final index = i + 1;
      if (item is! Map<String, dynamic>) {
        result.add(
          _OutboundEntry.error(
            index: index,
            error: const EngineException(
              EngineErrorCode.invalidJson,
              field: 'config',
            ),
          ),
        );
        continue;
      }
      result.addAll(_extractEntriesFromObject(item, entryIndex: index));
    }
    return result;
  }

  List<_OutboundEntry> _extractEntriesFromObject(
    Map<String, dynamic> obj, {
    required int entryIndex,
  }) {
    final remarks = _optionalTrimmedString(obj['remarks']);
    final rawOutbounds = obj['outbounds'];

    if (rawOutbounds != null) {
      if (rawOutbounds is! List<dynamic>) {
        return <_OutboundEntry>[
          _OutboundEntry.error(
            index: entryIndex,
            error: const EngineException(
              EngineErrorCode.invalidJson,
              field: 'outbounds',
            ),
          ),
        ];
      }

      final result = <_OutboundEntry>[];
      for (var i = 0; i < rawOutbounds.length; i++) {
        final item = rawOutbounds[i];
        final itemIndex = rawOutbounds.length == 1 ? entryIndex : i + 1;
        if (item is! Map<String, dynamic>) {
          result.add(
            _OutboundEntry.error(
              index: itemIndex,
              error: const EngineException(
                EngineErrorCode.invalidJson,
                field: 'outbounds',
              ),
            ),
          );
          continue;
        }
        result.add(
          _OutboundEntry.outbound(
            index: itemIndex,
            outbound: item,
            remarks: remarks,
          ),
        );
      }
      return result;
    }

    // Standalone outbound object (e.g. direct paste of a single outbound).
    if (obj.containsKey('protocol')) {
      return <_OutboundEntry>[
        _OutboundEntry.outbound(
          index: entryIndex,
          outbound: obj,
          remarks: remarks,
        ),
      ];
    }

    return <_OutboundEntry>[
      _OutboundEntry.error(
        index: entryIndex,
        error: const EngineException(
          EngineErrorCode.missingRequiredField,
          field: 'outbounds',
        ),
      ),
    ];
  }

  Profile _parseOutbound({
    required Map<String, dynamic> outbound,
    required String? remarks,
    required ProfileSource source,
    required String? subscriptionId,
  }) {
    final rawProtocol = _optionalTrimmedString(outbound['protocol']);
    if (rawProtocol == null) {
      throw const EngineException(
        EngineErrorCode.missingRequiredField,
        field: 'protocol',
      );
    }

    final normalizedProtocol = rawProtocol.toLowerCase();
    final VpnProtocol protocol;
    if (normalizedProtocol == 'hysteria') {
      protocol = VpnProtocol.hysteria2;
    } else {
      final parsedProtocol = VpnProtocol.tryParse(normalizedProtocol);
      if (parsedProtocol == null) {
        throw const EngineException(
          EngineErrorCode.unsupportedProtocol,
          field: 'protocol',
        );
      }
      protocol = parsedProtocol;
    }

    _rejectUnsupportedOutboundFeatures(outbound);

    final settings = _requireMap(outbound['settings'], field: 'settings');
    final streamSettings = _optionalMap(
      outbound['streamSettings'],
      field: 'streamSettings',
    );

    if (streamSettings != null) {
      _rejectUnsupportedStreamFeatures(streamSettings);
    }

    final tag = _optionalTrimmedString(outbound['tag']);
    final effectiveLabel = _resolveLabel(remarks: remarks, tag: tag);
    final now = _clock().toUtc();

    return switch (protocol) {
      VpnProtocol.vless => _buildVlessProfile(
          settings: settings,
          streamSettings: streamSettings,
          label: effectiveLabel,
          source: source,
          subscriptionId: subscriptionId,
          now: now,
        ),
      VpnProtocol.vmess => _buildVmessProfile(
          settings: settings,
          streamSettings: streamSettings,
          label: effectiveLabel,
          source: source,
          subscriptionId: subscriptionId,
          now: now,
        ),
      VpnProtocol.trojan => _buildTrojanProfile(
          settings: settings,
          streamSettings: streamSettings,
          label: effectiveLabel,
          source: source,
          subscriptionId: subscriptionId,
          now: now,
        ),
      VpnProtocol.shadowsocks => _buildShadowsocksProfile(
          settings: settings,
          streamSettings: streamSettings,
          label: effectiveLabel,
          source: source,
          subscriptionId: subscriptionId,
          now: now,
        ),
      VpnProtocol.hysteria2 => _buildHysteria2Profile(
          settings: settings,
          streamSettings: streamSettings,
          label: effectiveLabel,
          source: source,
          subscriptionId: subscriptionId,
          now: now,
        ),
    };
  }

  void _rejectUnsupportedOutboundFeatures(Map<String, dynamic> outbound) {
    final mux = _optionalMap(outbound['mux'], field: 'mux');
    if (mux != null && mux['enabled'] == true) {
      throw const EngineException(
        EngineErrorCode.unsupportedFeature,
        field: 'mux',
      );
    }

    final proxySettings = _optionalMap(
      outbound['proxySettings'],
      field: 'proxySettings',
    );
    if (proxySettings != null &&
        _optionalTrimmedString(proxySettings['tag']) != null) {
      throw const EngineException(
        EngineErrorCode.unsupportedFeature,
        field: 'proxySettings',
      );
    }
  }

  void _rejectUnsupportedStreamFeatures(Map<String, dynamic> streamSettings) {
    final sockopt = _optionalMap(streamSettings['sockopt'], field: 'sockopt');
    if (sockopt != null &&
        _optionalTrimmedString(sockopt['dialerProxy']) != null) {
      throw const EngineException(
        EngineErrorCode.unsupportedFeature,
        field: 'dialerProxy',
      );
    }
  }

  Profile _buildVlessProfile({
    required Map<String, dynamic> settings,
    required Map<String, dynamic>? streamSettings,
    required String? label,
    required ProfileSource source,
    required String? subscriptionId,
    required DateTime now,
  }) {
    final vnext = _requireFirstMap(settings['vnext'], field: 'vnext');
    final server = validateAndNormalizeHost(
      _optionalTrimmedString(vnext['address']),
    );
    final port = parsePortValue(vnext['port']);

    final user = _requireFirstMap(vnext['users'], field: 'users');
    final uuid = _requireNonEmptyString(user['id'], field: 'uuid');
    final encryption = _optionalTrimmedString(user['encryption']);
    if (encryption != null && encryption.toLowerCase() != 'none') {
      throw const EngineException(
        EngineErrorCode.unsupportedFeature,
        field: 'encryption',
      );
    }
    final flow = _optionalTrimmedString(user['flow']);

    final transport = _parseStandardTransport(streamSettings);
    final sec = _parseSecurity(streamSettings, allowReality: true);

    return Profile(
      id: _idGenerator(),
      name: _finalizeName(
        label: label,
        protocol: VpnProtocol.vless,
        server: server,
        port: port,
      ),
      protocol: VpnProtocol.vless,
      source: source,
      subscriptionId: subscriptionId,
      server: server,
      port: port,
      uuid: uuid,
      flow: flow,
      transport: transport.type,
      transportPath: transport.path,
      transportHost: transport.host,
      grpcServiceName: transport.grpcServiceName,
      security: sec.type,
      sni: sec.sni,
      alpn: sec.alpn,
      fingerprint: sec.fingerprint,
      publicKey: sec.publicKey,
      shortId: sec.shortId,
      spiderX: sec.spiderX,
      allowInsecure: sec.allowInsecure,
      createdAt: now,
      updatedAt: now,
    );
  }

  Profile _buildVmessProfile({
    required Map<String, dynamic> settings,
    required Map<String, dynamic>? streamSettings,
    required String? label,
    required ProfileSource source,
    required String? subscriptionId,
    required DateTime now,
  }) {
    final vnext = _requireFirstMap(settings['vnext'], field: 'vnext');
    final server = validateAndNormalizeHost(
      _optionalTrimmedString(vnext['address']),
    );
    final port = parsePortValue(vnext['port']);

    final user = _requireFirstMap(vnext['users'], field: 'users');
    final uuid = _requireNonEmptyString(user['id'], field: 'uuid');
    final alterId = _optionalNonNegativeInt(user['alterId'], field: 'alterId');
    final vmessSecurity = _optionalTrimmedString(user['security']) ?? 'auto';

    final transport = _parseStandardTransport(streamSettings);
    final sec = _parseSecurity(streamSettings, allowReality: false);

    return Profile(
      id: _idGenerator(),
      name: _finalizeName(
        label: label,
        protocol: VpnProtocol.vmess,
        server: server,
        port: port,
      ),
      protocol: VpnProtocol.vmess,
      source: source,
      subscriptionId: subscriptionId,
      server: server,
      port: port,
      uuid: uuid,
      alterId: alterId,
      vmessSecurity: vmessSecurity,
      transport: transport.type,
      transportPath: transport.path,
      transportHost: transport.host,
      grpcServiceName: transport.grpcServiceName,
      security: sec.type,
      sni: sec.sni,
      alpn: sec.alpn,
      fingerprint: sec.fingerprint,
      allowInsecure: sec.allowInsecure,
      createdAt: now,
      updatedAt: now,
    );
  }

  Profile _buildTrojanProfile({
    required Map<String, dynamic> settings,
    required Map<String, dynamic>? streamSettings,
    required String? label,
    required ProfileSource source,
    required String? subscriptionId,
    required DateTime now,
  }) {
    final serverObj = _requireFirstMap(settings['servers'], field: 'servers');
    final server = validateAndNormalizeHost(
      _optionalTrimmedString(serverObj['address']),
    );
    final port = parsePortValue(serverObj['port']);
    final password = _requireNonEmptyString(
      serverObj['password'],
      field: 'password',
    );

    final transport = _parseStandardTransport(streamSettings);
    final sec = _parseSecurity(streamSettings, allowReality: true);

    return Profile(
      id: _idGenerator(),
      name: _finalizeName(
        label: label,
        protocol: VpnProtocol.trojan,
        server: server,
        port: port,
      ),
      protocol: VpnProtocol.trojan,
      source: source,
      subscriptionId: subscriptionId,
      server: server,
      port: port,
      password: password,
      transport: transport.type,
      transportPath: transport.path,
      transportHost: transport.host,
      grpcServiceName: transport.grpcServiceName,
      security: sec.type,
      sni: sec.sni,
      alpn: sec.alpn,
      fingerprint: sec.fingerprint,
      publicKey: sec.publicKey,
      shortId: sec.shortId,
      spiderX: sec.spiderX,
      allowInsecure: sec.allowInsecure,
      createdAt: now,
      updatedAt: now,
    );
  }

  Profile _buildShadowsocksProfile({
    required Map<String, dynamic> settings,
    required Map<String, dynamic>? streamSettings,
    required String? label,
    required ProfileSource source,
    required String? subscriptionId,
    required DateTime now,
  }) {
    final serverObj = _requireFirstMap(settings['servers'], field: 'servers');
    final server = validateAndNormalizeHost(
      _optionalTrimmedString(serverObj['address']),
    );
    final port = parsePortValue(serverObj['port']);
    final method = _requireNonEmptyString(serverObj['method'], field: 'method');
    final password = _requireNonEmptyString(
      serverObj['password'],
      field: 'password',
    );

    final transport = _parseStandardTransport(streamSettings);
    final sec = _parseSecurity(streamSettings, allowReality: false);

    return Profile(
      id: _idGenerator(),
      name: _finalizeName(
        label: label,
        protocol: VpnProtocol.shadowsocks,
        server: server,
        port: port,
      ),
      protocol: VpnProtocol.shadowsocks,
      source: source,
      subscriptionId: subscriptionId,
      server: server,
      port: port,
      method: method,
      password: password,
      transport: transport.type,
      transportPath: transport.path,
      transportHost: transport.host,
      grpcServiceName: transport.grpcServiceName,
      security: sec.type,
      sni: sec.sni,
      alpn: sec.alpn,
      fingerprint: sec.fingerprint,
      allowInsecure: sec.allowInsecure,
      createdAt: now,
      updatedAt: now,
    );
  }

  Profile _buildHysteria2Profile({
    required Map<String, dynamic> settings,
    required Map<String, dynamic>? streamSettings,
    required String? label,
    required ProfileSource source,
    required String? subscriptionId,
    required DateTime now,
  }) {
    final version = settings['version'];
    if (version != null && version != 2) {
      throw const EngineException(
        EngineErrorCode.unsupportedFeature,
        field: 'version',
      );
    }

    final server = validateAndNormalizeHost(
      _optionalTrimmedString(settings['address']),
    );
    final port = parsePortValue(settings['port']);

    final rawNetwork = _optionalTrimmedString(streamSettings?['network']);
    if (rawNetwork != null) {
      final normalizedNet = rawNetwork.toLowerCase();
      if (normalizedNet != 'hysteria' && normalizedNet != 'hysteria2') {
        throw const EngineException(
          EngineErrorCode.unsupportedTransport,
          field: 'transport',
        );
      }
    }

    final hySettings = _optionalMap(
      streamSettings?['hysteriaSettings'],
      field: 'hysteriaSettings',
    );
    if (hySettings != null) {
      final hyVersion = hySettings['version'];
      if (hyVersion != null && hyVersion != 2) {
        throw const EngineException(
          EngineErrorCode.unsupportedFeature,
          field: 'version',
        );
      }
      if (hySettings['udphop'] != null) {
        throw const EngineException(
          EngineErrorCode.unsupportedFeature,
          field: 'udphop',
        );
      }
    }

    final password = _optionalTrimmedString(hySettings?['auth']) ??
        _optionalTrimmedString(settings['auth']) ??
        _optionalTrimmedString(settings['password']);
    if (password == null) {
      throw const EngineException(
        EngineErrorCode.missingRequiredField,
        field: 'password',
      );
    }

    String? obfsType;
    String? obfsPassword;
    final finalmask = _optionalMap(
      streamSettings?['finalmask'],
      field: 'finalmask',
    );
    if (finalmask != null) {
      final udpList = finalmask['udp'];
      if (udpList is List<dynamic> && udpList.isNotEmpty) {
        if (udpList.length > 1) {
          throw const EngineException(
            EngineErrorCode.unsupportedFeature,
            field: 'finalmask',
          );
        }
        final firstMask = udpList.first;
        if (firstMask is! Map<String, dynamic>) {
          throw const EngineException(
            EngineErrorCode.invalidJson,
            field: 'finalmask',
          );
        }
        final maskType =
            _optionalTrimmedString(firstMask['type'])?.toLowerCase();
        if (maskType != 'salamander') {
          throw const EngineException(
            EngineErrorCode.unsupportedFeature,
            field: 'obfs',
          );
        }
        final maskSettings = _optionalMap(
          firstMask['settings'],
          field: 'finalmask',
        );
        final maskPassword = _optionalTrimmedString(maskSettings?['password']);
        if (maskPassword == null) {
          throw const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'obfsPassword',
          );
        }
        obfsType = 'salamander';
        obfsPassword = maskPassword;
      }
    }

    final sec = _parseSecurity(
      streamSettings,
      allowReality: false,
      defaultSecurity: SecurityType.tls,
    );
    if (sec.type != SecurityType.tls) {
      throw const EngineException(
        EngineErrorCode.unsupportedSecurity,
        field: 'security',
      );
    }

    return Profile(
      id: _idGenerator(),
      name: _finalizeName(
        label: label,
        protocol: VpnProtocol.hysteria2,
        server: server,
        port: port,
      ),
      protocol: VpnProtocol.hysteria2,
      source: source,
      subscriptionId: subscriptionId,
      server: server,
      port: port,
      password: password,
      transport: TransportType.tcp,
      security: SecurityType.tls,
      sni: sec.sni,
      alpn: sec.alpn,
      fingerprint: sec.fingerprint,
      allowInsecure: sec.allowInsecure,
      obfsType: obfsType,
      obfsPassword: obfsPassword,
      createdAt: now,
      updatedAt: now,
    );
  }

  _ParsedTransport _parseStandardTransport(
    Map<String, dynamic>? streamSettings,
  ) {
    final rawNetwork = _optionalTrimmedString(streamSettings?['network']);
    final normalizedNet = rawNetwork?.toLowerCase();

    final TransportType type;
    if (normalizedNet == null ||
        normalizedNet == 'tcp' ||
        normalizedNet == 'raw') {
      type = TransportType.tcp;
    } else if (normalizedNet == 'ws') {
      type = TransportType.ws;
    } else if (normalizedNet == 'grpc') {
      type = TransportType.grpc;
    } else if (normalizedNet == 'http' || normalizedNet == 'h2') {
      type = TransportType.http;
    } else {
      throw const EngineException(
        EngineErrorCode.unsupportedTransport,
        field: 'transport',
      );
    }

    if (streamSettings == null) {
      return _ParsedTransport(type: type);
    }

    if (type == TransportType.tcp) {
      final tcpSettings = _optionalMap(
            streamSettings['tcpSettings'],
            field: 'tcpSettings',
          ) ??
          _optionalMap(
            streamSettings['rawSettings'],
            field: 'rawSettings',
          );
      final header = _optionalMap(tcpSettings?['header'], field: 'header');
      final headerType = _optionalTrimmedString(header?['type'])?.toLowerCase();
      if (headerType != null && headerType != 'none') {
        throw const EngineException(
          EngineErrorCode.unsupportedFeature,
          field: 'headerType',
        );
      }
      return const _ParsedTransport(type: TransportType.tcp);
    }

    if (type == TransportType.ws) {
      final wsSettings = _optionalMap(
        streamSettings['wsSettings'],
        field: 'wsSettings',
      );
      final path = _optionalTrimmedString(wsSettings?['path']);
      String? host = _optionalTrimmedString(wsSettings?['host']);
      if (host == null) {
        final headers = _optionalMap(wsSettings?['headers'], field: 'headers');
        if (headers != null) {
          for (final entry in headers.entries) {
            if (entry.key.toLowerCase() == 'host') {
              host = _optionalTrimmedString(entry.value);
              break;
            }
          }
        }
      }
      return _ParsedTransport(
        type: TransportType.ws,
        path: path,
        host: host,
      );
    }

    if (type == TransportType.grpc) {
      final grpcSettings = _optionalMap(
        streamSettings['grpcSettings'],
        field: 'grpcSettings',
      );
      final serviceName = _optionalTrimmedString(grpcSettings?['serviceName']);
      return _ParsedTransport(
        type: TransportType.grpc,
        grpcServiceName: serviceName,
      );
    }

    // HTTP/2 transport
    final httpSettings = _optionalMap(
      streamSettings['httpSettings'],
      field: 'httpSettings',
    );
    final path = _optionalTrimmedString(httpSettings?['path']);
    String? host;
    final rawHost = httpSettings?['host'];
    if (rawHost is String) {
      host = nullIfEmpty(rawHost);
    } else if (rawHost is List<dynamic>) {
      for (final item in rawHost) {
        final candidate = _optionalTrimmedString(item);
        if (candidate != null) {
          host = candidate;
          break;
        }
      }
    }
    return _ParsedTransport(
      type: TransportType.http,
      path: path,
      host: host,
    );
  }

  _ParsedSecurity _parseSecurity(
    Map<String, dynamic>? streamSettings, {
    required bool allowReality,
    SecurityType defaultSecurity = SecurityType.none,
  }) {
    final rawSecurity = _optionalTrimmedString(streamSettings?['security']);
    final SecurityType type;
    if (rawSecurity == null) {
      type = defaultSecurity;
    } else {
      final parsed = SecurityType.tryParse(rawSecurity);
      if (parsed == null) {
        throw const EngineException(
          EngineErrorCode.unsupportedSecurity,
          field: 'security',
        );
      }
      type = parsed;
    }

    if (type == SecurityType.reality && !allowReality) {
      throw const EngineException(
        EngineErrorCode.unsupportedSecurity,
        field: 'security',
      );
    }

    if (type == SecurityType.none) {
      return const _ParsedSecurity(type: SecurityType.none);
    }

    if (type == SecurityType.tls) {
      final tlsSettings = _optionalMap(
        streamSettings?['tlsSettings'],
        field: 'tlsSettings',
      );
      if (tlsSettings != null) {
        _rejectCertificatePinning(tlsSettings);
      }
      final sni = _optionalTrimmedString(tlsSettings?['serverName']);
      final fingerprint = _optionalTrimmedString(tlsSettings?['fingerprint']);
      final allowInsecure = tlsSettings?['allowInsecure'] == true;
      final alpn = _parseAlpnList(tlsSettings?['alpn']);

      return _ParsedSecurity(
        type: SecurityType.tls,
        sni: sni,
        alpn: alpn,
        fingerprint: fingerprint,
        allowInsecure: allowInsecure,
      );
    }

    // Reality
    final realitySettings = _optionalMap(
      streamSettings?['realitySettings'],
      field: 'realitySettings',
    );
    if (realitySettings == null) {
      throw const EngineException(
        EngineErrorCode.missingRequiredField,
        field: 'realitySettings',
      );
    }
    final publicKey = _requireNonEmptyString(
      realitySettings['publicKey'],
      field: 'publicKey',
    );
    final sni = _optionalTrimmedString(realitySettings['serverName']);
    final fingerprint = _optionalTrimmedString(realitySettings['fingerprint']);
    final shortId = _optionalTrimmedString(realitySettings['shortId']);
    final spiderX = _optionalTrimmedString(realitySettings['spiderX']);

    return _ParsedSecurity(
      type: SecurityType.reality,
      sni: sni,
      fingerprint: fingerprint,
      publicKey: publicKey,
      shortId: shortId,
      spiderX: spiderX,
    );
  }

  void _rejectCertificatePinning(Map<String, dynamic> tlsSettings) {
    final pinChain = tlsSettings['pinnedPeerCertificateChainSha256'];
    final pinSingle = tlsSettings['pinnedPeerCertSha256'];
    final hasPinChain = (pinChain is List<dynamic> && pinChain.isNotEmpty) ||
        (pinChain is String && pinChain.trim().isNotEmpty);
    final hasPinSingle = (pinSingle is List<dynamic> && pinSingle.isNotEmpty) ||
        (pinSingle is String && pinSingle.trim().isNotEmpty);
    if (hasPinChain || hasPinSingle) {
      throw const EngineException(
        EngineErrorCode.unsupportedFeature,
        field: 'pinSHA256',
      );
    }
  }

  List<String> _parseAlpnList(Object? rawAlpn) {
    if (rawAlpn == null) return const <String>[];
    if (rawAlpn is String) {
      return parseAlpn(rawAlpn);
    }
    if (rawAlpn is List<dynamic>) {
      final result = <String>[];
      for (final item in rawAlpn) {
        final cleaned = _optionalTrimmedString(item);
        if (cleaned != null) {
          result.add(cleaned);
        }
      }
      return result;
    }
    throw const EngineException(EngineErrorCode.invalidJson, field: 'alpn');
  }

  Map<String, dynamic> _requireMap(Object? raw, {required String field}) {
    if (raw is! Map<String, dynamic>) {
      throw EngineException(EngineErrorCode.missingRequiredField, field: field);
    }
    return raw;
  }

  Map<String, dynamic>? _optionalMap(Object? raw, {required String field}) {
    if (raw == null) return null;
    if (raw is! Map<String, dynamic>) {
      throw EngineException(EngineErrorCode.invalidJson, field: field);
    }
    return raw;
  }

  Map<String, dynamic> _requireFirstMap(Object? raw, {required String field}) {
    if (raw is! List<dynamic> || raw.isEmpty) {
      throw EngineException(EngineErrorCode.missingRequiredField, field: field);
    }
    final first = raw.first;
    if (first is! Map<String, dynamic>) {
      throw EngineException(EngineErrorCode.invalidJson, field: field);
    }
    return first;
  }

  String _requireNonEmptyString(Object? raw, {required String field}) {
    final cleaned = _optionalTrimmedString(raw);
    if (cleaned == null) {
      throw EngineException(EngineErrorCode.missingRequiredField, field: field);
    }
    return cleaned;
  }

  String? _optionalTrimmedString(Object? raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  int _optionalNonNegativeInt(Object? raw, {required String field}) {
    if (raw == null) return 0;
    if (raw is int && raw >= 0) return raw;
    if (raw is String) {
      final parsed = int.tryParse(raw.trim());
      if (parsed != null && parsed >= 0) return parsed;
    }
    throw EngineException(EngineErrorCode.invalidJson, field: field);
  }

  String? _resolveLabel({required String? remarks, required String? tag}) {
    if (remarks != null && remarks.isNotEmpty) return remarks;
    if (tag != null &&
        tag.isNotEmpty &&
        tag.toLowerCase() != 'proxy' &&
        tag.toLowerCase() != 'direct' &&
        tag.toLowerCase() != 'block') {
      return tag;
    }
    return null;
  }

  String _finalizeName({
    required String? label,
    required VpnProtocol protocol,
    required String server,
    required int port,
  }) {
    if (label != null && label.isNotEmpty) return label;
    return '${protocol.wireName.toUpperCase()} $server:$port';
  }
}

class _OutboundEntry {
  const _OutboundEntry._({
    required this.index,
    this.outbound,
    this.remarks,
    this.parseError,
  });

  factory _OutboundEntry.outbound({
    required int index,
    required Map<String, dynamic> outbound,
    String? remarks,
  }) {
    return _OutboundEntry._(
      index: index,
      outbound: outbound,
      remarks: remarks,
    );
  }

  factory _OutboundEntry.error({
    required int index,
    required EngineException error,
  }) {
    return _OutboundEntry._(
      index: index,
      parseError: error,
    );
  }

  final int index;
  final Map<String, dynamic>? outbound;
  final String? remarks;
  final EngineException? parseError;
}

class _ParsedTransport {
  const _ParsedTransport({
    required this.type,
    this.path,
    this.host,
    this.grpcServiceName,
  });

  final TransportType type;
  final String? path;
  final String? host;
  final String? grpcServiceName;
}

class _ParsedSecurity {
  const _ParsedSecurity({
    required this.type,
    this.sni,
    this.alpn = const <String>[],
    this.fingerprint,
    this.publicKey,
    this.shortId,
    this.spiderX,
    this.allowInsecure = false,
  });

  final SecurityType type;
  final String? sni;
  final List<String> alpn;
  final String? fingerprint;
  final String? publicKey;
  final String? shortId;
  final String? spiderX;
  final bool allowInsecure;
}
