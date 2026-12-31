import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/runtime/runtime.dart';
import 'package:flutter/services.dart';

/// Signature for starting the bundled `xray.exe` process.
typedef WindowsProcessStarter = Future<Process> Function(
  String executable,
  List<String> arguments,
);

/// Signature for verifying that a local loopback TCP port is actively accepting
/// connections before transitioning to [EngineConnectionStatus.connected].
typedef WindowsLocalPortProbe = Future<bool> Function(
  String host,
  int port,
  Duration timeout,
);

/// Controls Windows per-user System Proxy settings over the
/// `com.elaraby.vpn/system_proxy` MethodChannel.
class WindowsSystemProxyController {
  const WindowsSystemProxyController({
    MethodChannel channel = const MethodChannel(channelName),
  }) : _channel = channel;

  static const String channelName = 'com.elaraby.vpn/system_proxy';
  static const String methodEnableProxy = 'enableProxy';
  static const String methodDisableProxy = 'disableProxy';
  static const String argHost = 'host';
  static const String argPort = 'port';

  final MethodChannel _channel;

  Future<void> enable({required String host, required int port}) async {
    try {
      await _channel.invokeMethod<void>(
        methodEnableProxy,
        <String, Object>{
          argHost: host,
          argPort: port,
        },
      );
    } catch (_) {
      throw const EngineException(
        EngineErrorCode.runtimeStartFailed,
        field: 'systemProxy',
      );
    }
  }

  Future<void> disable() async {
    try {
      await _channel.invokeMethod<void>(methodDisableProxy);
    } catch (_) {
      throw const EngineException(
        EngineErrorCode.runtimeStopFailed,
        field: 'systemProxy',
      );
    }
  }
}

/// Real Windows VPN runtime hosting official `xray.exe` in System Proxy mode.
///
/// Security & truthfulness invariants:
/// - Passes Xray JSON strictly via in-memory `stdin` (`xray run -c stdin:`);
///   never writes config JSON or profile secrets to disk.
/// - Drains `stdout`/`stderr` silently (zero logging).
/// - Emits [EngineConnectionStatus.connected] with real `connectedAt` ONLY
///   after `xray.exe` is running, both local proxy ports accept real TCP
///   connections, and Windows System Proxy has been enabled.
/// - Restores Windows System Proxy automatically on stop, unexpected process
///   exit, or dispose.
class WindowsVpnRuntime implements VpnRuntime {
  WindowsVpnRuntime({
    WindowsXrayProxyOptions proxyOptions = const WindowsXrayProxyOptions(),
    WindowsSystemProxyController? systemProxy,
    String Function()? executablePathResolver,
    bool Function(String path)? executableExistsCheck,
    WindowsProcessStarter? processStarter,
    WindowsLocalPortProbe? portProbe,
    DateTime Function()? clock,
    Duration startupTimeout = const Duration(seconds: 6),
    Duration pollInterval = const Duration(milliseconds: 50),
    Duration initialProbeDelay = const Duration(milliseconds: 80),
    Duration probeTimeout = const Duration(milliseconds: 150),
  })  : _proxyOptions = proxyOptions,
        _systemProxy = systemProxy ?? const WindowsSystemProxyController(),
        _executablePathResolver =
            executablePathResolver ?? defaultXrayExecutablePath,
        _executableExistsCheck = executableExistsCheck ?? _defaultFileExists,
        _processStarter = processStarter ?? _defaultProcessStarter,
        _portProbe = portProbe ?? _defaultPortProbe,
        _clock = clock ?? _defaultUtcClock,
        _startupTimeout = startupTimeout,
        _pollInterval = pollInterval,
        _initialProbeDelay = initialProbeDelay,
        _probeTimeout = probeTimeout;

  final WindowsXrayProxyOptions _proxyOptions;
  final WindowsSystemProxyController _systemProxy;
  final String Function() _executablePathResolver;
  final bool Function(String path) _executableExistsCheck;
  final WindowsProcessStarter _processStarter;
  final WindowsLocalPortProbe _portProbe;
  final DateTime Function() _clock;
  final Duration _startupTimeout;
  final Duration _pollInterval;
  final Duration _initialProbeDelay;
  final Duration _probeTimeout;

  final StreamController<EngineConnectionState> _stateController =
      StreamController<EngineConnectionState>.broadcast();

