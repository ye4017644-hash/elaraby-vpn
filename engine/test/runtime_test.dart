import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:elaraby_engine/config_generator/config_generator.dart';
import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/runtime/runtime.dart';
import 'package:elaraby_engine/storage/storage.dart';
import 'package:test/test.dart';

/// Test-only in-memory fake runtime simulating Android VpnService + libbox.
class _FakeVpnRuntime implements VpnRuntime {
  _FakeVpnRuntime({
    this.startError,
    this.stopError,
    this.emitConnectedOnStart = true,
    this.startDelay = Duration.zero,
  });

  final Object? startError;
  final Object? stopError;
  final bool emitConnectedOnStart;
  final Duration startDelay;

  final StreamController<EngineConnectionState> _controller =
      StreamController<EngineConnectionState>.broadcast();

  EngineConnectionState _state = EngineConnectionState.disconnected();
  final List<String> startedProfileIds = <String>[];
  final List<String> startedConfigs = <String>[];
  int stopCallCount = 0;

  @override
  EngineConnectionState get currentState => _state;

  @override
  Stream<EngineConnectionState> get stateStream => _controller.stream;

  void _emit(EngineConnectionState next) {
    _state = next;
    _controller.add(next);
  }

  @override
  Future<void> start({
    required String profileId,
    required String configJson,
  }) async {
    _emit(EngineConnectionState.connecting(profileId));
    if (startDelay > Duration.zero) {
      await Future<void>.delayed(startDelay);
    }

    if (startError != null) {
      throw startError!;
    }

    startedProfileIds.add(profileId);
    startedConfigs.add(configJson);

    if (emitConnectedOnStart) {
      _emit(EngineConnectionState.connected(profileId));
    }
  }

  @override
  Future<void> stop() async {
    stopCallCount++;
    _emit(EngineConnectionState.disconnecting(_state.activeProfileId));
    if (stopError != null) {
      throw stopError!;
    }
    _emit(EngineConnectionState.disconnected());
  }

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

/// Test-only in-memory key wrapper for vault integration test.
class _InMemoryKeyWrapper implements StorageKeyWrapper {
  _InMemoryKeyWrapper(List<int> masterKeyBytes)
      : _masterKey = SecretKey(List<int>.unmodifiable(masterKeyBytes));

  final SecretKey _masterKey;
  final AesGcm _aesGcm = AesGcm.with256bits();
  final Random _random = Random.secure();

  @override
  Future<Uint8List> wrapKey(Uint8List rawKey) async {
    validateStorageKeyLength(rawKey);
    final nonce = List<int>.generate(12, (_) => _random.nextInt(256));
    final box = await _aesGcm.encrypt(
      rawKey,
      secretKey: _masterKey,
      nonce: nonce,
    );
    return Uint8List.fromList(box.concatenation());
  }

