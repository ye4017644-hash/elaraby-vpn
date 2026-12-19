import 'dart:convert';

import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/parser/parser_helpers.dart';
import 'package:elaraby_engine/parser/parser_limits.dart';
import 'package:elaraby_engine/parser/uri_parser.dart';
import 'package:test/test.dart';

void main() {
  final fixedClockTime = DateTime(2026, 12, 19, 15, 30, 0);
  var idCounter = 0;

  UriParser createParser() {
    idCounter = 0;
    return UriParser(
      idGenerator: () => 'test-id-${++idCounter}',
      clock: () => fixedClockTime,
    );
  }

  group('UriParser - VLESS', () {
    test('parses VLESS Reality URI with injected ID and UTC clock', () {
      final parser = createParser();
      const uri =
          'vless://00000000-0000-4000-8000-000000000001@node1.example.com:443'
          '?type=tcp&security=reality&flow=xtls-rprx-vision'
          '&sni=sni.example.com&fp=chrome&pbk=DUMMY_PUBLIC_KEY_123'
          '&sid=a1b2&spx=%2F&alpn=h2,http/1.1#Dummy%20VLESS';

      final profile = parser.parse(uri, source: ProfileSource.qr);

      expect(profile.id, 'test-id-1');
      expect(profile.name, 'Dummy VLESS');
      expect(profile.protocol, VpnProtocol.vless);
      expect(profile.source, ProfileSource.qr);
      expect(profile.server, 'node1.example.com');
      expect(profile.port, 443);
      expect(profile.uuid, '00000000-0000-4000-8000-000000000001');
      expect(profile.flow, 'xtls-rprx-vision');
      expect(profile.transport, TransportType.tcp);
      expect(profile.security, SecurityType.reality);
      expect(profile.sni, 'sni.example.com');
      expect(profile.fingerprint, 'chrome');
      expect(profile.publicKey, 'DUMMY_PUBLIC_KEY_123');
      expect(profile.shortId, 'a1b2');
      expect(profile.spiderX, '/');
      expect(profile.alpn, const <String>['h2', 'http/1.1']);
      expect(profile.createdAt, fixedClockTime.toUtc());
      expect(profile.updatedAt, fixedClockTime.toUtc());
    });

    test('rejects VLESS Reality without public key', () {
      final parser = createParser();
      const uri =
          'vless://00000000-0000-4000-8000-000000000001@node1.example.com:443'
          '?security=reality';

      expect(
        () => parser.parse(uri),
        throwsA(
          const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'publicKey',
          ),
        ),
      );
    });
  });

  group('UriParser - VMess', () {
    test('parses valid VMess base64 JSON URI', () {
      final parser = createParser();
      final vmessJson = jsonEncode(<String, dynamic>{
        'v': '2',
        'ps': 'Dummy VMess',
        'add': '198.51.100.10',
        'port': '8443',
        'id': '00000000-0000-4000-8000-000000000002',
        'aid': '0',
        'scy': 'auto',
        'net': 'ws',
        'host': 'ws.example.com',
        'path': '/dummy-ws',
        'tls': 'tls',
        'sni': 'ws.example.com',
        'alpn': 'http/1.1',
      });
      final uri = 'vmess://${base64Encode(utf8.encode(vmessJson))}';

      final profile = parser.parse(uri);

      expect(profile.protocol, VpnProtocol.vmess);
      expect(profile.name, 'Dummy VMess');
      expect(profile.server, '198.51.100.10');
      expect(profile.port, 8443);
      expect(profile.uuid, '00000000-0000-4000-8000-000000000002');
      expect(profile.alterId, 0);
      expect(profile.vmessSecurity, 'auto');
      expect(profile.transport, TransportType.ws);
      expect(profile.transportPath, '/dummy-ws');
      expect(profile.transportHost, 'ws.example.com');
      expect(profile.security, SecurityType.tls);
      expect(profile.sni, 'ws.example.com');
    });

    test('maps VMess net=h2 to TransportType.http', () {
      final parser = createParser();
      final vmessJson = jsonEncode(<String, dynamic>{
        'v': '2',
        'ps': 'Dummy VMess H2',
        'add': 'h2.example.com',
        'port': 443,
        'id': '00000000-0000-4000-8000-000000000003',
        'net': 'h2',
        'path': '/h2-path',
        'tls': 'tls',
      });
      final uri = 'vmess://${base64Encode(utf8.encode(vmessJson))}';

      final profile = parser.parse(uri);

      expect(profile.transport, TransportType.http);
      expect(profile.transportPath, '/h2-path');
      expect(profile.name, 'Dummy VMess H2');
    });

    test('strips #fragment before base64 decoding and uses it when ps is empty', () {
      final parser = createParser();
      final vmessJson = jsonEncode(<String, dynamic>{
        'v': '2',
        'ps': '',
        'add': 'frag.example.com',
        'port': 443,
        'id': '00000000-0000-4000-8000-000000000004',
        'net': 'tcp',
      });
      final uri =
          'vmess://${base64Encode(utf8.encode(vmessJson))}#Fallback%20VMess%20Name';

      final profile = parser.parse(uri);

      expect(profile.name, 'Fallback VMess Name');
      expect(profile.server, 'frag.example.com');
    });

    test('rejects VMess with invalid base64 without leaking payload', () {
      final parser = createParser();
      const badUri = 'vmess://NOT_VALID_BASE64_SECRET!!!';

      expect(
        () => parser.parse(badUri),
        throwsA(
          predicate<EngineException>(
            (e) =>
                e.code == EngineErrorCode.invalidEncoding &&
                !e.toString().contains('NOT_VALID_BASE64_SECRET'),
          ),
        ),
      );
    });
  });

  group('UriParser - Trojan', () {
    test('parses Trojan URI with default TLS and gRPC transport', () {
      final parser = createParser();
      const uri =
          'trojan://dummy-pass%3A123@trojan.example.com:443'
          '?type=grpc&serviceName=dummy-grpc&sni=trojan.example.com#Dummy%20Trojan';

      final profile = parser.parse(uri);

      expect(profile.protocol, VpnProtocol.trojan);
      expect(profile.name, 'Dummy Trojan');
      expect(profile.password, 'dummy-pass:123');
      expect(profile.server, 'trojan.example.com');
      expect(profile.port, 443);
      expect(profile.security, SecurityType.tls);
      expect(profile.transport, TransportType.grpc);
      expect(profile.grpcServiceName, 'dummy-grpc');
      expect(profile.sni, 'trojan.example.com');
    });
  });

  group('UriParser - Shadowsocks', () {
    test('parses SIP002 base64 userinfo format with colon in password', () {
      final parser = createParser();
      final userInfo = base64UrlEncode(
        utf8.encode('aes-256-gcm:dummy:pass:with:colons'),
      ).replaceAll('=', '');
      final uri = 'ss://$userInfo@198.51.100.20:8388#Dummy%20SS';

      final profile = parser.parse(uri);

      expect(profile.protocol, VpnProtocol.shadowsocks);
      expect(profile.name, 'Dummy SS');
      expect(profile.method, 'aes-256-gcm');
      expect(profile.password, 'dummy:pass:with:colons');
      expect(profile.server, '198.51.100.20');
      expect(profile.port, 8388);
    });

    test('parses legacy full-base64 Shadowsocks format', () {
      final parser = createParser();
      final encoded = base64Encode(
        utf8.encode('chacha20-ietf-poly1305:dummy-legacy-pass@ss.example.com:9000'),
      );
      final uri = 'ss://$encoded#Legacy%20SS';

      final profile = parser.parse(uri);

      expect(profile.protocol, VpnProtocol.shadowsocks);
      expect(profile.method, 'chacha20-ietf-poly1305');
      expect(profile.password, 'dummy-legacy-pass');
      expect(profile.server, 'ss.example.com');
      expect(profile.port, 9000);
      expect(profile.name, 'Legacy SS');
    });

    test('rejects Shadowsocks URI containing plugin parameter', () {
      final parser = createParser();
      final userInfo = base64UrlEncode(
        utf8.encode('aes-256-gcm:dummy-ss-pass'),
      ).replaceAll('=', '');
      final uri =
          'ss://$userInfo@198.51.100.20:8388/?plugin=obfs-local%3Bobfs%3Dhttp#Plugin%20SS';

      expect(
        () => parser.parse(uri),
        throwsA(
          predicate<EngineException>(
            (e) =>
                e.code == EngineErrorCode.unsupportedFeature &&
                e.field == 'plugin' &&
                !e.toString().contains('obfs-local'),
          ),
        ),
      );
    });
  });

  group('UriParser - Hysteria2', () {
    test('parses hy2 alias with obfs settings', () {
      final parser = createParser();
      const uri =
          'hy2://dummy-hy2-pass@hy2.example.com:443'
          '?sni=hy2.example.com&obfs=salamander&obfs-password=dummy-obfs&insecure=1#Dummy%20HY2';

      final profile = parser.parse(uri);

      expect(profile.protocol, VpnProtocol.hysteria2);
      expect(profile.name, 'Dummy HY2');
      expect(profile.password, 'dummy-hy2-pass');
      expect(profile.server, 'hy2.example.com');
      expect(profile.port, 443);
      expect(profile.security, SecurityType.tls);
      expect(profile.sni, 'hy2.example.com');
      expect(profile.obfsType, 'salamander');
      expect(profile.obfsPassword, 'dummy-obfs');
      expect(profile.allowInsecure, isTrue);
    });

    test('rejects Hysteria2 with obfs but missing obfs-password', () {
      final parser = createParser();
      const uri = 'hysteria2://dummy-pass@hy2.example.com:443?obfs=salamander';

      expect(
        () => parser.parse(uri),
        throwsA(
          const EngineException(
            EngineErrorCode.missingRequiredField,
            field: 'obfsPassword',
          ),
        ),
      );
    });

    test('rejects Hysteria2 URI containing pinSHA256 parameter', () {
      final parser = createParser();
      const uri =
          'hysteria2://dummy-pass@hy2.example.com:443'
          '?sni=hy2.example.com&pinSHA256=DUMMY_CERT_PIN_HASH_VALUE';

      expect(
        () => parser.parse(uri),
        throwsA(
          predicate<EngineException>(
            (e) =>
                e.code == EngineErrorCode.unsupportedFeature &&
                e.field == 'pinSHA256' &&
                !e.toString().contains('DUMMY_CERT_PIN_HASH_VALUE'),
          ),
        ),
      );
    });
  });

  group('UriParser - Limits, Errors & Privacy', () {
    test('rejects URI exceeding ParserLimits.maxUriLength', () {
      final parser = createParser();
      final oversized =
          'vless://00000000-0000-4000-8000-000000000001@example.com:443#'
          '${'a' * ParserLimits.maxUriLength}';

      expect(
        () => parser.parse(oversized),
        throwsA(
          const EngineException(EngineErrorCode.inputTooLarge, field: 'uri'),
        ),
      );
    });

    test('rejects unsupported protocol and never leaks raw URI data', () {
      final parser = createParser();
      const secretUri = 'wireguard://TOP_SECRET_KEY@private.example.invalid:51820';

      expect(
        () => parser.parse(secretUri),
        throwsA(
          predicate<EngineException>(
            (e) =>
                e.code == EngineErrorCode.unsupportedProtocol &&
                !e.toString().contains('TOP_SECRET_KEY') &&
                !e.toString().contains('private.example.invalid'),
          ),
        ),
      );
    });
  });

  group('areConnectionEquivalent', () {
    final t1 = DateTime.utc(2026, 12, 19, 10, 0, 0);
    final t2 = DateTime.utc(2026, 12, 19, 12, 0, 0);

    Profile baseProfile() {
      return Profile(
        id: 'id-1',
        name: 'Name A',
        protocol: VpnProtocol.vless,
        source: ProfileSource.uri,
        subscriptionId: 'sub-1',
        server: 'Node.Example.COM.',
        port: 443,
        uuid: '00000000-0000-4000-8000-000000000001',
        flow: 'xtls-rprx-vision',
        transport: TransportType.tcp,
        security: SecurityType.reality,
        sni: 'sni.example.com',
        alpn: const <String>['h2'],
        fingerprint: 'chrome',
        publicKey: 'DUMMY_PUB',
        shortId: '1234',
        spiderX: '/',
        allowInsecure: false,
        createdAt: t1,
        updatedAt: t1,
      );
    }

    test('returns true when only metadata or host case/trailing dot differ', () {
      final a = baseProfile();
      final b = a.copyWith(
        id: 'id-2',
        name: 'Completely Different Name',
        source: ProfileSource.subscription,
        subscriptionId: 'sub-2',
        server: 'node.example.com',
        createdAt: t2,
        updatedAt: t2,
      );

      expect(areConnectionEquivalent(a, b), isTrue);
    });

    test('returns false when any connection-affecting field differs', () {
      final a = baseProfile();

      expect(areConnectionEquivalent(a, a.copyWith(port: 8443)), isFalse);
      expect(areConnectionEquivalent(a, a.copyWith(sni: 'other.example.com')), isFalse);
      expect(areConnectionEquivalent(a, a.copyWith(alpn: const <String>['http/1.1'])), isFalse);
      expect(areConnectionEquivalent(a, a.copyWith(allowInsecure: true)), isFalse);
      expect(areConnectionEquivalent(a, a.copyWith(shortId: '9999')), isFalse);
      expect(areConnectionEquivalent(a, a.copyWith(flow: 'other-flow')), isFalse);
    });
  });
}