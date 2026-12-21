import 'dart:async';

import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/runtime/runtime.dart';
import 'package:flutter/services.dart';

/// Dart bridge to the native Android VpnService + libbox runtime.
///
/// Emits ONLY real states reported by native `VpnStateStore` over [EventChannel]
/// or [syncState]; never fabricates `connected` states or logs sensitive data.
class AndroidVpnRuntime implements VpnRuntime {
  AndroidVpnRuntime({
    MethodChannel? methodChannel,
    EventChannel? stateEventChannel,
  })  : _methodChannel = methodChannel ?? const MethodChannel(methodChannelName),
        _stateEventChannel =
            stateEventChannel ?? const EventChannel(stateEventChannelName) {
    _stateController = StreamController<EngineConnectionState>.broadcast(
      onListen: _ensureEventSubscription,
    );
  }

  static const String methodChannelName = 'com.elaraby.vpn/vpn';
  static const String stateEventChannelName = 'com.elaraby.vpn/vpn_state';

  static const String methodStart = 'start';
  static const String methodStop = 'stop';
  static const String methodGetState = 'getState';
  static const String methodRequestNotificationPermission =
      'requestNotificationPermission';

  static const String argProfileId = 'profileId';
  static const String argConfigJson = 'configJson';

  static const String nativeErrorInvalidConfig = 'INVALID_CONFIG';
  static const String nativeErrorPermissionDenied = 'VPN_PERMISSION_DENIED';
  static const String nativeErrorRuntimeStartFailed = 'RUNTIME_START_FAILED';
  static const String nativeErrorRuntimeStopFailed = 'RUNTIME_STOP_FAILED';

  final MethodChannel _methodChannel;
  final EventChannel _stateEventChannel;

  late final StreamController<EngineConnectionState> _stateController;
  StreamSubscription<dynamic>? _eventSubscription;
  EngineConnectionState _currentState = EngineConnectionState.disconnected();
  bool _disposed = false;

  @override
  EngineConnectionState get currentState => _currentState;

  @override
  Stream<EngineConnectionState> get stateStream => _stateController.stream;

