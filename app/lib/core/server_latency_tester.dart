import 'dart:async';
import 'dart:io';

import 'package:elaraby_engine/models/models.dart';

/// Function signature for opening a TCP connection during latency probing.
typedef TcpConnector = Future<void> Function(
  String host,
  int port,
  Duration timeout,
);

enum ServerLatencyStatus {
  untested,
  testing,
  reachable,
  unreachable,
  notApplicable,
}

/// Immutable latency measurement result for a single [Profile].
class ServerLatencyResult {
  const ServerLatencyResult._({required this.status, this.latencyMs});

  const ServerLatencyResult.untested()
    : this._(status: ServerLatencyStatus.untested);

  const ServerLatencyResult.testing()
    : this._(status: ServerLatencyStatus.testing);

  const ServerLatencyResult.reachable(int latencyMs)
    : this._(status: ServerLatencyStatus.reachable, latencyMs: latencyMs);

  const ServerLatencyResult.unreachable()
    : this._(status: ServerLatencyStatus.unreachable);

  const ServerLatencyResult.notApplicable()
    : this._(status: ServerLatencyStatus.notApplicable);

  final ServerLatencyStatus status;

  /// Measured TCP handshake round-trip time in milliseconds when [status] is
  /// [ServerLatencyStatus.reachable]; null otherwise.
  final int? latencyMs;

  bool get isReachable =>
      status == ServerLatencyStatus.reachable && latencyMs != null;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ServerLatencyResult &&
            other.status == status &&
            other.latencyMs == latencyMs);
  }

  @override
  int get hashCode => Object.hash(status, latencyMs);
}

/// Measures real TCP handshake latency for TCP-based VPN server profiles with
/// bounded timeout and concurrency.
///
/// UDP-only protocols (such as Hysteria2) honestly report
/// [ServerLatencyStatus.notApplicable] rather than a false unreachable state.
/// Never logs hosts, ports, or raw socket errors.
class ServerLatencyTester {
  const ServerLatencyTester({
    this.timeout = const Duration(seconds: 3),
    this.maxConcurrency = 5,
    TcpConnector? connector,
  }) : _connector = connector;

  final Duration timeout;
  final int maxConcurrency;
  final TcpConnector? _connector;

  /// Returns true when [profile] can be honestly probed with a TCP handshake.
  static bool supportsTcpProbe(Profile profile) {
    return profile.protocol != VpnProtocol.hysteria2;
  }

  /// Probes a single [profile] via TCP handshake and returns a
  /// [ServerLatencyResult] (`reachable` with `latencyMs`, `unreachable`, or
  /// `notApplicable` for UDP-only protocols like Hysteria2).
  Future<ServerLatencyResult> testProfile(Profile profile) async {
    if (!supportsTcpProbe(profile)) {
      return const ServerLatencyResult.notApplicable();
    }

    final host = profile.server.trim();
    final port = profile.port;
    if (host.isEmpty || port < 1 || port > 65535) {
      return const ServerLatencyResult.unreachable();
    }

    final connector = _connector ?? _defaultTcpConnect;
    final stopwatch = Stopwatch()..start();
    try {
      await connector(host, port, timeout).timeout(timeout);
      stopwatch.stop();
      final elapsedMs = stopwatch.elapsedMilliseconds;
      return ServerLatencyResult.reachable(elapsedMs < 1 ? 1 : elapsedMs);
    } catch (_) {
      stopwatch.stop();
      return const ServerLatencyResult.unreachable();
    }
  }

  /// Probes all [profiles] with bounded concurrency ([maxConcurrency]),
  /// invoking [onResult] as each profile completes.
  Future<Map<String, ServerLatencyResult>> testAll(
    List<Profile> profiles, {
    void Function(String profileId, ServerLatencyResult result)? onResult,
    bool Function()? isCancelled,
  }) async {
    final results = <String, ServerLatencyResult>{};
    if (profiles.isEmpty) return results;

    final workerCount = maxConcurrency < 1
        ? 1
        : (maxConcurrency > profiles.length ? profiles.length : maxConcurrency);
    var nextIndex = 0;

    Future<void> worker() async {
      while (true) {
        if (isCancelled?.call() ?? false) return;
        final index = nextIndex;
        if (index >= profiles.length) return;
        nextIndex++;

        final profile = profiles[index];
        final result = await testProfile(profile);
        if (isCancelled?.call() ?? false) return;

        results[profile.id] = result;
        onResult?.call(profile.id, result);
      }
    }

    await Future.wait<void>(
      List<Future<void>>.generate(workerCount, (_) => worker()),
    );
    return results;
  }

  static Future<void> _defaultTcpConnect(
    String host,
    int port,
    Duration timeout,
  ) async {
    final socket = await Socket.connect(host, port, timeout: timeout);
    try {
      socket.destroy();
    } catch (_) {
      // Ignore close errors after handshake completes.
    }
  }
}
