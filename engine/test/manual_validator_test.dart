import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/parser/parser.dart';
import 'package:test/test.dart';

void main() {
  final fixedClockTime = DateTime(2026, 12, 19, 20, 0, 0);
  var idCounter = 0;

  ManualProfileValidator createValidator() {
    idCounter = 0;
    return ManualProfileValidator(
      idGenerator: () => 'manual-id-${++idCounter}',
      clock: () => fixedClockTime,
    );
  }

  group('ManualProfileValidator - Valid Inputs', () {
    test('builds valid VLESS Reality manual profile with injected ID and UTC clock', () {
      final validator = createValidator();
      final profile = validator.validateAndBuild(
        ManualProfileInput(
          name: '  Dummy VLESS Manual  ',
          protocol: VpnProtocol.vless,
          server: 'vless.example.com',
          port: 443,
          uuid: '00000000-0000-4000-8000-000000000010',
          flow: 'xtls-rprx-vision',
          transport: TransportType.tcp,
          security: SecurityType.reality,
          sni: 'sni.example.com',
          fingerprint: 'chrome',
          publicKey: 'DUMMY_REALITY_PUB_KEY',
          shortId: 'ab12',
          alpn: const <String>[' h2 ', '', 'http/1.1'],
        ),
      );

      expect(profile.id, 'manual-id-1');
      expect(profile.name, 'Dummy VLESS Manual');
      expect(profile.source, ProfileSource.manual);
      expect(profile.protocol, VpnProtocol.vless);
      expect(profile.server, 'vless.example.com');
      expect(profile.port, 443);
      expect(profile.alpn, const <String>['h2', 'http/1.1']);
      expect(profile.createdAt, fixedClockTime.toUtc());
      expect(profile.updatedAt, fixedClockTime.toUtc());
    });

    test('builds valid VMess WS+TLS manual profile with default security auto', () {
      final validator = createValidator();
      final profile = validator.validateAndBuild(
        ManualProfileInput(
          name: 'Dummy VMess Manual',
          protocol: VpnProtocol.vmess,
          server: '198.51.100.40',
          port: 8443,
          uuid: '00000000-0000-4000-8000-000000000011',
          transport: TransportType.ws,
          transportPath: '/ws',
          transportHost: 'ws.example.com',
          security: SecurityType.tls,
          sni: 'ws.example.com',
        ),
      );

      expect(profile.protocol, VpnProtocol.vmess);
      expect(profile.vmessSecurity, 'auto');
      expect(profile.alterId, 0);
      expect(profile.transport, TransportType.ws);
      expect(profile.security, SecurityType.tls);
    });

    test('builds valid Trojan gRPC+TLS manual profile', () {
      final validator = createValidator();
      final profile = validator.validateAndBuild(
        ManualProfileInput(
          name: 'Dummy Trojan Manual',
          protocol: VpnProtocol.trojan,
          server: 'trojan.example.com',
          port: 443,
          password: 'dummy-trojan-password',
          transport: TransportType.grpc,
          grpcServiceName: 'dummy-service',
          security: SecurityType.tls,
          sni: 'trojan.example.com',
        ),
      );

      expect(profile.protocol, VpnProtocol.trojan);
      expect(profile.grpcServiceName, 'dummy-service');
      expect(profile.security, SecurityType.tls);
    });

    test('allows gRPC transport with empty or omitted grpcServiceName', () {
      final validator = createValidator();
      final profile = validator.validateAndBuild(
        ManualProfileInput(
          name: 'Trojan gRPC Optional Service',
          protocol: VpnProtocol.trojan,
          server: 'trojan.example.com',
          port: 443,
          password: 'dummy-password',
          transport: TransportType.grpc,
          grpcServiceName: '   ',
          security: SecurityType.tls,
        ),
      );

      expect(profile.transport, TransportType.grpc);
      expect(profile.grpcServiceName, isNull);
    });

    test('builds valid Shadowsocks manual profile', () {
      final validator = createValidator();
      final profile = validator.validateAndBuild(
        ManualProfileInput(
          name: 'Dummy SS Manual',
          protocol: VpnProtocol.shadowsocks,
          server: '198.51.100.50',
          port: 8388,
          method: 'aes-256-gcm',
          password: 'dummy-ss-password',
        ),
      );

      expect(profile.protocol, VpnProtocol.shadowsocks);
      expect(profile.method, 'aes-256-gcm');
      expect(profile.transport, TransportType.tcp);
      expect(profile.security, SecurityType.none);
    });

    test('builds valid Hysteria2 manual profile with obfs', () {
      final validator = createValidator();
      final profile = validator.validateAndBuild(
        ManualProfileInput(
          name: 'Dummy HY2 Manual',
          protocol: VpnProtocol.hysteria2,
          server: 'hy2.example.com',
          port: 443,
          password: 'dummy-hy2-password',
          security: SecurityType.tls,
          sni: 'hy2.example.com',
          obfsType: 'salamander',
          obfsPassword: 'dummy-obfs-password',
        ),
      );

      expect(profile.protocol, VpnProtocol.hysteria2);
      expect(profile.obfsType, 'salamander');
      expect(profile.obfsPassword, 'dummy-obfs-password');
    });

    test('preserves leading and trailing spaces in password verbatim', () {
      final validator = createValidator();
      const spacedPassword = '  dummy-pass-with-edge-spaces  ';

      final profile = validator.validateAndBuild(
        ManualProfileInput(
          name: 'Spaced Password Trojan',
          protocol: VpnProtocol.trojan,
          server: 'trojan.example.com',
          port: 443,
          password: spacedPassword,
          security: SecurityType.tls,
        ),
      );

      expect(profile.password, spacedPassword);
    });

    test('strips irrelevant fields for protocols, transports, and security modes', () {
      final validator = createValidator();

      final ssProfile = validator.validateAndBuild(
        ManualProfileInput(
          name: 'Clean SS',
          protocol: VpnProtocol.shadowsocks,
          server: '198.51.100.51',
          port: 8388,
          method: 'aes-256-gcm',
          password: 'dummy-ss-password',
          uuid: '00000000-0000-4000-8000-000000000099',
          flow: 'xtls-rprx-vision',
          alterId: 4,
          vmessSecurity: 'aes-128-gcm',
          transportPath: '/unused',
          transportHost: 'unused.example.com',
          grpcServiceName: 'unused-grpc',
          sni: 'unused-sni.example.com',
          alpn: const <String>['h2'],
          fingerprint: 'chrome',
          publicKey: 'UNUSED_PUB',
          shortId: '1234',
          spiderX: '/',
          allowInsecure: true,
          obfsType: 'salamander',
          obfsPassword: 'unused-obfs-password',
        ),
      );

      expect(ssProfile.uuid, isNull);
      expect(ssProfile.flow, isNull);
      expect(ssProfile.alterId, 0);
      expect(ssProfile.vmessSecurity, isNull);
      expect(ssProfile.transportPath, isNull);
      expect(ssProfile.transportHost, isNull);
      expect(ssProfile.grpcServiceName, isNull);
      expect(ssProfile.sni, isNull);
      expect(ssProfile.alpn, isEmpty);
      expect(ssProfile.fingerprint, isNull);
      expect(ssProfile.publicKey, isNull);
      expect(ssProfile.shortId, isNull);
      expect(ssProfile.spiderX, isNull);
      expect(ssProfile.allowInsecure, isFalse);
      expect(ssProfile.obfsType, isNull);
      expect(ssProfile.obfsPassword, isNull);

      final vlessTlsProfile = validator.validateAndBuild(
        ManualProfileInput(
          name: 'Clean VLESS TLS',
          protocol: VpnProtocol.vless,
          server: 'vless.example.com',
          port: 443,
          uuid: '00000000-0000-4000-8000-000000000099',
          password: 'unused-password',
          method: 'aes-256-gcm',
          transport: TransportType.ws,
          transportPath: '/ws',
          grpcServiceName: 'unused-grpc',
          security: SecurityType.tls,
          sni: 'vless.example.com',
          publicKey: 'UNUSED_REALITY_PUB',
          shortId: 'ab12',
          spiderX: '/',
          obfsType: 'salamander',
          obfsPassword: 'unused-obfs-password',
        ),
      );

      expect(vlessTlsProfile.password, isNull);
      expect(vlessTlsProfile.method, isNull);
      expect(vlessTlsProfile.transportPath, '/ws');
      expect(vlessTlsProfile.grpcServiceName, isNull);
      expect(vlessTlsProfile.publicKey, isNull);
      expect(vlessTlsProfile.shortId, isNull);
      expect(vlessTlsProfile.spiderX, isNull);
      expect(vlessTlsProfile.obfsType, isNull);
      expect(vlessTlsProfile.obfsPassword, isNull);
    });
  });

  group('ManualProfileValidator - Validation Errors & Privacy', () {
    test('rejects missing name, invalid host, and out-of-range ports', () {
      final validator = createValidator();

      expect(
        () => validator.validateAndBuild(
          ManualProfileInput(
            name: '   ',
            protocol: VpnProtocol.shadowsocks,
            server: 'ss.example.com',
            port: 8388,
            method: 'aes-256-gcm',
            password: 'dummy',
          ),
        ),
        throwsA(
          const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'name',
          ),
        ),
      );

      expect(
        () => validator.validateAndBuild(
          ManualProfileInput(
            name: 'Bad Host',
            protocol: VpnProtocol.shadowsocks,
            server: 'bad host/path',
            port: 8388,
            method: 'aes-256-gcm',
            password: 'dummy',
          ),
        ),
        throwsA(
          const EngineException(EngineErrorCode.invalidHost, field: 'server'),
        ),
      );

      for (final invalidPort in <int>[0, -1, 65536]) {
        expect(
          () => validator.validateAndBuild(
            ManualProfileInput(
              name: 'Bad Port',
              protocol: VpnProtocol.shadowsocks,
              server: 'ss.example.com',
              port: invalidPort,
              method: 'aes-256-gcm',
              password: 'dummy',
            ),
          ),
          throwsA(
            const EngineException(EngineErrorCode.invalidPort, field: 'port'),
          ),
        );
      }
    });

    test('rejects missing required fields across all five protocols', () {
      final validator = createValidator();

      expect(
        () => validator.validateAndBuild(
          ManualProfileInput(
            name: 'VLESS no uuid',
            protocol: VpnProtocol.vless,
            server: 'vless.example.com',
            port: 443,
          ),
        ),
        throwsA(
          const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'uuid',
          ),
        ),
      );

      expect(
        () => validator.validateAndBuild(
          ManualProfileInput(
            name: 'VLESS reality no pbk',
            protocol: VpnProtocol.vless,
            server: 'vless.example.com',
            port: 443,
            uuid: '00000000-0000-4000-8000-000000000010',
            security: SecurityType.reality,
          ),
        ),
        throwsA(
          const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'publicKey',
          ),
        ),
      );

      expect(
        () => validator.validateAndBuild(
          ManualProfileInput(
            name: 'Trojan whitespace-only pass',
            protocol: VpnProtocol.trojan,
            server: 'trojan.example.com',
            port: 443,
            password: '   ',
            security: SecurityType.tls,
          ),
        ),
        throwsA(
          const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'password',
          ),
        ),
      );

      expect(
        () => validator.validateAndBuild(
          ManualProfileInput(
            name: 'SS no method',
            protocol: VpnProtocol.shadowsocks,
            server: 'ss.example.com',
            port: 8388,
            password: 'dummy',
          ),
        ),
        throwsA(
          const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'method',
          ),
        ),
      );

      expect(
        () => validator.validateAndBuild(
          ManualProfileInput(
            name: 'HY2 obfs no pass',
            protocol: VpnProtocol.hysteria2,
            server: 'hy2.example.com',
            port: 443,
            password: 'dummy',
            security: SecurityType.tls,
            obfsType: 'salamander',
          ),
        ),
        throwsA(
          const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'obfsPassword',
          ),
        ),
      );
    });

    test('rejects unsupported transport/security combinations and negative alterId', () {
      final validator = createValidator();

      expect(
        () => validator.validateAndBuild(
          ManualProfileInput(
            name: 'VMess Reality',
            protocol: VpnProtocol.vmess,
            server: 'vmess.example.com',
            port: 443,
            uuid: '00000000-0000-4000-8000-000000000011',
            security: SecurityType.reality,
          ),
        ),
        throwsA(
          const EngineException(
            EngineErrorCode.unsupportedSecurity,
            field: 'security',
          ),
        ),
      );

      expect(
        () => validator.validateAndBuild(
          ManualProfileInput(
            name: 'VMess negative alterId',
            protocol: VpnProtocol.vmess,
            server: 'vmess.example.com',
            port: 443,
            uuid: '00000000-0000-4000-8000-000000000011',
            alterId: -1,
          ),
        ),
        throwsA(
          const EngineException(
            EngineErrorCode.invalidConfig,
            field: 'alterId',
          ),
        ),
      );

      expect(
        () => validator.validateAndBuild(
          ManualProfileInput(
            name: 'SS with WS',
            protocol: VpnProtocol.shadowsocks,
            server: 'ss.example.com',
            port: 8388,
            method: 'aes-256-gcm',
            password: 'dummy',
            transport: TransportType.ws,
          ),
        ),
        throwsA(
          const EngineException(
            EngineErrorCode.unsupportedTransport,
            field: 'transport',
          ),
        ),
      );

      expect(
        () => validator.validateAndBuild(
          ManualProfileInput(
            name: 'HY2 without TLS',
            protocol: VpnProtocol.hysteria2,
            server: 'hy2.example.com',
            port: 443,
            password: 'dummy',
            security: SecurityType.none,
          ),
        ),
        throwsA(
          const EngineException(
            EngineErrorCode.unsupportedSecurity,
            field: 'security',
          ),
        ),
      );
    });

    test('ManualProfileInput.toString() redacts all sensitive details', () {
      final input = ManualProfileInput(
        name: 'Private Server Name',
        protocol: VpnProtocol.trojan,
        server: 'secret.example.invalid',
        port: 443,
        password: 'SUPER_SECRET_PASSWORD',
        sni: 'sni.example.invalid',
      );

      final text = input.toString();
      expect(text, 'ManualProfileInput(protocol: trojan, [REDACTED])');
      expect(text, isNot(contains('Private Server Name')));
      expect(text, isNot(contains('secret.example.invalid')));
      expect(text, isNot(contains('SUPER_SECRET_PASSWORD')));
      expect(text, isNot(contains('sni.example.invalid')));
    });
  });
}