  @override
  Future<Uint8List> unwrapKey(Uint8List wrappedKey) async {
    final box = SecretBox.fromConcatenation(
      wrappedKey,
      nonceLength: 12,
      macLength: 16,
    );
    final raw = await _aesGcm.decrypt(box, secretKey: _masterKey);
    return Uint8List.fromList(raw);
  }
}

void main() {
  final fixedTime = DateTime.utc(2026, 12, 20, 12, 0, 0);

  Profile dummyProfile({
    String id = 'prof-1',
    String server = '198.51.100.10',
    int port = 443,
    String? uuid = '00000000-0000-4000-8000-000000000001',
  }) {
    return Profile(
      id: id,
      name: 'Dummy Android Node',
      protocol: VpnProtocol.vless,
      server: server,
      port: port,
      uuid: uuid,
      transport: TransportType.tcp,
      security: SecurityType.tls,
      sni: 'node.example.com',
      createdAt: fixedTime,
      updatedAt: fixedTime,
    );
  }

  group('AndroidSingboxConfigBuilder (sing-box 1.14.10)', () {
    const builder = AndroidSingboxConfigBuilder();
    const validator = SingboxConfigValidator();

    test('generates valid Android TUN config with IPv4, IPv6, and mandatory log.disabled = true', () {
      final config = builder.build(dummyProfile());

      expect(config['log'], equals(<String, dynamic>{'disabled': true}));

      final inbounds = config['inbounds'] as List<Map<String, dynamic>>;
      expect(inbounds.length, 1);
      expect(inbounds.first['type'], 'tun');
      expect(inbounds.first['tag'], 'tun-in');
      expect(
        inbounds.first['address'],
        equals(<String>['172.19.0.1/30', 'fdfe:dcba:9876::1/126']),
      );
      expect(inbounds.first['auto_route'], isTrue);
      expect(inbounds.first['strict_route'], isTrue);
      expect(inbounds.first['mtu'], 9000);
    });

    test('routes all traffic and DNS exclusively through proxy for IP-based servers without bootstrap-dns', () {
      for (final ipServer in <String>['198.51.100.10', '2001:db8::10']) {
        final config = builder.build(dummyProfile(server: ipServer));

        final outbounds = config['outbounds'] as List<Map<String, dynamic>>;
        expect(outbounds.length, 1);
        expect(outbounds.first['tag'], 'proxy');
        expect(outbounds.first.containsKey('domain_resolver'), isFalse);
        expect(outbounds.any((o) => o['type'] == 'direct'), isFalse);

        final dns = config['dns'] as Map<String, dynamic>;
        expect(dns['final'], 'remote-dns');
        expect(dns.containsKey('independent_cache'), isFalse);
        final dnsServers = dns['servers'] as List<Map<String, dynamic>>;
        expect(dnsServers.length, 1);
        expect(dnsServers.first.containsKey('address'), isFalse);
        expect(
          dnsServers.first,
          equals(<String, dynamic>{
            'type': 'https',
            'tag': 'remote-dns',
            'server': '1.1.1.1',
            'server_port': 443,
            'path': '/dns-query',
            'detour': 'proxy',
          }),
        );

        final route = config['route'] as Map<String, dynamic>;
        expect(route['final'], 'proxy');
        expect(route['auto_detect_interface'], isTrue);
        expect(route.containsKey('default_domain_resolver'), isFalse);
        final rules = route['rules'] as List<Map<String, dynamic>>;
        expect(
          rules,
          equals(<Map<String, dynamic>>[
            <String, dynamic>{'action': 'sniff'},
            <String, dynamic>{'protocol': 'dns', 'action': 'hijack-dns'},
          ]),
        );
      }
    });

    test('attaches encrypted bootstrap-dns strictly to proxy outbound domain_resolver for domain-based servers', () {
      final config = builder.build(dummyProfile(server: 'vpn.example.com'));

      final outbounds = config['outbounds'] as List<Map<String, dynamic>>;
      expect(outbounds.length, 1);
      expect(outbounds.first['tag'], 'proxy');
      expect(outbounds.first['domain_resolver'], 'bootstrap-dns');

      final dns = config['dns'] as Map<String, dynamic>;
      expect(dns['final'], 'remote-dns');
      final dnsServers = dns['servers'] as List<Map<String, dynamic>>;
      expect(dnsServers.length, 2);
      expect(
        dnsServers[0],
        equals(<String, dynamic>{
          'type': 'https',
          'tag': 'remote-dns',
          'server': '1.1.1.1',
          'server_port': 443,
          'path': '/dns-query',
          'detour': 'proxy',
        }),
      );
      expect(
        dnsServers[1],
        equals(<String, dynamic>{
          'type': 'https',
          'tag': 'bootstrap-dns',
          'server': '1.1.1.1',
          'server_port': 443,
          'path': '/dns-query',
        }),
      );
      expect(dnsServers[1].containsKey('detour'), isFalse);

      final route = config['route'] as Map<String, dynamic>;
      expect(route.containsKey('default_domain_resolver'), isFalse);
      expect(() => validator.validate(config), returnsNormally);
    });

    test('rejects domain-based bootstrapDnsAddress to prevent recursive bootstrap loops', () {
      const badBootstrapBuilder = AndroidSingboxConfigBuilder(
        options: AndroidTunOptions(
          bootstrapDnsAddress: 'https://dns.google/dns-query',
        ),
      );

      expect(
        () => badBootstrapBuilder.build(dummyProfile(server: 'vpn.example.com')),
        throwsA(
          const EngineException(EngineErrorCode.invalidConfig, field: 'dns'),
        ),
      );
    });

    test('supports DoT (tls://), custom ports/paths, and bracketed IPv6 DNS hosts', () {
      const tlsBuilder = AndroidSingboxConfigBuilder(
        options: AndroidTunOptions(remoteDnsAddress: 'tls://1.1.1.1'),
      );
      final tlsServers =
          (tlsBuilder.build(dummyProfile())['dns'] as Map<String, dynamic>)['servers']
              as List<Map<String, dynamic>>;
      expect(
        tlsServers.first,
        equals(<String, dynamic>{
          'type': 'tls',
          'tag': 'remote-dns',
          'server': '1.1.1.1',
          'server_port': 853,
          'detour': 'proxy',
        }),
      );

      const customHttpsBuilder = AndroidSingboxConfigBuilder(
        options: AndroidTunOptions(
          remoteDnsAddress: 'https://198.51.100.53:8443/custom-dns',
        ),
      );
      final customHttpsServers =
          (customHttpsBuilder.build(dummyProfile())['dns']
              as Map<String, dynamic>)['servers'] as List<Map<String, dynamic>>;
      expect(
        customHttpsServers.first,
        equals(<String, dynamic>{
          'type': 'https',
          'tag': 'remote-dns',
          'server': '198.51.100.53',
          'server_port': 8443,
          'path': '/custom-dns',
          'detour': 'proxy',
        }),
      );

      const ipv6HttpsBuilder = AndroidSingboxConfigBuilder(
        options: AndroidTunOptions(
          remoteDnsAddress: 'https://[2606:4700:4700::1111]/dns-query',
        ),
      );
      final ipv6HttpsServers =
          (ipv6HttpsBuilder.build(dummyProfile())['dns']
              as Map<String, dynamic>)['servers'] as List<Map<String, dynamic>>;
      expect(
        ipv6HttpsServers.first,
        equals(<String, dynamic>{
          'type': 'https',
          'tag': 'remote-dns',
          'server': '2606:4700:4700::1111',
          'server_port': 443,
          'path': '/dns-query',
          'detour': 'proxy',
        }),
      );

      const ipv6TlsBuilder = AndroidSingboxConfigBuilder(
        options: AndroidTunOptions(
          remoteDnsAddress: 'tls://[2606:4700:4700::1111]:8853',
        ),
      );
      final ipv6TlsServers =
          (ipv6TlsBuilder.build(dummyProfile())['dns']
              as Map<String, dynamic>)['servers'] as List<Map<String, dynamic>>;
      expect(
        ipv6TlsServers.first,
        equals(<String, dynamic>{
          'type': 'tls',
          'tag': 'remote-dns',
          'server': '2606:4700:4700::1111',
          'server_port': 8853,
          'detour': 'proxy',
        }),
      );
    });

    test('validates generated JSON string with SingboxConfigValidator', () {
      final jsonText = builder.buildJson(dummyProfile(), pretty: true);
      expect(() => validator.validateJsonString(jsonText), returnsNormally);

      final decoded = jsonDecode(jsonText) as Map<String, dynamic>;
      expect((decoded['log'] as Map<String, dynamic>)['disabled'], isTrue);
    });

    test('rejects invalid profile with standardized EngineException and zero sensitive leakage', () {
      final brokenProfile = dummyProfile(
        server: 'secret.example.invalid',
        uuid: null,
      );

      expect(
        () => builder.buildJson(brokenProfile),
        throwsA(
          predicate<EngineException>(
            (e) =>
                e.code == EngineErrorCode.missingRequiredField &&
                e.field == 'uuid' &&
                !e.toString().contains('secret.example.invalid'),
          ),
        ),
      );
    });

    test('rejects invalid AndroidTunOptions (e.g. out-of-range MTU)', () {
      const badBuilder = AndroidSingboxConfigBuilder(
        options: AndroidTunOptions(mtu: 500),
      );

      expect(
        () => badBuilder.build(dummyProfile()),
        throwsA(
          const EngineException(EngineErrorCode.invalidConfig, field: 'mtu'),
        ),
      );
    });

    test('rejects invalid remoteDnsAddress including userinfo, query, fragment, bad ports, tls path, and unbracketed IPv6', () {
      const invalidAddresses = <String>[
        '',
        '1.1.1.1',
        'udp://1.1.1.1',
        'http://1.1.1.1/dns-query',
        'https://',
        'https:///dns-query',
        'https://user:pass@1.1.1.1/dns-query',
        'https://@1.1.1.1/dns-query',
        'https://1.1.1.1/dns-query?dns=test',
        'https://1.1.1.1/dns-query?',
        'https://1.1.1.1/dns-query#frag',
        'https://1.1.1.1/dns-query#',
        'tls://1.1.1.1/dns-query',
        'tls://1.1.1.1/',
        'https://1.1.1.1:0/dns-query',
        'https://1.1.1.1:65536/dns-query',
        'https://1.1.1.1:99999/dns-query',
        'https://1.1.1.1:abc/dns-query',
        'https://1.1.1.1:/dns-query',
        'tls://2606:4700:4700::1111',
        'https://[not-an-ipv6]/dns-query',
      ];

      for (final invalidDns in invalidAddresses) {
        final badBuilder = AndroidSingboxConfigBuilder(
          options: AndroidTunOptions(remoteDnsAddress: invalidDns),
        );
        expect(
          () => badBuilder.build(dummyProfile()),
          throwsA(
            const EngineException(EngineErrorCode.invalidConfig, field: 'dns'),
          ),
          reason: 'Expected invalidDns "$invalidDns" to be rejected',
        );
      }
    });
  });

  group('ConnectionController', () {
    test('reflects real runtime state transitions: connecting -> connected -> disconnecting -> disconnected', () async {
      final runtime = _FakeVpnRuntime();
      final controller = ConnectionController(
        runtime: runtime,
        configBuilder: const AndroidSingboxConfigBuilder(),
        clock: () => fixedTime,
      );

      final observedStatuses = <EngineConnectionStatus>[];
      final sub =
          controller.stateStream.listen((s) => observedStatuses.add(s.status));

      expect(controller.currentState.status, EngineConnectionStatus.disconnected);

      await controller.connect(dummyProfile(id: 'p-1'));
      expect(controller.currentState.status, EngineConnectionStatus.connected);
      expect(controller.currentState.activeProfileId, 'p-1');
      expect(runtime.startedConfigs.length, 1);

      await controller.disconnect();
      expect(controller.currentState.status, EngineConnectionStatus.disconnected);
      expect(controller.currentState.activeProfileId, isNull);

      expect(
        observedStatuses,
        equals(<EngineConnectionStatus>[
          EngineConnectionStatus.connecting,
          EngineConnectionStatus.connected,
          EngineConnectionStatus.disconnecting,
          EngineConnectionStatus.disconnected,
        ]),
      );

      await sub.cancel();
      await controller.dispose();
      await runtime.dispose();
    });

    test('connects active profile directly from EncryptedVaultRepository', () async {
      final tempDir = await Directory.systemTemp.createTemp('elaraby_rt_4a_');
      try {
        final repo = EncryptedVaultRepository(
          vaultStore:
              AtomicFileStore('${tempDir.path}${Platform.pathSeparator}vault.enc'),
          keyManager: StorageKeyManager(
            wrappedKeyStore: AtomicFileStore(
              '${tempDir.path}${Platform.pathSeparator}vault.key',
            ),
            keyWrapper: _InMemoryKeyWrapper(List<int>.filled(32, 0x77)),
          ),
        );

        await repo.upsertProfile(dummyProfile(id: 'vault-active-1'));
        await repo.setActiveProfile('vault-active-1');

        final runtime = _FakeVpnRuntime();
        final controller = ConnectionController(
          runtime: runtime,
          configBuilder: const AndroidSingboxConfigBuilder(),
          clock: () => fixedTime,
        );

        await controller.connectActiveFromVault(repo);

        expect(controller.currentState.status, EngineConnectionStatus.connected);
        expect(controller.currentState.activeProfileId, 'vault-active-1');
        expect(runtime.startedProfileIds, equals(<String>['vault-active-1']));

        await controller.dispose();
        await runtime.dispose();
      } finally {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });

    test('throws missingRequiredField and emits error state when vault has no active profile', () async {
      final tempDir = await Directory.systemTemp.createTemp('elaraby_rt_empty_');
      try {
        final repo = EncryptedVaultRepository(
          vaultStore:
              AtomicFileStore('${tempDir.path}${Platform.pathSeparator}vault.enc'),
          keyManager: StorageKeyManager(
            wrappedKeyStore: AtomicFileStore(
              '${tempDir.path}${Platform.pathSeparator}vault.key',
            ),
            keyWrapper: _InMemoryKeyWrapper(List<int>.filled(32, 0x78)),
          ),
        );

        final runtime = _FakeVpnRuntime();
        final controller = ConnectionController(
          runtime: runtime,
          configBuilder: const AndroidSingboxConfigBuilder(),
          clock: () => fixedTime,
        );

        await expectLater(
          controller.connectActiveFromVault(repo),
          throwsA(
            const EngineException(
              EngineErrorCode.missingRequiredField,
              field: 'activeProfileId',
            ),
          ),
        );

        expect(controller.currentState.status, EngineConnectionStatus.error);
        expect(
          controller.currentState.errorCode,
          EngineErrorCode.missingRequiredField,
        );
        expect(runtime.startedProfileIds, isEmpty);

        await controller.dispose();
        await runtime.dispose();
      } finally {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });

    test('switches profiles cleanly by stopping current connection before starting new profile', () async {
      final runtime = _FakeVpnRuntime();
      final controller = ConnectionController(
        runtime: runtime,
        configBuilder: const AndroidSingboxConfigBuilder(),
        clock: () => fixedTime,
      );

      await controller.connect(dummyProfile(id: 'p-1', server: '198.51.100.11'));
      await controller.connect(dummyProfile(id: 'p-2', server: '198.51.100.12'));

      expect(runtime.stopCallCount, 1);
      expect(runtime.startedProfileIds, equals(<String>['p-1', 'p-2']));
      expect(controller.currentState.status, EngineConnectionStatus.connected);
      expect(controller.currentState.activeProfileId, 'p-2');

      await controller.dispose();
      await runtime.dispose();
    });

    test('emits runtimeStartFailed without leaking secrets when runtime fails to start', () async {
      final runtime = _FakeVpnRuntime(
        startError: Exception('Raw native error with secret.example.invalid'),
      );
      final controller = ConnectionController(
        runtime: runtime,
        configBuilder: const AndroidSingboxConfigBuilder(),
        clock: () => fixedTime,
      );

      await expectLater(
        controller.connect(dummyProfile(id: 'p-fail')),
        throwsA(
          predicate<EngineException>(
            (e) =>
                e.code == EngineErrorCode.runtimeStartFailed &&
                e.field == 'runtime' &&
                !e.toString().contains('secret.example.invalid'),
          ),
        ),
      );

      expect(controller.currentState.status, EngineConnectionStatus.error);
      expect(
        controller.currentState.errorCode,
        EngineErrorCode.runtimeStartFailed,
      );
      expect(controller.currentState.activeProfileId, 'p-fail');

      await controller.dispose();
      await runtime.dispose();
    });

    test('emits runtimeStopFailed when runtime fails to stop', () async {
      final runtime = _FakeVpnRuntime(
        stopError: Exception('Raw stop failure'),
      );
      final controller = ConnectionController(
        runtime: runtime,
        configBuilder: const AndroidSingboxConfigBuilder(),
        clock: () => fixedTime,
      );

      await controller.connect(dummyProfile(id: 'p-stop-fail'));

      await expectLater(
        controller.disconnect(),
        throwsA(
          const EngineException(
            EngineErrorCode.runtimeStopFailed,
            field: 'runtime',
          ),
        ),
      );

      expect(controller.currentState.status, EngineConnectionStatus.error);
      expect(
        controller.currentState.errorCode,
        EngineErrorCode.runtimeStopFailed,
      );

      await controller.dispose();
      await runtime.dispose();
    });

    test('does not fabricate connected state if runtime stays connecting', () async {
      final runtime = _FakeVpnRuntime(emitConnectedOnStart: false);
      final controller = ConnectionController(
        runtime: runtime,
        configBuilder: const AndroidSingboxConfigBuilder(),
        clock: () => fixedTime,
      );

      await controller.connect(dummyProfile(id: 'p-pending'));

      // Controller must faithfully mirror runtime state and never fake `connected`.
      expect(controller.currentState.status, EngineConnectionStatus.connecting);
      expect(controller.currentState.activeProfileId, 'p-pending');

      await controller.dispose();
      await runtime.dispose();
    });

    test('serializes concurrent connect and disconnect calls without state corruption', () async {
      final runtime = _FakeVpnRuntime(
        startDelay: const Duration(milliseconds: 20),
      );
      final controller = ConnectionController(
        runtime: runtime,
        configBuilder: const AndroidSingboxConfigBuilder(),
        clock: () => fixedTime,
      );

      await Future.wait<void>(<Future<void>>[
        controller.connect(dummyProfile(id: 'p-race')),
        controller.disconnect(),
      ]);

      expect(controller.currentState.status, EngineConnectionStatus.disconnected);
      expect(runtime.startedProfileIds, equals(<String>['p-race']));
      expect(runtime.stopCallCount, 1);

      await controller.dispose();
      await runtime.dispose();
    });
  });
}