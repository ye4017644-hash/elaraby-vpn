import 'dart:async';

import '../models/models.dart';
import '../parser/profile_id_generator.dart';
import '../storage/encrypted_vault_repository.dart';
import 'vpn_runtime.dart';

/// Coordinates profile config generation with [VpnRuntime] lifecycle.
///
/// - Serializes connect/disconnect operations to prevent state races.
/// - Reflects ONLY real states emitted by [VpnRuntime] (never fabricates `connected`).
/// - Synchronizes state directly from `_runtime.currentState` after `start()` / `stop()`
///   so callers and queued operations never observe stale state due to async stream delivery.
/// - Emits standardized error codes without exposing any sensitive profile details.
class ConnectionController {
  ConnectionController({
    required VpnRuntime runtime,
    required RuntimeConfigBuilder configBuilder,
    EngineClock? clock,
  })  : _runtime = runtime,
        _configBuilder = configBuilder,
        _clock = clock ?? defaultUtcClock,
        _currentState = runtime.currentState {
    _runtimeSubscription = _runtime.stateStream.listen(_handleRuntimeState);
  }

  final VpnRuntime _runtime;
  final RuntimeConfigBuilder _configBuilder;
  final EngineClock _clock;

  final StreamController<EngineConnectionState> _stateController =
      StreamController<EngineConnectionState>.broadcast(sync: true);
  late final StreamSubscription<EngineConnectionState> _runtimeSubscription;

  EngineConnectionState _currentState;
  Future<void> _queue = Future<void>.value();
  bool _disposed = false;

  EngineConnectionState get currentState => _currentState;

  Stream<EngineConnectionState> get stateStream => _stateController.stream;

  /// Generates a validated platform config for [profile] and starts [VpnRuntime].
  Future<void> connect(Profile profile) {
    return _serialized(() => _connectUnlocked(profile));
  }

  /// Loads the active profile from [vault] and connects to it.
  Future<void> connectActiveFromVault(EncryptedVaultRepository vault) {
    return _serialized(() async {
      final snapshot = await vault.load();
      final activeId = snapshot.activeProfileId;
      if (activeId == null) {
        const error = EngineException(
          EngineErrorCode.missingRequiredField,
          field: 'activeProfileId',
        );
        _emitState(
          EngineConnectionState.error(
            error.code,
            updatedAt: _clock(),
          ),
        );
        throw error;
      }

      Profile? activeProfile;
      for (final profile in snapshot.profiles) {
        if (profile.id == activeId) {
          activeProfile = profile;
          break;
        }
      }

      if (activeProfile == null) {
        const error = EngineException(
          EngineErrorCode.invalidConfig,
          field: 'activeProfileId',
        );
        _emitState(
          EngineConnectionState.error(
            error.code,
            activeProfileId: activeId,
            updatedAt: _clock(),
          ),
        );
        throw error;
      }

      await _connectUnlocked(activeProfile);
    });
  }

  /// Stops the active VPN connection if not already disconnected.
  Future<void> disconnect() {
    return _serialized(_disconnectUnlocked);
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _runtimeSubscription.cancel();
    await _stateController.close();
  }

  Future<void> _connectUnlocked(Profile profile) async {
    if (_currentState.status == EngineConnectionStatus.connected &&
        _currentState.activeProfileId == profile.id) {
      return;
    }

    // Build and validate config BEFORE stopping any existing tunnel.
    final String configJson;
    try {
      configJson = _configBuilder.buildJson(profile);
    } on EngineException catch (e) {
      _emitState(
        EngineConnectionState.error(
          e.code,
          activeProfileId: profile.id,
          updatedAt: _clock(),
        ),
      );
      rethrow;
    } catch (_) {
      const wrapped = EngineException(
        EngineErrorCode.invalidConfig,
        field: 'config',
      );
      _emitState(
        EngineConnectionState.error(
          wrapped.code,
          activeProfileId: profile.id,
          updatedAt: _clock(),
        ),
      );
      throw wrapped;
    }

    if (_currentState.status == EngineConnectionStatus.connected ||
        _currentState.status == EngineConnectionStatus.connecting) {
      await _disconnectUnlocked();
    }

    try {
      await _runtime.start(
        profileId: profile.id,
        configJson: configJson,
      );
      _syncStateFromRuntime();
    } on EngineException catch (e) {
      _emitErrorIfNotAlready(e.code, activeProfileId: profile.id);
      rethrow;
    } catch (_) {
      const wrapped = EngineException(
        EngineErrorCode.runtimeStartFailed,
        field: 'runtime',
      );
      _emitErrorIfNotAlready(wrapped.code, activeProfileId: profile.id);
      throw wrapped;
    }
  }

  Future<void> _disconnectUnlocked() async {
    if (_currentState.status == EngineConnectionStatus.disconnected) {
      return;
    }

    final activeId = _currentState.activeProfileId;
    try {
      await _runtime.stop();
      _syncStateFromRuntime();
    } on EngineException catch (e) {
      _emitErrorIfNotAlready(e.code, activeProfileId: activeId);
      rethrow;
    } catch (_) {
      const wrapped = EngineException(
        EngineErrorCode.runtimeStopFailed,
        field: 'runtime',
      );
      _emitErrorIfNotAlready(wrapped.code, activeProfileId: activeId);
      throw wrapped;
    }
  }

  void _syncStateFromRuntime() {
    final runtimeState = _runtime.currentState;
    if (_currentState != runtimeState) {
      _emitState(runtimeState);
    }
  }

  void _handleRuntimeState(EngineConnectionState state) {
    if (_currentState == state) {
      return;
    }

    // Ignore stale transitional events arriving late from an async stream
    // after `_syncStateFromRuntime()` has already advanced to the settled state.
    if (state.status == EngineConnectionStatus.connecting &&
        _currentState.status == EngineConnectionStatus.connected &&
        state.activeProfileId == _currentState.activeProfileId) {
      return;
    }
    if (state.status == EngineConnectionStatus.disconnecting &&
        _currentState.status == EngineConnectionStatus.disconnected) {
      return;
    }

    _emitState(state);
  }

  void _emitErrorIfNotAlready(
    EngineErrorCode code, {
    String? activeProfileId,
  }) {
    if (_currentState.status == EngineConnectionStatus.error &&
        _currentState.errorCode == code &&
        _currentState.activeProfileId == activeProfileId) {
      return;
    }
    _emitState(
      EngineConnectionState.error(
        code,
        activeProfileId: activeProfileId,
        updatedAt: _clock(),
      ),
    );
  }

  void _emitState(EngineConnectionState next) {
    if (_disposed) return;
    _currentState = next;
    _stateController.add(next);
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    if (_disposed) {
      return Future<T>.error(
        const EngineException(EngineErrorCode.unknown, field: 'runtime'),
      );
    }

    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      if (_disposed) {
        completer.completeError(
          const EngineException(EngineErrorCode.unknown, field: 'runtime'),
        );
        return;
      }
      try {
        final result = await action();
        completer.complete(result);
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }
}