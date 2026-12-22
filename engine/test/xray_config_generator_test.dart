import 'dart:convert';

import 'package:elaraby_engine/config_generator/config_generator.dart';
import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/parser/parser.dart';
import 'package:elaraby_engine/runtime/runtime.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 21, 12, 0, 0);
  const generator = XrayConfigGenerator();
  const validator = XrayConfigValidator();

  Profile makeVlessRealityProfile({
    String? flow = 'xtls-rprx-vision',
    TransportType transport = TransportType.tcp,
    SecurityType security = SecurityType.reality,
    String? fingerprint = 'random',
    String? publicKey = 'test-public-key-value',
    String? shortId = 'ff776ff77be48b88',
    String? spiderX = '/',
  }) {
    return Profile(
      id: 'p-vless-1',
      name: 'NL Reality',
      protocol: VpnProtocol.vless,
      source: ProfileSource.manual,
      server: 'example.com',
      port: 443,
      uuid: '11111111-2222-3333-4444-555555555555',
      flow: flow,
      transport: transport,
      security: security,
      sni: 'example.com',
      fingerprint: fingerprint,
      publicKey: publicKey,
      shortId: shortId,
      spiderX: spiderX,
      createdAt: now,
      updatedAt: now,
    );
  }

  group('XrayConfigGenerator - Supported Protocols', () {
    test(
      'generates valid VLESS Reality config with mandatory zero-logging and realitySettings.password',
      () {
        final profile = makeVlessRealityProfile();
        final config = generator.generate(profile);

        expect(config['log'], <String, dynamic>{
          'loglevel': 'none',
          'access': 'none',
          'error': 'none',
          'dnsLog': false,
        });
        expect(config.containsKey('inbounds'), isFalse);
        expect(config.containsKey('dns'), isFalse);
        expect(config.containsKey('routing'), isFalse);

        final outbounds = config['outbounds'] as List<dynamic>;
        expect(outbounds, hasLength(2));

        final proxy = outbounds.first as Map<String, dynamic>;
        expect(proxy['tag'], 'proxy');
        expect(proxy['protocol'], 'vless');

        final vnext =
            (proxy['settings'] as Map<String, dynamic>)['vnext'] as List<dynamic>;
        final serverEntry = vnext.first as Map<String, dynamic>;
        expect(serverEntry['address'], 'example.com');
        expect(serverEntry['port'], 443);

        final user =
            (serverEntry['users'] as List<dynamic>).first as Map<String, dynamic>;
        expect(user['id'], '11111111-2222-3333-4444-555555555555');
        expect(user['encryption'], 'none');
        expect(user['flow'], 'xtls-rprx-vision');

        final stream = proxy['streamSettings'] as Map<String, dynamic>;
        expect(stream['network'], 'tcp');
        expect(stream['security'], 'reality');
        final reality = stream['realitySettings'] as Map<String, dynamic>;
        expect(reality['password'], 'test-public-key-value');
        expect(reality['fingerprint'], 'random');
        expect(reality['serverName'], 'example.com');
        expect(reality['shortId'], 'ff776ff77be48b88');
        expect(reality['spiderX'], '/');

        final direct = outbounds[1] as Map<String, dynamic>;
        expect(direct['tag'], 'direct');
        expect(direct['protocol'], 'freedom');
      },
    );

    test('omits flow in VLESS when transport is not TCP or security is none', () {
      final wsProfile = makeVlessRealityProfile(
        transport: TransportType.ws,
        security: SecurityType.tls,
      );
      final wsConfig = generator.generate(wsProfile);
      final wsProxy =
          (wsConfig['outbounds'] as List<dynamic>).first as Map<String, dynamic>;
      final wsUser = (((wsProxy['settings'] as Map<String, dynamic>)['vnext']
              as List<dynamic>)
          .first as Map<String, dynamic>)['users'] as List<dynamic>;
      expect((wsUser.first as Map<String, dynamic>).containsKey('flow'), isFalse);

      final plainProfile = makeVlessRealityProfile(
        transport: TransportType.tcp,
        security: SecurityType.none,
      );
      final plainConfig = generator.generate(plainProfile);
      final plainProxy = (plainConfig['outbounds'] as List<dynamic>).first
          as Map<String, dynamic>;
      final plainUser = (((plainProxy['settings']
                  as Map<String, dynamic>)['vnext'] as List<dynamic>)
              .first as Map<String, dynamic>)['users'] as List<dynamic>;
      expect(
        (plainUser.first as Map<String, dynamic>).containsKey('flow'),
        isFalse,
      );
    });

    test('generates valid VMess config using alterId and vmessSecurity', () {
      final profile = Profile(
        id: 'p-vmess-1',
        name: 'VMess WS',
        protocol: VpnProtocol.vmess,
        source: ProfileSource.manual,
        server: 'vmess.example.com',
        port: 443,
        uuid: 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
        alterId: 0,
        vmessSecurity: 'aes-128-gcm',
        transport: TransportType.ws,
        transportPath: '/ws',
        transportHost: 'cdn.example.com',
        security: SecurityType.tls,
        sni: 'cdn.example.com',
        alpn: const <String>['http/1.1'],
        createdAt: now,
        updatedAt: now,
      );

      final config = generator.generate(profile);
      final proxy =
          (config['outbounds'] as List<dynamic>).first as Map<String, dynamic>;
      expect(proxy['protocol'], 'vmess');

      final user = ((((proxy['settings'] as Map<String, dynamic>)['vnext']
                  as List<dynamic>)
              .first as Map<String, dynamic>)['users'] as List<dynamic>)
          .first as Map<String, dynamic>;
      expect(user['alterId'], 0);
      expect(user['security'], 'aes-128-gcm');

      final stream = proxy['streamSettings'] as Map<String, dynamic>;
      expect(stream['network'], 'ws');
      expect(stream['wsSettings'], <String, dynamic>{
        'path': '/ws',
        'headers': <String, String>{'Host': 'cdn.example.com'},
      });
      expect((stream['tlsSettings'] as Map<String, dynamic>)['alpn'], <String>[
        'http/1.1',
      ]);
    });

    test('generates valid Trojan gRPC + TLS config preserving edge spaces in password', () {
      final profile = Profile(
        id: 'p-trojan-1',
        name: 'Trojan gRPC',
        protocol: VpnProtocol.trojan,
        source: ProfileSource.manual,
        server: 'trojan.example.com',
        port: 443,
        password: ' secret-pass ',
        transport: TransportType.grpc,
        grpcServiceName: 'grpc-svc',
        security: SecurityType.tls,
        sni: 'trojan.example.com',
        allowInsecure: true,
        createdAt: now,
        updatedAt: now,
      );

      final config = generator.generate(profile);
      final proxy =
          (config['outbounds'] as List<dynamic>).first as Map<String, dynamic>;
      expect(proxy['protocol'], 'trojan');

      final server = ((proxy['settings'] as Map<String, dynamic>)['servers']
              as List<dynamic>)
          .first as Map<String, dynamic>;
      expect(server['password'], ' secret-pass ');

      final stream = proxy['streamSettings'] as Map<String, dynamic>;
      expect(stream['network'], 'grpc');
      expect(stream['grpcSettings'], <String, dynamic>{
        'serviceName': 'grpc-svc',
      });
      expect(
        (stream['tlsSettings'] as Map<String, dynamic>)['allowInsecure'],
        isTrue,
      );
    });

    test('generates valid Shadowsocks config lowercasing method and preserving password spaces', () {
      final profile = Profile(
        id: 'p-ss-1',
        name: 'SS',
        protocol: VpnProtocol.shadowsocks,
        source: ProfileSource.manual,
        server: 'ss.example.com',
        port: 8388,
        method: 'AES-256-GCM',
        password: ' ss-pass ',
        transport: TransportType.tcp,
        security: SecurityType.none,
        createdAt: now,
        updatedAt: now,
      );

      final config = generator.generate(profile);
      final proxy =
          (config['outbounds'] as List<dynamic>).first as Map<String, dynamic>;
      expect(proxy['protocol'], 'shadowsocks');
      expect(proxy.containsKey('streamSettings'), isFalse);

      final server = ((proxy['settings'] as Map<String, dynamic>)['servers']
              as List<dynamic>)
          .first as Map<String, dynamic>;
      expect(server['method'], 'aes-256-gcm');
      expect(server['password'], ' ss-pass ');
    });

    test('rejects Hysteria2 cleanly with unsupportedProtocol without leaking secrets', () {
      final profile = Profile(
        id: 'p-hy2-1',
        name: 'HY2',
        protocol: VpnProtocol.hysteria2,
        source: ProfileSource.manual,
        server: 'hy2-secret.example.com',
        port: 443,
        password: 'super-secret-hy2-password',
        security: SecurityType.tls,
        createdAt: now,
        updatedAt: now,
      );

      expect(
        () => generator.generate(profile),
        throwsA(
          isA<EngineException>()
              .having((e) => e.code, 'code', EngineErrorCode.unsupportedProtocol)
              .having((e) => e.field, 'field', 'protocol')
              .having(
                (e) => e.toString(),
                'toString',
                isNot(contains('super-secret-hy2-password')),
              ),
        ),
      );
    });
  });

  group('XrayConfigValidator - Zero Logging & Structural Checks', () {
    test('rejects config when log section is missing or logging is not fully disabled', () {
      final base = generator.generate(makeVlessRealityProfile());

      final missingLog = Map<String, dynamic>.from(base)..remove('log');
      expect(
        () => validator.validate(missingLog),
        throwsA(
          isA<EngineException>()
              .having((e) => e.code, 'code', EngineErrorCode.loggingNotDisabled),
        ),
      );

      final dnsLogEnabled = Map<String, dynamic>.from(base)
        ..['log'] = <String, dynamic>{
          'loglevel': 'none',
          'access': 'none',
          'error': 'none',
          'dnsLog': true,
        };
      expect(
        () => validator.validate(dnsLogEnabled),
        throwsA(
          isA<EngineException>()
              .having((e) => e.code, 'code', EngineErrorCode.loggingNotDisabled),
        ),
      );
    });

    test('rejects missing realitySettings password/publicKey and malformed JSON without leakage', () {
      final base = generator.generate(makeVlessRealityProfile());
      final proxy = Map<String, dynamic>.from(
        (base['outbounds'] as List<dynamic>).first as Map<String, dynamic>,
      );
      final stream = Map<String, dynamic>.from(
        proxy['streamSettings'] as Map<String, dynamic>,
      );
      stream['realitySettings'] = <String, dynamic>{'fingerprint': 'chrome'};
      proxy['streamSettings'] = stream;
      base['outbounds'] = <Map<String, dynamic>>[proxy];

      expect(
        () => validator.validate(base),
        throwsA(
          isA<EngineException>()
              .having((e) => e.code, 'code', EngineErrorCode.missingRequiredField)
              .having((e) => e.field, 'field', 'publicKey'),
        ),
      );

      expect(
        () => validator.validateJsonString('{"secret":"do-not-leak"'),
        throwsA(
          isA<EngineException>()
              .having((e) => e.code, 'code', EngineErrorCode.invalidJson)
              .having(
                (e) => e.toString(),
                'toString',
                isNot(contains('do-not-leak')),
              ),
        ),
      );
    });

    test('validates optional root env map as string-to-string', () {
      final validConfig = generator.generate(
        makeVlessRealityProfile(),
        options: const XrayConfigOptions(
          env: <String, String>{'xray.tun.fd': '42'},
        ),
      );
      expect(validConfig['env'], <String, String>{'xray.tun.fd': '42'});

      final badEnvConfig = Map<String, dynamic>.from(validConfig)
        ..['env'] = <String, dynamic>{'xray.tun.fd': 42};
      expect(
        () => validator.validate(badEnvConfig),
        throwsA(
          isA<EngineException>()
              .having((e) => e.code, 'code', EngineErrorCode.invalidConfig)
              .having((e) => e.field, 'field', 'env'),
        ),
      );
    });
  });

  group('AndroidXrayConfigBuilder (Native TUN)', () {
    test('builds valid Android native TUN config with DNS hijack, routing, and zero logging', () {
      const builder = AndroidXrayConfigBuilder();
      final profile = makeVlessRealityProfile();

      final config = builder.build(profile);
      expect(config['log'], <String, dynamic>{
        'loglevel': 'none',
        'access': 'none',
        'error': 'none',
        'dnsLog': false,
      });

      final inbounds = config['inbounds'] as List<dynamic>;
      expect(inbounds, hasLength(1));
      final tun = inbounds.first as Map<String, dynamic>;
      expect(tun['tag'], 'tun-in');
      expect(tun['port'], 0);
      expect(tun['protocol'], 'tun');
      expect(tun['settings'], <String, dynamic>{'name': 'tun0', 'mtu': 1500});
      expect(tun['sniffing'], <String, dynamic>{
        'enabled': true,
        'destOverride': <String>['http', 'tls', 'quic'],
      });

      final dns = config['dns'] as Map<String, dynamic>;
      expect(dns['servers'], <String>['https://1.1.1.1/dns-query']);

      final outbounds = config['outbounds'] as List<dynamic>;
      expect(
        outbounds.map((e) => (e as Map<String, dynamic>)['tag']),
        <String>['proxy', 'direct', 'dns-out'],
      );

      final rules =
          (config['routing'] as Map<String, dynamic>)['rules'] as List<dynamic>;
      expect(rules, hasLength(2));
      expect((rules[0] as Map<String, dynamic>)['port'], 53);
      expect((rules[0] as Map<String, dynamic>)['outboundTag'], 'dns-out');
      expect((rules[1] as Map<String, dynamic>)['outboundTag'], 'proxy');

      final rawJson = builder.buildJson(profile);
      expect(() => validator.validateJsonString(rawJson), returnsNormally);
      expect(jsonDecode(rawJson), isA<Map<String, dynamic>>());

      final prettyJson = builder.buildJson(profile, pretty: true);
      expect(prettyJson, contains('\n  '));
      expect(() => validator.validateJsonString(prettyJson), returnsNormally);
    });

    test('rejects invalid AndroidXrayTunOptions (MTU, duplicate tags, bad DNS URL)', () {
      final profile = makeVlessRealityProfile();

      expect(
        () => const AndroidXrayConfigBuilder(
          options: AndroidXrayTunOptions(mtu: 500),
        ).build(profile),
        throwsA(
          isA<EngineException>()
              .having((e) => e.code, 'code', EngineErrorCode.invalidConfig)
              .having((e) => e.field, 'field', 'mtu'),
        ),
      );

      expect(
        () => const AndroidXrayConfigBuilder(
          options: AndroidXrayTunOptions(
            proxyTag: 'same',
            dnsOutboundTag: 'same',
          ),
        ).build(profile),
        throwsA(
          isA<EngineException>()
              .having((e) => e.code, 'code', EngineErrorCode.invalidConfig)
              .having((e) => e.field, 'field', 'tag'),
        ),
      );

      for (final badDns in <String>[
        'http://1.1.1.1/dns-query',
        'https://user:pass@1.1.1.1/dns-query',
        'https://1.1.1.1/dns-query?foo=bar',
        'https://1.1.1.1/dns-query#frag',
        '',
      ]) {
        expect(
          () => AndroidXrayConfigBuilder(
            options: AndroidXrayTunOptions(remoteDnsServer: badDns),
          ).build(profile),
          throwsA(
            isA<EngineException>()
                .having((e) => e.code, 'code', EngineErrorCode.invalidConfig)
                .having((e) => e.field, 'field', 'remoteDnsServer'),
          ),
        );
      }
    });

    test('end-to-end: UriParser -> AndroidXrayConfigBuilder.buildJson -> XrayConfigValidator', () {
      final parser = UriParser();
      const builder = AndroidXrayConfigBuilder();

      final profile = parser.parse(
        'vless://11111111-2222-3333-4444-555555555555@example.com:443'
        '?security=reality&encryption=none&pbk=abc123pbk&fp=random&spx=%2F'
        '&type=tcp&flow=xtls-rprx-vision&sni=example.com&sid=01020304#Test',
      );

      final rawJson = builder.buildJson(profile);
      expect(() => validator.validateJsonString(rawJson), returnsNormally);

      final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
      final proxy =
          (decoded['outbounds'] as List<dynamic>).first as Map<String, dynamic>;
      final reality = (proxy['streamSettings']
          as Map<String, dynamic>)['realitySettings'] as Map<String, dynamic>;
      expect(reality['password'], 'abc123pbk');
      expect(reality['fingerprint'], 'random');
      expect(reality['spiderX'], '/');
    });
  });
}