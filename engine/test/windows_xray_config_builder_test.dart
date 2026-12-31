import 'dart:async';
import 'dart:convert';

import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/parser/parser.dart';
import 'package:elaraby_engine/runtime/runtime.dart';
import 'package:test/test.dart';

void main() {
  final uriParser = UriParser();

  const vlessRealityUri =
      'vless://11111111-2222-3333-4444-555555555555@vless.example.com:443'
      '?security=reality&encryption=none&pbk=testpbk123&fp=random&spx=%2F'
      '&type=tcp&flow=xtls-rprx-vision&sni=vless.example.com&sid=01020304#NL-Reality';

  const trojanUri =
      'trojan://secretpass@trojan.example.com:443'
      '?security=tls&sni=trojan.example.com#DE-Trojan';

  const shadowsocksUri =
      'ss://YWVzLTI1Ni1nY206c2VjcmV0@ss.example.com:8388#SS-Node';

  const hysteria2Uri =
      'hysteria2://hy2pass@hy2.example.com:443/?sni=hy2.example.com#HY2-Node';

  group('WindowsXrayConfigBuilder', () {
    test('builds zero-logging System Proxy config with loopback SOCKS5 and HTTP inbounds', () {
      const builder = WindowsXrayConfigBuilder();
      final profile = uriParser.parse(vlessRealityUri);

      final config = builder.build(profile);

      // Zero-logging policy enforced.
      final log = config['log'] as Map<String, dynamic>;
      expect(log['loglevel'], 'none');
      expect(log['access'], 'none');
      expect(log['error'], 'none');
      expect(log['dnsLog'], isFalse);

      // Loopback SOCKS5 + HTTP inbounds with sniffing.
      final inbounds = config['inbounds'] as List<dynamic>;
      expect(inbounds, hasLength(2));

      final socks = inbounds[0] as Map<String, dynamic>;
      expect(socks['tag'], 'socks-in');
      expect(socks['listen'], '127.0.0.1');
      expect(socks['port'], WindowsXrayProxyOptions.defaultSocksPort);
      expect(socks['protocol'], 'socks');
      expect((socks['settings'] as Map<String, dynamic>)['udp'], isTrue);
      expect((socks['sniffing'] as Map<String, dynamic>)['enabled'], isTrue);

      final http = inbounds[1] as Map<String, dynamic>;
      expect(http['tag'], 'http-in');
      expect(http['listen'], '127.0.0.1');
      expect(http['port'], WindowsXrayProxyOptions.defaultHttpPort);
      expect(http['protocol'], 'http');
      expect((http['sniffing'] as Map<String, dynamic>)['enabled'], isTrue);

      // Outbounds: proxy + direct + block.
      final outbounds = config['outbounds'] as List<dynamic>;
      expect(
        outbounds.map((dynamic o) => (o as Map<String, dynamic>)['tag']),
        equals(<String>['proxy', 'direct', 'block']),
      );
      expect((outbounds.first as Map<String, dynamic>)['protocol'], 'vless');

      // Routing bypasses private CIDRs and localhost without external geoip/geosite files.
      final routing = config['routing'] as Map<String, dynamic>;
      expect(routing['domainStrategy'], 'IPIfNonMatch');
      final rules = routing['rules'] as List<dynamic>;
      expect(rules, hasLength(3));
      expect((rules[0] as Map<String, dynamic>)['outboundTag'], 'direct');
      expect((rules[1] as Map<String, dynamic>)['outboundTag'], 'direct');
      expect((rules[2] as Map<String, dynamic>)['outboundTag'], 'proxy');

      final rawJson = builder.buildJson(profile);
      expect(rawJson, isNot(contains('geoip:')));
      expect(rawJson, isNot(contains('geosite:')));
      expect(() => jsonDecode(rawJson), returnsNormally);
    });

    test('supports Trojan, Shadowsocks, and Hysteria2 profiles and pretty JSON', () {
      const builder = WindowsXrayConfigBuilder(
        options: WindowsXrayProxyOptions(
          listenAddress: '::1',
          socksPort: 20808,
          httpPort: 20809,
          bypassPrivateNetworks: false,
        ),
      );

      for (final entry in <String, String>{
        trojanUri: 'trojan',
        shadowsocksUri: 'shadowsocks',
        hysteria2Uri: 'hysteria',
      }.entries) {
        final profile = uriParser.parse(entry.key);
        final jsonText = builder.buildJson(profile, pretty: true);
        final decoded = jsonDecode(jsonText) as Map<String, dynamic>;

        final outbounds = decoded['outbounds'] as List<dynamic>;
        expect(
          (outbounds.first as Map<String, dynamic>)['protocol'],
          entry.value,
        );

        final inbounds = decoded['inbounds'] as List<dynamic>;
        expect((inbounds[0] as Map<String, dynamic>)['listen'], '::1');
        expect((inbounds[0] as Map<String, dynamic>)['port'], 20808);
        expect((inbounds[1] as Map<String, dynamic>)['port'], 20809);

        final rules =
            (decoded['routing'] as Map<String, dynamic>)['rules'] as List<dynamic>;
        expect(rules, hasLength(1));
        expect((rules.single as Map<String, dynamic>)['outboundTag'], 'proxy');
      }
    });

    test('rejects non-loopback listenAddress, invalid/duplicate ports, and duplicate tags', () {
      final profile = uriParser.parse(vlessRealityUri);

      expect(
        () => const WindowsXrayConfigBuilder(
          options: WindowsXrayProxyOptions(listenAddress: '0.0.0.0'),
        ).build(profile),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.invalidHost,
          ),
        ),
      );

      expect(
        () => const WindowsXrayConfigBuilder(
          options: WindowsXrayProxyOptions(socksPort: 0),
        ).build(profile),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.invalidPort,
          ),
        ),
      );

      expect(
        () => const WindowsXrayConfigBuilder(
          options: WindowsXrayProxyOptions(httpPort: 70000),
        ).build(profile),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.invalidPort,
          ),
        ),
      );

      expect(
        () => const WindowsXrayConfigBuilder(
          options: WindowsXrayProxyOptions(socksPort: 10808, httpPort: 10808),
        ).build(profile),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.invalidConfig,
          ),
        ),
      );

      expect(
        () => const WindowsXrayConfigBuilder(
          options: WindowsXrayProxyOptions(socksTag: 'proxy'),
        ).build(profile),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.invalidConfig,
          ),
        ),
      );

      expect(
        () => const WindowsXrayConfigBuilder(
          options: WindowsXrayProxyOptions(httpTag: '   '),
        ).build(profile),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.missingRequiredField,
          ),
        ),
      );
    });

    test('integrates cleanly with ConnectionController', () async {
      final runtime = _FakeWindowsRuntime();
      final controller = ConnectionController(
        runtime: runtime,
        configBuilder: const WindowsXrayConfigBuilder(),
      );
      addTearDown(() async {
        await controller.dispose();
        await runtime.dispose();
      });

      final profile = uriParser.parse(vlessRealityUri);
      await controller.connect(profile);

      expect(controller.currentState.status, EngineConnectionStatus.connected);
      expect(controller.currentState.activeProfileId, profile.id);
      expect(runtime.lastConfigJson, isNotNull);

      final decoded =
          jsonDecode(runtime.lastConfigJson!) as Map<String, dynamic>;
      final inbounds = decoded['inbounds'] as List<dynamic>;
      expect((inbounds[0] as Map<String, dynamic>)['protocol'], 'socks');
      expect((inbounds[1] as Map<String, dynamic>)['protocol'], 'http');
    });

    test('builds zero-logging Windows TUN config with Wintun inbound, DoH DNS, private bypass, and optional sockopt interface', () {
      const builder = WindowsXrayConfigBuilder(
        mode: WindowsConnectionMode.tun,
        tunOptions: WindowsXrayTunOptions(
          outboundInterfaceName: 'Wi-Fi',
        ),
      );
      final profile = uriParser.parse(vlessRealityUri);

      final config = builder.build(profile);

      // Zero-logging policy enforced.
      final log = config['log'] as Map<String, dynamic>;
      expect(log['loglevel'], 'none');
      expect(log['access'], 'none');
      expect(log['error'], 'none');
      expect(log['dnsLog'], isFalse);

      // Native TUN inbound.
      final inbounds = config['inbounds'] as List<dynamic>;
      expect(inbounds, hasLength(1));
      final tun = inbounds.single as Map<String, dynamic>;
      expect(tun['tag'], 'tun-in');
      expect(tun['protocol'], 'tun');
      final tunSettings = tun['settings'] as Map<String, dynamic>;
      expect(tunSettings['name'], WindowsXrayTunOptions.defaultInterfaceName);
      expect(tunSettings['mtu'], 1500);
      expect(
        tunSettings['gateway'],
        equals(<String>['172.19.0.1/30', 'fdfe:dcba:9876::1/126']),
      );
      expect(tunSettings['dns'], equals(<String>['1.1.1.1']));
      expect(
        tunSettings['autoSystemRoutingTable'],
        equals(<String>['0.0.0.0/0', '::/0']),
      );
      expect(tunSettings['autoOutboundsInterface'], 'auto');
      expect((tun['sniffing'] as Map<String, dynamic>)['enabled'], isTrue);

      // DoH DNS configuration.
      final dns = config['dns'] as Map<String, dynamic>;
      expect(dns['servers'], equals(<String>['https://1.1.1.1/dns-query']));
      expect(dns['queryStrategy'], 'UseIP');

      // Outbounds include proxy (with sockopt.interface), direct (with sockopt.interface), block, and dns-out.
      final outbounds = config['outbounds'] as List<dynamic>;
      expect(
        outbounds.map((dynamic o) => (o as Map<String, dynamic>)['tag']),
        equals(<String>['proxy', 'direct', 'block', 'dns-out']),
      );
      final proxy = outbounds[0] as Map<String, dynamic>;
      expect(
        ((proxy['streamSettings'] as Map<String, dynamic>)['sockopt']
            as Map<String, dynamic>)['interface'],
        'Wi-Fi',
      );
      final direct = outbounds[1] as Map<String, dynamic>;
      expect(
        ((direct['streamSettings'] as Map<String, dynamic>)['sockopt']
            as Map<String, dynamic>)['interface'],
        'Wi-Fi',
      );
      expect((outbounds[3] as Map<String, dynamic>)['protocol'], 'dns');

      // Routing: port 53 -> dns-out, localhost + private CIDRs -> direct, tcp/udp -> proxy.
      final rules =
          (config['routing'] as Map<String, dynamic>)['rules'] as List<dynamic>;
      expect(rules, hasLength(4));
      expect((rules[0] as Map<String, dynamic>)['outboundTag'], 'dns-out');
      expect((rules[1] as Map<String, dynamic>)['outboundTag'], 'direct');
      expect((rules[2] as Map<String, dynamic>)['outboundTag'], 'direct');
      expect((rules[3] as Map<String, dynamic>)['outboundTag'], 'proxy');

      final rawJson = builder.buildJson(profile);
      expect(rawJson, isNot(contains('geoip:')));
      expect(rawJson, isNot(contains('geosite:')));
      expect(() => jsonDecode(rawJson), returnsNormally);
    });

    test('rejects invalid WindowsXrayTunOptions (MTU, non-HTTPS DNS, empty/duplicate tags)', () {
      final profile = uriParser.parse(vlessRealityUri);

      expect(
        () => const WindowsXrayConfigBuilder(
          mode: WindowsConnectionMode.tun,
          tunOptions: WindowsXrayTunOptions(mtu: 500),
        ).build(profile),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.invalidConfig,
          ),
        ),
      );

      expect(
        () => const WindowsXrayConfigBuilder(
          mode: WindowsConnectionMode.tun,
          tunOptions: WindowsXrayTunOptions(
            remoteDnsServer: 'http://1.1.1.1/dns-query',
          ),
        ).build(profile),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.invalidConfig,
          ),
        ),
      );

      expect(
        () => const WindowsXrayConfigBuilder(
          mode: WindowsConnectionMode.tun,
          tunOptions: WindowsXrayTunOptions(interfaceName: '   '),
        ).build(profile),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.missingRequiredField,
          ),
        ),
      );

      expect(
        () => const WindowsXrayConfigBuilder(
          mode: WindowsConnectionMode.tun,
          tunOptions: WindowsXrayTunOptions(dnsOutboundTag: 'proxy'),
        ).build(profile),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.invalidConfig,
          ),
        ),
      );
    });
  });
}

class _FakeWindowsRuntime implements VpnRuntime {
  final StreamController<EngineConnectionState> _controller =
      StreamController<EngineConnectionState>.broadcast();
  EngineConnectionState _state = EngineConnectionState.disconnected();
  String? lastConfigJson;

  @override
  EngineConnectionState get currentState => _state;

  @override
  Stream<EngineConnectionState> get stateStream => _controller.stream;

  @override
  Future<void> start({
    required String profileId,
    required String configJson,
  }) async {
    lastConfigJson = configJson;
    _emit(EngineConnectionState.connecting(profileId));
    _emit(
      EngineConnectionState.connected(
        profileId,
        connectedAt: DateTime.utc(2026, 12, 31, 0, 0, 0),
      ),
    );
  }

  @override
  Future<void> stop() async {
    _emit(EngineConnectionState.disconnecting(_state.activeProfileId));
    _emit(EngineConnectionState.disconnected());
  }

  @override
  Future<void> dispose() async {
    await _controller.close();
  }

  void _emit(EngineConnectionState next) {
    _state = next;
    if (!_controller.isClosed) {
      _controller.add(next);
    }
  }
}