  /// Requests Android 13+ POST_NOTIFICATIONS permission.
  ///
  /// Returns `true` when granted (or on Android 12 and below), `false` if denied.
  /// Denial does not block starting the VPN tunnel.
  Future<bool> requestNotificationPermission() async {
    if (_disposed) {
      return false;
    }

    try {
      final granted = await _methodChannel.invokeMethod<bool>(
        methodRequestNotificationPermission,
      );
      return granted ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Fetches the latest real runtime state from native `VpnStateStore`.
  Future<EngineConnectionState> syncState() async {
    if (_disposed) {
      return _currentState;
    }

    try {
      final raw = await _methodChannel.invokeMethod<dynamic>(methodGetState);
      final parsed = _parseState(raw);
      if (parsed != null) {
        _emitIfChanged(parsed);
      }
      return _currentState;
    } on PlatformException {
      return _currentState;
    } on MissingPluginException {
      return _currentState;
    } catch (_) {
      return _currentState;
    }
  }

  @override
  Future<void> start({
    required String profileId,
    required String configJson,
  }) async {
    if (_disposed) {
      throw const EngineException(
        EngineErrorCode.runtimeStartFailed,
        field: 'runtime',
      );
    }

    final normalizedProfileId = profileId.trim();
    final normalizedConfigJson = configJson.trim();
    if (normalizedProfileId.isEmpty) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'profileId',
      );
    }
    if (normalizedConfigJson.isEmpty) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'config',
      );
    }

    _ensureEventSubscription();

    try {
      await _methodChannel.invokeMethod<void>(
        methodStart,
        <String, String>{
          argProfileId: normalizedProfileId,
          argConfigJson: normalizedConfigJson,
        },
      );
    } on PlatformException catch (e) {
      throw _mapStartError(e.code);
    } on MissingPluginException {
      throw const EngineException(
        EngineErrorCode.runtimeStartFailed,
        field: 'runtime',
      );
    } catch (_) {
      throw const EngineException(
        EngineErrorCode.runtimeStartFailed,
        field: 'runtime',
      );
    }
  }

  @override
  Future<void> stop() async {
    if (_disposed) {
      throw const EngineException(
        EngineErrorCode.runtimeStopFailed,
        field: 'runtime',
      );
    }

    try {
      await _methodChannel.invokeMethod<void>(methodStop);
    } on PlatformException {
      throw const EngineException(
        EngineErrorCode.runtimeStopFailed,
        field: 'runtime',
      );
    } on MissingPluginException {
      throw const EngineException(
        EngineErrorCode.runtimeStopFailed,
        field: 'runtime',
      );
    } catch (_) {
      throw const EngineException(
        EngineErrorCode.runtimeStopFailed,
        field: 'runtime',
      );
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;
    await _eventSubscription?.cancel();
    _eventSubscription = null;
    await _stateController.close();
  }

  void _ensureEventSubscription() {
    if (_disposed || _eventSubscription != null) {
      return;
    }

    _eventSubscription = _stateEventChannel.receiveBroadcastStream().listen(
      (dynamic event) {
        if (_disposed) {
          return;
        }
        final parsed = _parseState(event);
        if (parsed != null) {
          _emitIfChanged(parsed);
        }
      },
      onError: (Object _) {
        // Never leak raw platform stream errors; keep last verified state.
      },
      cancelOnError: false,
    );
  }

  void _emitIfChanged(EngineConnectionState next) {
    if (_disposed || next == _currentState) {
      return;
    }
    _currentState = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
  }

  EngineException _mapStartError(String nativeCode) {
    if (nativeCode == nativeErrorInvalidConfig ||
        nativeCode == EngineErrorCode.invalidConfig.name) {
      return const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'config',
      );
    }
    if (nativeCode == nativeErrorPermissionDenied) {
      return const EngineException(
        EngineErrorCode.runtimeStartFailed,
        field: 'permission',
      );
    }
    return const EngineException(
      EngineErrorCode.runtimeStartFailed,
      field: 'runtime',
    );
  }

  EngineConnectionState? _parseState(dynamic raw) {
    if (raw is! Map<Object?, Object?>) {
      return null;
    }

    final statusName = raw['status'];
    if (statusName is! String || statusName.isEmpty) {
      return null;
    }

    final status = _parseStatus(statusName);
    if (status == null) {
      return null;
    }

    final rawProfileId = raw['activeProfileId'];
    final activeProfileId =
        rawProfileId is String && rawProfileId.trim().isNotEmpty
            ? rawProfileId.trim()
            : null;

    final rawUpdatedAt = raw['updatedAtEpochMs'];
    final updatedAt = rawUpdatedAt is int && rawUpdatedAt > 0
        ? DateTime.fromMillisecondsSinceEpoch(rawUpdatedAt, isUtc: true)
        : null;

    if (status == EngineConnectionStatus.error) {
      final rawErrorCode = raw['errorCode'];
      final errorCode = _parseErrorCode(
        rawErrorCode is String ? rawErrorCode : null,
      );
      return EngineConnectionState.error(
        errorCode,
        activeProfileId: activeProfileId,
        updatedAt: updatedAt,
      );
    }

    return EngineConnectionState(
      status: status,
      activeProfileId: activeProfileId,
      updatedAt: updatedAt,
    );
  }

  EngineConnectionStatus? _parseStatus(String value) {
    for (final status in EngineConnectionStatus.values) {
      if (status.name == value) {
        return status;
      }
    }
    return null;
  }

  EngineErrorCode _parseErrorCode(String? value) {
    if (value != null && value.isNotEmpty) {
      for (final code in EngineErrorCode.values) {
        if (code.name == value) {
          return code;
        }
      }
    }
    return EngineErrorCode.unknown;
  }
}