  EngineConnectionState _currentState = EngineConnectionState.disconnected();
  Process? _activeProcess;
  int _sessionGeneration = 0;
  bool _isStoppingExpected = false;
  bool _disposed = false;

  /// Resolves `<exe_dir>\data\xray\xray.exe` next to the running Windows binary.
  static String defaultXrayExecutablePath() {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final sep = Platform.pathSeparator;
    return '$exeDir${sep}data${sep}xray${sep}xray.exe';
  }

  static bool _defaultFileExists(String path) => File(path).existsSync();

  static Future<Process> _defaultProcessStarter(
    String executable,
    List<String> arguments,
  ) {
    return Process.start(
      executable,
      arguments,
      runInShell: false,
    );
  }

  static Future<bool> _defaultPortProbe(
    String host,
    int port,
    Duration timeout,
  ) async {
    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: timeout);
      return true;
    } catch (_) {
      return false;
    } finally {
      socket?.destroy();
    }
  }

  static DateTime _defaultUtcClock() => DateTime.now().toUtc();

  @override
  EngineConnectionState get currentState => _currentState;

  @override
  Stream<EngineConnectionState> get stateStream => _stateController.stream;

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
    if (normalizedProfileId.isEmpty) {
      throw const EngineException(
        EngineErrorCode.missingRequiredField,
        field: 'profileId',
      );
    }

    final normalizedConfigJson = configJson.trim();
    if (normalizedConfigJson.isEmpty) {
      throw const EngineException(
        EngineErrorCode.invalidConfig,
        field: 'config',
      );
    }

    _proxyOptions.validate();

    // Ensure any previous process/proxy is cleaned up before starting anew.
    if (_activeProcess != null) {
      await _terminateProcessAndDisableProxy();
    }

    final exePath = _executablePathResolver();
    if (!_executableExistsCheck(exePath)) {
      _emit(
        EngineConnectionState.error(
          EngineErrorCode.runtimeStartFailed,
          activeProfileId: normalizedProfileId,
          updatedAt: _clock(),
        ),
      );
      throw const EngineException(
        EngineErrorCode.runtimeStartFailed,
        field: 'xray',
      );
    }

    final generation = ++_sessionGeneration;
    _isStoppingExpected = false;
    _emit(
      EngineConnectionState.connecting(
        normalizedProfileId,
        updatedAt: _clock(),
      ),
    );

    Process? process;
    try {
      process = await _processStarter(exePath, const <String>[
        'run',
        '-c',
        'stdin:',
      ]);
      _activeProcess = process;

      // Zero-logging: silently drain stdout/stderr so child process never blocks.
      unawaited(process.stdout.drain<void>().catchError((_) {}));
      unawaited(process.stderr.drain<void>().catchError((_) {}));

      // Stream config strictly in memory over stdin and close immediately.
      process.stdin.add(utf8.encode(normalizedConfigJson));
      await process.stdin.flush();
      await process.stdin.close();

      var exitedEarly = false;
      unawaited(
        process.exitCode.then((_) {
          exitedEarly = true;
        }),
      );

      final ready = await _waitForLocalProxyReady(
        isAborted: () =>
            _disposed ||
            exitedEarly ||
            generation != _sessionGeneration ||
            _isStoppingExpected,
      );

      if (!ready || generation != _sessionGeneration || _disposed) {
        await _terminateProcessAndDisableProxy();
        _emit(
          EngineConnectionState.error(
            EngineErrorCode.runtimeStartFailed,
            activeProfileId: normalizedProfileId,
            updatedAt: _clock(),
          ),
        );
        throw const EngineException(
          EngineErrorCode.runtimeStartFailed,
          field: 'runtime',
        );
      }

      await _systemProxy.enable(
        host: _proxyOptions.listenAddress.trim(),
        port: _proxyOptions.httpPort,
      );

      if (generation != _sessionGeneration || _disposed) {
        await _terminateProcessAndDisableProxy();
        return;
      }

      final connectedAt = _clock();
      _emit(
        EngineConnectionState.connected(
          normalizedProfileId,
          updatedAt: connectedAt,
          connectedAt: connectedAt,
        ),
      );

      _watchUnexpectedExit(process, generation, normalizedProfileId);
    } on EngineException {
      if (_activeProcess == process) {
        await _terminateProcessAndDisableProxy();
      }
      if (_currentState.status != EngineConnectionStatus.error) {
        _emit(
          EngineConnectionState.error(
            EngineErrorCode.runtimeStartFailed,
            activeProfileId: normalizedProfileId,
            updatedAt: _clock(),
          ),
        );
      }
      rethrow;
    } catch (_) {
      if (_activeProcess == process) {
        await _terminateProcessAndDisableProxy();
      }
      _emit(
        EngineConnectionState.error(
          EngineErrorCode.runtimeStartFailed,
          activeProfileId: normalizedProfileId,
          updatedAt: _clock(),
        ),
      );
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

    final previousProfileId = _currentState.activeProfileId;
    _sessionGeneration++;
    _isStoppingExpected = true;

    if (_currentState.status != EngineConnectionStatus.disconnected) {
      _emit(
        EngineConnectionState.disconnecting(
          previousProfileId,
          updatedAt: _clock(),
        ),
      );
    }

    EngineException? stopFailure;
    try {
      await _systemProxy.disable();
    } on EngineException catch (e) {
      stopFailure = e;
    } catch (_) {
      stopFailure = const EngineException(
        EngineErrorCode.runtimeStopFailed,
        field: 'systemProxy',
      );
    }

    await _killActiveProcess();

    if (stopFailure != null) {
      _emit(
        EngineConnectionState.error(
          stopFailure.code,
          activeProfileId: previousProfileId,
          updatedAt: _clock(),
        ),
      );
      throw stopFailure;
    }

    _emit(EngineConnectionState.disconnected(updatedAt: _clock()));
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _sessionGeneration++;
    _isStoppingExpected = true;

    try {
      await _systemProxy.disable();
    } catch (_) {
      // Best-effort cleanup on dispose; native runner also restores on close.
    }
    await _killActiveProcess();
    await _stateController.close();
  }

  Future<bool> _waitForLocalProxyReady({
    required bool Function() isAborted,
  }) async {
    final host = _proxyOptions.listenAddress.trim();
    final deadline = DateTime.now().add(_startupTimeout);

    // Give xray.exe a brief head start so the first probe doesn't hit
    // Windows' slow loopback WSAECONNREFUSED retry path before ports bind.
    if (_initialProbeDelay > Duration.zero && !isAborted()) {
      await Future<void>.delayed(_initialProbeDelay);
    }

    while (!isAborted() && DateTime.now().isBefore(deadline)) {
      final results = await Future.wait<bool>(<Future<bool>>[
        _portProbe(host, _proxyOptions.httpPort, _probeTimeout),
        _portProbe(host, _proxyOptions.socksPort, _probeTimeout),
      ]);
      if (isAborted()) return false;

      if (results[0] && results[1]) {
        return true;
      }

      if (DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(_pollInterval);
      }
    }

    return false;
  }

  void _watchUnexpectedExit(
    Process process,
    int generation,
    String profileId,
  ) {
    unawaited(
      process.exitCode.then((_) async {
        if (_disposed ||
            _isStoppingExpected ||
            generation != _sessionGeneration) {
          return;
        }
        if (_activeProcess == process) {
          _activeProcess = null;
        }
        try {
          await _systemProxy.disable();
        } catch (_) {
          // Best-effort cleanup after unexpected crash.
        }
        if (!_disposed && generation == _sessionGeneration) {
          _emit(
            EngineConnectionState.error(
              EngineErrorCode.runtimeStartFailed,
              activeProfileId: profileId,
              updatedAt: _clock(),
            ),
          );
        }
      }),
    );
  }

  Future<void> _terminateProcessAndDisableProxy() async {
    try {
      await _systemProxy.disable();
    } catch (_) {
      // Ignore during failure teardown.
    }
    await _killActiveProcess();
  }

  Future<void> _killActiveProcess() async {
    final process = _activeProcess;
    _activeProcess = null;
    if (process == null) return;

    try {
      process.kill();
      await process.exitCode.timeout(const Duration(seconds: 2));
    } catch (_) {
      try {
        process.kill(ProcessSignal.sigkill);
      } catch (_) {
        // Process already exited.
      }
    }
  }

  void _emit(EngineConnectionState next) {
    _currentState = next;
    if (!_disposed && !_stateController.isClosed) {
      _stateController.add(next);
    }
  }
}
