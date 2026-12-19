import 'package:elaraby_engine/models/models.dart';
import 'package:test/test.dart';

void main() {
  group('VpnProtocol & Enums', () {
    test('parses supported protocols and aliases', () {
      expect(VpnProtocol.tryParse('vless'), VpnProtocol.vless);
      expect(VpnProtocol.tryParse('VMESS'), VpnProtocol.vmess);
      expect(VpnProtocol.tryParse('trojan'), VpnProtocol.trojan);
      expect(VpnProtocol.tryParse('ss'), VpnProtocol.shadowsocks);
      expect(VpnProtocol.tryParse('shadowsocks'), VpnProtocol.shadowsocks);
      expect(VpnProtocol.tryParse('hy2'), VpnProtocol.hysteria2);
      expect(VpnProtocol.tryParse('hysteria2'), VpnProtocol.hysteria2);
      expect(VpnProtocol.tryParse('unknown'), isNull);
    });

    test('parses transport, security, and profile source', () {
      expect(TransportType.tryParse('ws'), TransportType.ws);
      expect(TransportType.tryParse('grpc'), TransportType.grpc);
      expect(SecurityType.tryParse('reality'), SecurityType.reality);
      expect(ProfileSource.tryParse('qr'), ProfileSource.qr);
      expect(ProfileSource.tryParse('subscription'), ProfileSource.subscription);
    });
  });

  group('Profile model', () {
    final now = DateTime.utc(2026, 12, 19, 12, 0, 0);

    Profile createSampleProfile() {
      return Profile(
        id: 'prof-001',
        name: 'My Private Node',
        protocol: VpnProtocol.vless,
        source: ProfileSource.uri,
        subscriptionId: 'sub-001',
        server: 'secret.example.com',
        port: 443,
        uuid: '11111111-2222-3333-4444-555555555555',
        password: 'super-secret-password',
        flow: 'xtls-rprx-vision',
        transport: TransportType.tcp,
        security: SecurityType.reality,
        sni: 'sni.example.com',
        alpn: const <String>['h2', 'http/1.1'],
        fingerprint: 'chrome',
        publicKey: 'REALITY_PUBLIC_KEY_XYZ',
        shortId: 'abcd1234',
        spiderX: '/',
        allowInsecure: false,
        obfsPassword: 'obfs-secret-value',
        createdAt: now,
        updatedAt: now,
      );
    }

    test('round-trips through JSON with full equality', () {
      final original = createSampleProfile();
      final decoded = Profile.fromJson(original.toJson());
      expect(decoded, equals(original));
      expect(decoded.hashCode, equals(original.hashCode));
    });

    test('copyWith updates selected fields cleanly', () {
      final original = createSampleProfile();
      final updated = original.copyWith(port: 8443, security: SecurityType.tls);
      expect(updated.port, 8443);
      expect(updated.security, SecurityType.tls);
      expect(updated.id, original.id);
    });

    test('throws EngineException with error code only on invalid port', () {
      final json = createSampleProfile().toJson()..['port'] = 70000;
      expect(
        () => Profile.fromJson(json),
        throwsA(
          predicate<EngineException>(
            (e) =>
                e.code == EngineErrorCode.invalidPort &&
                e.field == 'port' &&
                !e.toString().contains('70000'),
          ),
        ),
      );
    });

    test('redacts all sensitive profile data in toString()', () {
      final profile = createSampleProfile();
      final output = profile.toString();

      expect(output, contains('prof-001'));
      expect(output, contains('vless'));
      expect(output, contains('[REDACTED]'));

      // Sensitive fields must NEVER appear in debug/log output
      expect(output, isNot(contains('My Private Node')));
      expect(output, isNot(contains('secret.example.com')));
      expect(output, isNot(contains('443')));
      expect(output, isNot(contains('11111111-2222-3333-4444-555555555555')));
      expect(output, isNot(contains('super-secret-password')));
      expect(output, isNot(contains('sni.example.com')));
      expect(output, isNot(contains('REALITY_PUBLIC_KEY_XYZ')));
      expect(output, isNot(contains('abcd1234')));
      expect(output, isNot(contains('obfs-secret-value')));
    });
  });

  group('Subscription model', () {
    final now = DateTime.utc(2026, 12, 19, 12, 0, 0);

    test('round-trips through JSON and redacts sensitive fields in toString()', () {
      final sub = Subscription(
        id: 'sub-001',
        name: 'Private Provider',
        url: 'https://private-provider.example.com/sub?token=TOP_SECRET_TOKEN',
        profileIds: const <String>['prof-001', 'prof-002'],
        createdAt: now,
        lastUpdatedAt: now,
      );

      final decoded = Subscription.fromJson(sub.toJson());
      expect(decoded, equals(sub));

      final output = sub.toString();
      expect(output, contains('sub-001'));
      expect(output, contains('profileCount: 2'));
      expect(output, contains('[REDACTED]'));

      // Subscription URL, token, and name must NEVER appear
      expect(output, isNot(contains('Private Provider')));
      expect(output, isNot(contains('private-provider.example.com')));
      expect(output, isNot(contains('TOP_SECRET_TOKEN')));
    });
  });

  group('EngineConnectionState & EngineException', () {
    test('constructs real connection states cleanly', () {
      final disconnected = EngineConnectionState.disconnected();
      expect(disconnected.status, EngineConnectionStatus.disconnected);
      expect(disconnected.activeProfileId, isNull);

      final connected = EngineConnectionState.connected('prof-001');
      expect(connected.status, EngineConnectionStatus.connected);
      expect(connected.activeProfileId, 'prof-001');

      final failed = EngineConnectionState.error(
        EngineErrorCode.runtimeStartFailed,
        activeProfileId: 'prof-001',
      );
      expect(failed.status, EngineConnectionStatus.error);
      expect(failed.errorCode, EngineErrorCode.runtimeStartFailed);
    });

    test('EngineException formats only code and optional field name', () {
      const err = EngineException(
        EngineErrorCode.missingRequiredField,
        field: 'server',
      );
      expect(
        err.toString(),
        'EngineException(code: missingRequiredField, field: server)',
      );
    });
  });
}