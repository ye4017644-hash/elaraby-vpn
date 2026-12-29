
import 'dart:io';

import 'package:elaraby_app/core/server_latency_tester.dart';
import 'package:elaraby_engine/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final fixedTime = DateTime.utc(2026, 12, 28, 12, 0, 0);

  Profile makeProfile({
    required String id,
    VpnProtocol protocol = VpnProtocol.vless,
    String server = 'node.example.com',
    int port = 443,
  }) {
    return Profile(
      id: id,
      name: 'Node $id',
      protocol: protocol,
      server: server,
      port: port,
      source: ProfileSource.uri,
      createdAt: fixedTime,
      updatedAt: fixedTime,
    );
  }

  group('ServerLatencyTester - Single Profile', () {
    test(
      'returns reachable with positive latencyMs when TCP connect succeeds',
      () async {
        String? capturedHost;
        int? capturedPort;
        Duration? capturedTimeout;

        final tester = ServerLatencyTester(
          timeout: const Duration(seconds: 2),
          connector: (String host, int port, Duration timeout) async {
            capturedHost = host;
            capturedPort = port;
            capturedTimeout = timeout;
            await Future<void>.delayed(const Duration(milliseconds: 10));
          },
        );

        final result = await tester.testProfile(
          makeProfile(id: 'p1', server: 'vless.example.com', port: 8443),
        );

        expect(capturedHost, 'vless.example.com');
        expect(capturedPort, 8443);
        expect(capturedTimeout, const Duration(seconds: 2));
        expect(result.status, ServerLatencyStatus.reachable);
        expect(result.isReachable, isTrue);
        expect(result.latencyMs, isNotNull);
        expect(result.latencyMs!, greaterThanOrEqualTo(1));
      },
    );

    test('returns unreachable when TCP connector throws', () async {
      final tester = ServerLatencyTester(
        connector: (String host, int port, Duration timeout) async {
          throw const SocketException('Connection refused');
        },
      );

      final result = await tester.testProfile(makeProfile(id: 'p_err'));

      expect(result.status, ServerLatencyStatus.unreachable);
      expect(result.isReachable, isFalse);
      expect(result.latencyMs, isNull);
    });

    test('returns unreachable when TCP connector exceeds timeout', () async {
      final tester = ServerLatencyTester(
        timeout: const Duration(milliseconds: 40),
        connector: (String host, int port, Duration timeout) async {
          await Future<void>.delayed(const Duration(milliseconds: 250));
        },
      );

      final result = await tester.testProfile(makeProfile(id: 'p_timeout'));

      expect(result.status, ServerLatencyStatus.unreachable);
      expect(result.isReachable, isFalse);
      expect(result.latencyMs, isNull);
    });

    test(
      'returns unreachable without calling connector for invalid host or port',
      () async {
        var connectCalls = 0;
        final tester = ServerLatencyTester(
          connector: (String host, int port, Duration timeout) async {
            connectCalls++;
          },
        );

        final emptyHostResult = await tester.testProfile(
          makeProfile(id: 'p_bad_host', server: '   ', port: 443),
        );
        final badPortLow = await tester.testProfile(
          makeProfile(
            id: 'p_bad_port_low',
            server: 'node.example.com',
            port: 0,
          ),
        );
        final badPortHigh = await tester.testProfile(
          makeProfile(
            id: 'p_bad_port_high',
            server: 'node.example.com',
            port: 70000,
          ),
        );

        expect(emptyHostResult.status, ServerLatencyStatus.unreachable);
        expect(badPortLow.status, ServerLatencyStatus.unreachable);
        expect(badPortHigh.status, ServerLatencyStatus.unreachable);
        expect(connectCalls, 0);
      },
    );

    test(
      'returns notApplicable for Hysteria2 without opening a TCP socket',
      () async {
        var connectCalls = 0;
        final tester = ServerLatencyTester(
          connector: (String host, int port, Duration timeout) async {
            connectCalls++;
          },
        );

        final hy2 = makeProfile(
          id: 'p_hy2',
          protocol: VpnProtocol.hysteria2,
          server: 'hy2.example.com',
          port: 443,
        );

        expect(ServerLatencyTester.supportsTcpProbe(hy2), isFalse);

        final result = await tester.testProfile(hy2);

        expect(result.status, ServerLatencyStatus.notApplicable);
        expect(result.isReachable, isFalse);
        expect(result.latencyMs, isNull);
        expect(connectCalls, 0);
      },
    );
  });

  group('ServerLatencyTester - Batch Concurrency & Cancellation', () {
    test('returns empty map for empty profile list', () async {
      const tester = ServerLatencyTester();
      final results = await tester.testAll(const <Profile>[]);
      expect(results, isEmpty);
    });

    test(
      'enforces maxConcurrency and reports each profile via onResult',
      () async {
        var activeWorkers = 0;
        var peakConcurrency = 0;

        final tester = ServerLatencyTester(
          maxConcurrency: 3,
          connector: (String host, int port, Duration timeout) async {
            activeWorkers++;
            if (activeWorkers > peakConcurrency) {
              peakConcurrency = activeWorkers;
            }
            await Future<void>.delayed(const Duration(milliseconds: 25));
            activeWorkers--;
            if (host == 'fail.example.com') {
              throw const SocketException('unreachable');
            }
          },
        );

        final profiles = <Profile>[
          makeProfile(id: 'p1', server: 'ok1.example.com'),
          makeProfile(id: 'p2', server: 'fail.example.com'),
          makeProfile(
            id: 'p3',
            protocol: VpnProtocol.hysteria2,
            server: 'hy2.example.com',
          ),
          makeProfile(id: 'p4', server: 'ok4.example.com'),
          makeProfile(id: 'p5', server: 'ok5.example.com'),
          makeProfile(id: 'p6', server: 'ok6.example.com'),
          makeProfile(id: 'p7', server: 'ok7.example.com'),
        ];

        final streamedResults = <String, ServerLatencyResult>{};
        final results = await tester.testAll(
          profiles,
          onResult: (String profileId, ServerLatencyResult result) {
            streamedResults[profileId] = result;
          },
        );

        expect(peakConcurrency, lessThanOrEqualTo(3));
        expect(results, hasLength(profiles.length));
        expect(streamedResults, equals(results));

        expect(results['p1']?.status, ServerLatencyStatus.reachable);
        expect(results['p2']?.status, ServerLatencyStatus.unreachable);
        expect(results['p3']?.status, ServerLatencyStatus.notApplicable);
        expect(results['p4']?.status, ServerLatencyStatus.reachable);
      },
    );

    test(
      'stops probing remaining profiles when isCancelled returns true',
      () async {
        var cancelled = false;
        var probedCount = 0;

        final tester = ServerLatencyTester(
          maxConcurrency: 1,
          connector: (String host, int port, Duration timeout) async {
            probedCount++;
            await Future<void>.delayed(const Duration(milliseconds: 10));
          },
        );

        final profiles = <Profile>[
          makeProfile(id: 'p1', server: 'n1.example.com'),
          makeProfile(id: 'p2', server: 'n2.example.com'),
          makeProfile(id: 'p3', server: 'n3.example.com'),
          makeProfile(id: 'p4', server: 'n4.example.com'),
        ];

        final results = await tester.testAll(
          profiles,
          onResult: (String profileId, ServerLatencyResult result) {
            if (profileId == 'p2') {
              cancelled = true;
            }
          },
          isCancelled: () => cancelled,
        );

        expect(probedCount, 2);
        expect(results.keys, <String>['p1', 'p2']);
      },
    );
  });

  group('ServerLatencyTester - Real Loopback TCP Handshake', () {
    test(
      'measures real TCP handshake against a local loopback ServerSocket',
      () async {
        final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(server.close);

        final serverSub = server.listen((Socket client) {
          client.destroy();
        });
        addTearDown(serverSub.cancel);

        const tester = ServerLatencyTester(timeout: Duration(seconds: 2));
        final result = await tester.testProfile(
          makeProfile(
            id: 'p_local',
            server: InternetAddress.loopbackIPv4.address,
            port: server.port,
          ),
        );

        expect(result.status, ServerLatencyStatus.reachable);
        expect(result.isReachable, isTrue);
        expect(result.latencyMs, isNotNull);
        expect(result.latencyMs!, greaterThanOrEqualTo(1));
      },
    );
  });
}
