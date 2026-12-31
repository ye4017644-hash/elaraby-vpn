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

/// Native Windows bridge for admin elevation, Job Object crash cleanup, and
/// real network adapter inspection over `com.elaraby.vpn/windows_vpn`.
class WindowsVpnPlatformBridge {
  const WindowsVpnPlatformBridge({
    MethodChannel channel = const MethodChannel(channelName),
  }) : _channel = channel;

  static const String channelName = 'com.elaraby.vpn/windows_vpn';
  static const String methodIsRunningAsAdmin = 'isRunningAsAdmin';
  static const String methodRelaunchAsAdmin = 'relaunchAsAdmin';
  static const String methodAttachProcessToJob = 'attachProcessToJob';
  static const String methodHasNetworkInterface = 'hasNetworkInterface';
  static const String methodGetDefaultOutboundInterface =
      'getDefaultOutboundInterface';
  static const String methodIsLocalPortListening = 'isLocalPortListening';

  final MethodChannel _channel;

  Future<bool> isRunningAsAdmin() async {
    try {
      final result = await _channel.invokeMethod<bool>(methodIsRunningAsAdmin);
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> relaunchAsAdmin() async {
    try {
      final result = await _channel.invokeMethod<bool>(methodRelaunchAsAdmin);
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> attachProcessToJob(int pid) async {
    if (pid <= 0) return false;
    try {
      final result = await _channel.invokeMethod<bool>(
        methodAttachProcessToJob,
        pid,
      );
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> hasNetworkInterface(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return false;
    try {
      final result = await _channel.invokeMethod<bool>(
        methodHasNetworkInterface,
        trimmed,
      );
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<String?> getDefaultOutboundInterface() async {
    try {
      final result = await _channel.invokeMethod<String>(
        methodGetDefaultOutboundInterface,
      );
      if (result == null || result.trim().isEmpty) {
        return null;
      }
      return result.trim();
    } catch (_) {
      return null;
    }
  }

  /// Queries the Windows kernel TCP listener table (`GetExtendedTcpTable`)
  /// directly (<1ms) without opening a socket or triggering Winsock retry
  /// delays. Returns `null` if the native channel is unavailable.
  Future<bool?> isLocalPortListening(int port) async {
    if (port < 1 || port > 65535) return false;
    try {
      return await _channel.invokeMethod<bool>(
        methodIsLocalPortListening,
        port,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Real Windows VPN runtime hosting official `xray.exe` in either System Proxy
/// mode or Wintun-backed TUN mode.
///
/// Security & truthfulness invariants:
/// - Passes Xray JSON strictly via in-memory `stdin` (`xray run -c stdin:`);
///   never writes config JSON or profile secrets to disk.
/// - Drains `stdout`/`stderr` silently (zero logging).
/// - Attaches `xray.exe` to a Windows Job Object (`KILL_ON_JOB_CLOSE`) so an
///   unexpected app crash never leaves `xray.exe` or `elaraby-tun` orphaned.
/// - Emits [EngineConnectionStatus.connected] with real `connectedAt` ONLY
///   after real readiness is verified (both local proxy ports open in System
///   Proxy mode, or `elaraby-tun` adapter is Up in TUN mode).
/// - Restores Windows System Proxy automatically on stop, unexpected process
///   exit, or dispose.
class WindowsVpnRuntime implements VpnRuntime {
  WindowsVpnRuntime({
    WindowsConnectionMode mode = WindowsConnectionMode.systemProxy,
    WindowsXrayProxyOptions proxyOptions = const WindowsXrayProxyOptions(),
    WindowsXrayTunOptions tunOptions = const WindowsXrayTunOptions(),
    WindowsSystemProxyController? systemProxy,
    WindowsVpnPlatformBridge? platformBridge,
    String Function()? executablePathResolver,
    String Function()? wintunPathResolver,
    bool Function(String path)? executableExistsCheck,
    WindowsProcessStarter? processStarter,
    WindowsLocalPortProbe? portProbe,
    DateTime Function()? clock,
    Duration startupTimeout = const Duration(seconds: 10),
    Duration tunStartupTimeout = const Duration(seconds: 15),
    Duration pollInterval = const Duration(milliseconds: 50),
    Duration initialProbeDelay = const Duration(milliseconds: 50),
    Duration probeTimeout = const Duration(milliseconds: 150),
  })  : _proxyOptions = proxyOptions,
        _mode = mode,
        _tunOptions = tunOptions,
        _systemProxy = systemProxy ?? const WindowsSystemProxyController(),
        _platformBridge = platformBridge ?? const WindowsVpnPlatformBridge(),
        _executablePathResolver =
            executablePathResolver ?? defaultXrayExecutablePath,
        _wintunPathResolver = wintunPathResolver ?? defaultWintunDllPath,
        _executableExistsCheck = executableExistsCheck ?? _defaultFileExists,
        _processStarter = processStarter ?? _defaultProcessStarter,
        _customPortProbe = portProbe,
        _portProbe = portProbe ?? _defaultPortProbe,
        _clock = clock ?? _defaultUtcClock,
        _startupTimeout = startupTimeout,
        _tunStartupTimeout = tunStartupTimeout,
        _pollInterval = pollInterval,
        _initialProbeDelay = initialProbeDelay,
        _probeTimeout = probeTimeout;

  WindowsConnectionMode _mode;
  final WindowsXrayProxyOptions _proxyOptions;
  final WindowsXrayTunOptions _tunOptions;
  final WindowsSystemProxyController _systemProxy;
  final WindowsVpnPlatformBridge _platformBridge;
  final String Function() _executablePathResolver;
  final String Function() _wintunPathResolver;
  final bool Function(String path) _executableExistsCheck;
  final WindowsProcessStarter _processStarter;
  final WindowsLocalPortProbe? _customPortProbe;
  final WindowsLocalPortProbe _portProbe;
  final DateTime Function() _clock;
  final Duration _startupTimeout;
  final Duration _tunStartupTimeout;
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

  WindowsConnectionMode get mode => _mode;

  void setMode(WindowsConnectionMode nextMode) {
    _mode = nextMode;
  }

  /// Resolves `<exe_dir>\data\xray\xray.exe` next to the running Windows binary.
  static String defaultXrayExecutablePath() {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final sep = Platform.pathSeparator;
    return '$exeDir${sep}data${sep}xray${sep}xray.exe';
  }

  /// Resolves `<exe_dir>\data\xray\wintun.dll` next to `xray.exe`.
  static String defaultWintunDllPath() {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final sep = Platform.pathSeparator;
    return '$exeDir${sep}data${sep}xray${sep}wintun.dll';
  }

  static bool _defaultFileExists(String path) => File(path).existsSync();

  static Future<Process> _defaultProcessStarter(
    String executable,
    List<String> arguments,
  ) {
    return Process.start(
      executable,
      arguments,
      workingDirectory: File(executable).parent.path,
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

    final activeMode = _mode;
    if (activeMode == WindowsConnectionMode.tun) {
      _tunOptions.validate();
    } else {
      _proxyOptions.validate();
    }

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

    if (activeMode == WindowsConnectionMode.tun) {
      final isAdmin = await _platformBridge.isRunningAsAdmin();
      if (!isAdmin) {
        _emit(
          EngineConnectionState.error(
            EngineErrorCode.runtimeStartFailed,
            activeProfileId: normalizedProfileId,
            updatedAt: _clock(),
          ),
        );
        throw const EngineException(
          EngineErrorCode.runtimeStartFailed,
          field: 'permission',
        );
      }

      final wintunPath = _wintunPathResolver();
      if (!_executableExistsCheck(wintunPath)) {
        _emit(
          EngineConnectionState.error(
            EngineErrorCode.runtimeStartFailed,
            activeProfileId: normalizedProfileId,
            updatedAt: _clock(),
          ),
        );
        throw const EngineException(
          EngineErrorCode.runtimeStartFailed,
          field: 'wintun',
        );
      }

      // Ensure Windows System Proxy is disabled before bringing up TUN.
      try {
        await _systemProxy.disable();
      } catch (_) {
        // Best-effort cleanup; proceed with TUN start.
      }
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

      // Best-effort Windows Job Object attachment for crash-safe teardown
      // without delaying stdin config delivery.
      unawaited(
        _platformBridge.attachProcessToJob(process.pid).catchError((_) => false),
      );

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

      bool isAborted() =>
          _disposed ||
          exitedEarly ||
          generation != _sessionGeneration ||
          _isStoppingExpected;

      final ready = activeMode == WindowsConnectionMode.tun
          ? await _waitForTunInterfaceReady(isAborted: isAborted)
          : await _waitForLocalProxyReady(isAborted: isAborted);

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

      if (activeMode == WindowsConnectionMode.systemProxy) {
        await _systemProxy.enable(
          host: _proxyOptions.listenAddress.trim(),
          port: _proxyOptions.httpPort,
        );
      }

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

    final failure = stopFailure;
    if (failure != null) {
      _emit(
        EngineConnectionState.error(
          failure.code,
          activeProfileId: previousProfileId,
          updatedAt: _clock(),
        ),
      );
      throw failure;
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
      bool httpOpen = false;
      if (_customPortProbe == null) {
        final kernelCheck = await _platformBridge.isLocalPortListening(
          _proxyOptions.httpPort,
        );
        if (kernelCheck != null) {
          httpOpen = kernelCheck;
        } else {
          httpOpen = await _portProbe(
            host,
            _proxyOptions.httpPort,
            _probeTimeout,
          );
        }
      } else {
        httpOpen = await _portProbe(
          host,
          _proxyOptions.httpPort,
          _probeTimeout,
        );
      }
      if (isAborted()) return false;

      if (httpOpen) {
        return true;
      }

      if (DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(_pollInterval);
      }
    }

    return false;
  }

  Future<bool> _waitForTunInterfaceReady({
    required bool Function() isAborted,
  }) async {
    final interfaceName = _tunOptions.interfaceName.trim();
    final deadline = DateTime.now().add(_tunStartupTimeout);

    if (_initialProbeDelay > Duration.zero && !isAborted()) {
      await Future<void>.delayed(_initialProbeDelay);
    }

    while (!isAborted() && DateTime.now().isBefore(deadline)) {
      final isUp = await _platformBridge.hasNetworkInterface(interfaceName);
      if (isAborted()) return false;

      if (isUp) {
        return true;
      }

      if (DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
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
      process.kill(ProcessSignal.sigkill);
      await process.exitCode.timeout(const Duration(milliseconds: 150));
    } catch (_) {
      // Process already exited or termination is in progress.
    }
  }

  void _emit(EngineConnectionState next) {
    _currentState = next;
    if (!_disposed && !_stateController.isClosed) {
      _stateController.add(next);
    }
  }
}
