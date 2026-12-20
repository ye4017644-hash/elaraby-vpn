 import '../models/models.dart';

/// Platform-specific sing-box configuration builder contract.
///
/// Implemented by `AndroidSingboxConfigBuilder` for Android in Phase 1,
/// and later by a Windows builder without changing `ConnectionController`.
abstract interface class RuntimeConfigBuilder {
  Map<String, dynamic> build(Profile profile);

  String buildJson(Profile profile, {bool pretty = false});
}

/// Abstract platform runtime contract for starting and stopping the real VPN tunnel.
///
/// Implementations must emit ONLY real engine states from the underlying tunnel
/// (never fabricated states or statistics) and must never log user traffic or secrets.
abstract interface class VpnRuntime {
  EngineConnectionState get currentState;

  Stream<EngineConnectionState> get stateStream;

  Future<void> start({
    required String profileId,
    required String configJson,
  });

  Future<void> stop();

  Future<void> dispose();
}