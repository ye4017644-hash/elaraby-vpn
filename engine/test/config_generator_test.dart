import 'dart:convert';

import 'package:elaraby_engine/config_generator/config_generator.dart';
import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/parser/parser.dart';
import 'package:test/test.dart';

void main() {
  final fixedTime = DateTime.utc(2026, 12, 19, 21, 0, 0);
  const generator = SingboxConfigGenerator();
  const validator = SingboxConfigValidator();

  group('SingboxConfigGenerator - Five Protocols', () {
    test('generates valid VLESS Reality config with mandatory log.disabled and no platform sections', () {
      final profile = Profile(
        id: 'p-vless',
        name: 'Dummy VLESS',
        protocol: VpnProtocol.vless,
        server: 'vless.example.com',
        port: 443,
        uuid: '00000000-0000-4000-8000-000000000001',
        flow: 'xtls-rprx-vision',
        transport: TransportType.tcp,
        security: SecurityType.reality,
        sni: 'sni.example.com',
        alpn: const <String>['h2', 'http/1.1'],
        fingerprint: 'chrome',
        publicKey: 'DUMMY_REALITY_PUB_KEY',
        shortId: 'abcd1234',
        createdAt: fixedTime,
        updatedAt: fixedTime,
      );

      final config = generator.generate(profile);

      expect(config['log'], equals(<String, dynamic>{'disabled': true}));
      expect(config.containsKey('inbounds'), isFalse);
      expect(config.containsKey('dns'), isFalse);
      expect(config.containsKey('route'), isFalse);

      final outbounds = config['outbounds'] as List<Map<String, dynamic>>;
      expect(outbounds.length, 2);
      expect(
        outbounds[1],
        equals(<String, dynamic>{'type': 'direct', 'tag': 'direct'}),
      );

      final proxy = outbounds[0];
      expect(proxy['type'], 'vless');
      expect(proxy['tag'], 'proxy');
      expect(proxy['server'], 'vless.example.com');
      expect(proxy['server_port'], 443);
      expect(proxy['uuid'], '00000000-0000-4000-8000-000000000001');
      expect(proxy['flow'], 'xtls-rprx-vision');
      expect(proxy.containsKey('transport'), isFalse);

      final tls = proxy['tls'] as Map<String, dynamic>;
      expect(tls['enabled'], isTrue);
      expect(tls['server_name'], 'sni.example.com');
      expect(tls['alpn'], equals(<String>['h2', 'http/1.1']));
      expect(
        tls['utls'],
        equals(<String, dynamic>{'enabled': true, 'fingerprint': 'chrome'}),
      );
      expect(
        tls['reality'],
        equals(<String, dynamic>{
          'enabled': true,
          'public_key': 'DUMMY_REALITY_PUB_KEY',
          'short_id': 'abcd1234',
        }),
      );
    });

    test('omits flow in VLESS when transport is not TCP or security is none', () {
      final wsProfile = Profile(
        id: 'p-vless-ws-flow',
        name: 'Dummy VLESS WS Flow',
        protocol: VpnProtocol.vless,
        server: 'ws.example.com',
        port: 443,
        uuid: '00000000-0000-4000-8000-000000000001',
        flow: 'xtls-rprx-vision',
        transport: TransportType.ws,
        transportPath: '/ws',
        security: SecurityType.tls,
        sni: 'ws.example.com',
        createdAt: fixedTime,
        updatedAt: fixedTime,
      );

      final wsConfig = generator.generate(wsProfile);
      final wsProxy =
          (wsConfig['outbounds'] as List<Map<String, dynamic>>).first;
      expect(wsProxy.containsKey('flow'), isFalse);

      final plainTcpProfile = wsProfile.copyWith(
        transport: TransportType.tcp,
        transportPath: null,
        security: SecurityType.none,
        sni: null,
      );
      final plainConfig = generator.generate(plainTcpProfile);
      final plainProxy =
          (plainConfig['outbounds'] as List<Map<String, dynamic>>).first;
      expect(plainProxy.containsKey('flow'), isFalse);
    });

    test('generates valid VMess WS + TLS config', () {
      final profile = Profile(
        id: 'p-vmess',
        name: 'Dummy VMess',
        protocol: VpnProtocol.vmess,
        server: '198.51.100.10',
        port: 8443,
        uuid: '00000000-0000-4000-8000-000000000002',
        alterId: 0,
        vmessSecurity: 'auto',
        transport: TransportType.ws,
        transportPath: '/dummy-ws',
        transportHost: 'ws.example.com',
        security: SecurityType.tls,
        sni: 'ws.example.com',
        createdAt: fixedTime,
        updatedAt: fixedTime,
      );

      final config = generator.generate(profile);
      final proxy = (config['outbounds'] as List<Map<String, dynamic>>).first;

      expect(proxy['type'], 'vmess');
      expect(proxy['server'], '198.51.100.10');
      expect(proxy['server_port'], 8443);
      expect(proxy['uuid'], '00000000-0000-4000-8000-000000000002');
      expect(proxy['security'], 'auto');
      expect(proxy['alter_id'], 0);
      expect(
        proxy['transport'],
        equals(<String, dynamic>{
          'type': 'ws',
          'path': '/dummy-ws',
          'headers': <String, String>{'Host': 'ws.example.com'},
        }),
      );
      expect((proxy['tls'] as Map<String, dynamic>)['enabled'], isTrue);
    });

    test('generates valid Trojan gRPC + TLS and HTTP transport configs', () {
      final grpcProfile = Profile(
        id: 'p-trojan-grpc',
        name: 'Dummy Trojan gRPC',
        protocol: VpnProtocol.trojan,
        server: 'trojan.example.com',
        port: 443,
        password: 'dummy-trojan-password',
        transport: TransportType.grpc,
        grpcServiceName: 'dummy-grpc-svc',
        security: SecurityType.tls,
        sni: 'trojan.example.com',
        createdAt: fixedTime,
        updatedAt: fixedTime,
      );

      final grpcConfig = generator.generate(grpcProfile);
      final grpcProxy =
          (grpcConfig['outbounds'] as List<Map<String, dynamic>>).first;
      expect(grpcProxy['type'], 'trojan');
      expect(grpcProxy['password'], 'dummy-trojan-password');
      expect(
        grpcProxy['transport'],
        equals(<String, dynamic>{
          'type': 'grpc',
          'service_name': 'dummy-grpc-svc',
        }),
      );

      final httpProfile = grpcProfile.copyWith(
        transport: TransportType.http,
        transportHost: 'h2.example.com',
        transportPath: '/h2-path',
        grpcServiceName: null,
      );
      final httpConfig = generator.generate(httpProfile);
      final httpProxy =
          (httpConfig['outbounds'] as List<Map<String, dynamic>>).first;
      expect(
        httpProxy['transport'],
        equals(<String, dynamic>{
          'type': 'http',
          'host': <String>['h2.example.com'],
          'path': '/h2-path',
        }),
      );
    });

    test('generates valid Shadowsocks config preserving edge spaces in password', () {
      const spacedPassword = '  dummy-ss-pass  ';
      final profile = Profile(
        id: 'p-ss',
        name: 'Dummy SS',
        protocol: VpnProtocol.shadowsocks,
        server: '198.51.100.20',
        port: 8388,
        method: 'aes-256-gcm',
        password: spacedPassword,
        createdAt: fixedTime,
        updatedAt: fixedTime,
      );

      final config = generator.generate(profile);
      final proxy = (config['outbounds'] as List<Map<String, dynamic>>).first;

      expect(proxy['type'], 'shadowsocks');
      expect(proxy['server'], '198.51.100.20');
      expect(proxy['server_port'], 8388);
      expect(proxy['method'], 'aes-256-gcm');
      expect(proxy['password'], spacedPassword);
      expect(proxy.containsKey('tls'), isFalse);
      expect(proxy.containsKey('transport'), isFalse);
    });

    test('generates valid Hysteria2 config with TLS and obfs', () {
      final profile = Profile(
        id: 'p-hy2',
        name: 'Dummy HY2',
        protocol: VpnProtocol.hysteria2,
        server: 'hy2.example.com',
        port: 443,
        password: 'dummy-hy2-password',
        security: SecurityType.tls,
        sni: 'hy2.example.com',
        allowInsecure: true,
        obfsType: 'salamander',
        obfsPassword: 'dummy-obfs-password',
        createdAt: fixedTime,
        updatedAt: fixedTime,
      );

      final config = generator.generate(profile);
      final proxy = (config['outbounds'] as List<Map<String, dynamic>>).first;

      expect(proxy['type'], 'hysteria2');
      expect(proxy['password'], 'dummy-hy2-password');
      expect(
        proxy['obfs'],
        equals(<String, dynamic>{
          'type': 'salamander',
          'password': 'dummy-obfs-password',
        }),
      );
      expect(
        proxy['tls'],
        equals(<String, dynamic>{
          'enabled': true,
          'server_name': 'hy2.example.com',
          'insecure': true,
        }),
      );
    });

    test('lowercases Shadowsocks method and Hysteria2 obfsType before emitting', () {
      final ssProfile = Profile(
        id: 'p-ss-upper',
        name: 'Dummy SS Upper',
        protocol: VpnProtocol.shadowsocks,
        server: '198.51.100.25',
        port: 8388,
        method: 'AES-256-GCM',
        password: 'dummy-ss-password',
        createdAt: fixedTime,
        updatedAt: fixedTime,
      );

      final ssConfig = generator.generate(ssProfile);
      final ssProxy =
          (ssConfig['outbounds'] as List<Map<String, dynamic>>).first;
      expect(ssProxy['method'], 'aes-256-gcm');

      final hy2Profile = Profile(
        id: 'p-hy2-mixed',
        name: 'Dummy HY2 Mixed',
        protocol: VpnProtocol.hysteria2,
        server: 'hy2.example.com',
        port: 443,
        password: 'dummy-hy2-password',
        security: SecurityType.tls,
        sni: 'hy2.example.com',
        obfsType: 'Salamander',
        obfsPassword: 'dummy-obfs-password',
        createdAt: fixedTime,
        updatedAt: fixedTime,
      );

      final hy2Config = generator.generate(hy2Profile);
      final hy2Proxy =
          (hy2Config['outbounds'] as List<Map<String, dynamic>>).first;
      expect(
        hy2Proxy['obfs'],
        equals(<String, dynamic>{
          'type': 'salamander',
          'password': 'dummy-obfs-password',
        }),
      );
    });
  });

  group('SingboxConfigGenerator - Error Handling & Privacy', () {
    test('rejects missing fields and unsupported protocol options without leaking secrets', () {
      final missingUuidVless = Profile(
        id: 'bad-1',
        name: 'Secret Node',
        protocol: VpnProtocol.vless,
        server: 'secret.example.invalid',
        port: 443,
        createdAt: fixedTime,
        updatedAt: fixedTime,
      );

      expect(
        () => generator.generate(missingUuidVless),
        throwsA(
          predicate<EngineException>(
            (e) =>
                e.code == EngineErrorCode.missingRequiredField &&
                e.field == 'uuid' &&
                !e.toString().contains('secret.example.invalid'),
          ),
        ),
      );

      final vmessReality = Profile(
        id: 'bad-2',
        name: 'VMess Reality',
        protocol: VpnProtocol.vmess,
        server: 'vmess.example.com',
        port: 443,
        uuid: '00000000-0000-4000-8000-000000000002',
        security: SecurityType.reality,
        publicKey: 'SECRET_PUB_KEY',
        createdAt: fixedTime,
        updatedAt: fixedTime,
      );

      expect(
        () => generator.generate(vmessReality),
        throwsA(
          predicate<EngineException>(
            (e) =>
                e.code == EngineErrorCode.unsupportedSecurity &&
                e.field == 'security' &&
                !e.toString().contains('SECRET_PUB_KEY'),
          ),
        ),
      );

      final ssWithWs = Profile(
        id: 'bad-3',
        name: 'SS WS',
        protocol: VpnProtocol.shadowsocks,
        server: '198.51.100.21',
        port: 8388,
        method: 'aes-256-gcm',
        password: 'SECRET_SS_PASSWORD',
        transport: TransportType.ws,
        createdAt: fixedTime,
        updatedAt: fixedTime,
      );

      expect(
        () => generator.generate(ssWithWs),
        throwsA(
          predicate<EngineException>(
            (e) =>
                e.code == EngineErrorCode.unsupportedTransport &&
                e.field == 'transport' &&
                !e.toString().contains('SECRET_SS_PASSWORD'),
          ),
        ),
      );

      final hy2NoTls = Profile(
        id: 'bad-4',
        name: 'HY2 No TLS',
        protocol: VpnProtocol.hysteria2,
        server: 'hy2.example.com',
        port: 443,
        password: 'SECRET_HY2_PASSWORD',
        security: SecurityType.none,
        createdAt: fixedTime,
        updatedAt: fixedTime,
      );

      expect(
        () => generator.generate(hy2NoTls),
        throwsA(
          const EngineException(
            EngineErrorCode.unsupportedSecurity,
            field: 'security',
          ),
        ),
      );
    });
  });

  group('SingboxConfigValidator - Zero Logging & Structural Checks', () {
    Map<String, dynamic> validBaseConfig() {
      return <String, dynamic>{
        'log': <String, dynamic>{'disabled': true},
        'outbounds': <Map<String, dynamic>>[
          <String, dynamic>{
            'type': 'shadowsocks',
            'tag': 'proxy',
            'server': '198.51.100.20',
            'server_port': 8388,
            'method': 'aes-256-gcm',
            'password': 'dummy-password',
          },
          <String, dynamic>{'type': 'direct', 'tag': 'direct'},
        ],
      };
    }

    test('rejects config when log section is missing or disabled is not true', () {
      final missingLog = validBaseConfig()..remove('log');
      expect(
        () => validator.validate(missingLog),
        throwsA(
          const EngineException(
            EngineErrorCode.loggingNotDisabled,
            field: 'log',
          ),
        ),
      );

      final enabledLog = validBaseConfig()
        ..['log'] = <String, dynamic>{'disabled': false, 'level': 'info'};
      expect(
        () => validator.validate(enabledLog),
        throwsA(
          const EngineException(
            EngineErrorCode.loggingNotDisabled,
            field: 'log',
          ),
        ),
      );

      final fileOutputLog = validBaseConfig()
        ..['log'] = <String, dynamic>{
          'disabled': true,
          'output': '/tmp/traffic.log',
        };
      expect(
        () => validator.validate(fileOutputLog),
        throwsA(
          const EngineException(
            EngineErrorCode.loggingNotDisabled,
            field: 'log',
          ),
        ),
      );
    });

    test('rejects empty outbounds, duplicate tags, or missing proxy outbound', () {
      final emptyOutbounds = validBaseConfig()..['outbounds'] = <dynamic>[];
      expect(
        () => validator.validate(emptyOutbounds),
        throwsA(
          const EngineException(
            EngineErrorCode.invalidConfig,
            field: 'outbounds',
          ),
        ),
      );

      final onlyDirect = validBaseConfig()
        ..['outbounds'] = <Map<String, dynamic>>[
          <String, dynamic>{'type': 'direct', 'tag': 'direct'},
        ];
      expect(
        () => validator.validate(onlyDirect),
        throwsA(
          const EngineException(
            EngineErrorCode.invalidConfig,
            field: 'outbounds',
          ),
        ),
      );

      final duplicateTag = validBaseConfig();
      (duplicateTag['outbounds'] as List<Map<String, dynamic>>)[1]['tag'] =
          'proxy';
      expect(
        () => validator.validate(duplicateTag),
        throwsA(
          const EngineException(EngineErrorCode.invalidConfig, field: 'tag'),
        ),
      );
    });

    test('validateJsonString rejects malformed JSON without leaking raw input', () {
      const brokenJson = '{"secret_server": "private.example.invalid"';

      expect(
        () => validator.validateJsonString(brokenJson),
        throwsA(
          predicate<EngineException>(
            (e) =>
                e.code == EngineErrorCode.invalidJson &&
                e.field == 'config' &&
                !e.toString().contains('private.example.invalid'),
          ),
        ),
      );
    });
  });

  group('SingboxConfigGenerator - Options & End-to-End Pipeline', () {
    test('allows platform runtimes to inject optional inbounds/dns/route later', () {
      final profile = Profile(
        id: 'p-opt',
        name: 'Dummy Opt',
        protocol: VpnProtocol.shadowsocks,
        server: '198.51.100.30',
        port: 8388,
        method: 'aes-256-gcm',
        password: 'dummy-password',
        createdAt: fixedTime,
        updatedAt: fixedTime,
      );

      final config = generator.generate(
        profile,
        options: const SingboxConfigOptions(
          inbounds: <Map<String, dynamic>>[
            <String, dynamic>{'type': 'mixed', 'tag': 'mixed-in'},
          ],
          dns: <String, dynamic>{'servers': <dynamic>[]},
          route: <String, dynamic>{'final': 'proxy'},
        ),
      );

      expect(config['inbounds'], isA<List<dynamic>>());
      expect(config['dns'], isA<Map<String, dynamic>>());
      expect(config['route'], isA<Map<String, dynamic>>());
      expect(config['log'], equals(<String, dynamic>{'disabled': true}));
    });

    test('end-to-end: UriParser -> generateJson -> validateJsonString', () {
      final parser = UriParser(
        idGenerator: () => 'e2e-id-1',
        clock: () => fixedTime,
      );
      const uri =
          'vless://00000000-0000-4000-8000-000000000099@e2e.example.com:443'
          '?type=ws&path=%2Fws&host=e2e.example.com&security=tls&sni=e2e.example.com#E2E';

      final profile = parser.parse(uri);
      final jsonText = generator.generateJson(profile, pretty: true);

      expect(() => validator.validateJsonString(jsonText), returnsNormally);
      final decoded = jsonDecode(jsonText) as Map<String, dynamic>;
      expect((decoded['log'] as Map<String, dynamic>)['disabled'], isTrue);
    });
  });
}