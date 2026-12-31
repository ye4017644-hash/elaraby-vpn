import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:elaraby_app/core/windows_vpn_runtime.dart';
import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/runtime/runtime.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const proxyChannel = MethodChannel(WindowsSystemProxyController.channelName);
  const vpnChannel = MethodChannel(WindowsVpnPlatformBridge.channelName);

  late List<MethodCall> proxyCalls;
  late List<MethodCall> vpnCalls;
  late bool mockIsAdmin;
  late bool mockHasTunInterface;

  setUp(() {
    proxyCalls = <MethodCall>[];
    vpnCalls = <MethodCall>[];
    mockIsAdmin = true;
    mockHasTunInterface = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(proxyChannel, (MethodCall call) async {
      proxyCalls.add(call);
      return null;
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(vpnChannel, (MethodCall call) async {
      vpnCalls.add(call);
      switch (call.method) {
        case WindowsVpnPlatformBridge.methodIsRunningAsAdmin:
          return mockIsAdmin;
        case WindowsVpnPlatformBridge.methodAttachProcessToJob:
          return true;
        case WindowsVpnPlatformBridge.methodHasNetworkInterface:
          return mockHasTunInterface;
        case WindowsVpnPlatformBridge.methodGetDefaultOutboundInterface:
          return 'Wi-Fi';
        default:
          return null;
      }
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(proxyChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(vpnChannel, null);
  });

  group('WindowsVpnRuntime', () {
    test('streams config via stdin, verifies ports, enables system proxy, and cleans up on stop', () async {
      late _FakeProcess spawnedProcess;
      String? launchedExe;
      List<String>? launchedArgs;
      final fixedClock = DateTime.utc(2026, 12, 31, 1, 2, 3);

      final runtime = WindowsVpnRuntime(
        systemProxy: const WindowsSystemProxyController(channel: proxyChannel),
        executablePathResolver: () => r'C:\fake\data\xray\xray.exe',
        executableExistsCheck: (_) => true,
        processStarter: (String exe, List<String> args) async {
          launchedExe = exe;
          launchedArgs = args;
          spawnedProcess = _FakeProcess();
          return spawnedProcess;
        },
        portProbe: (String host, int port, Duration timeout) async {
          expect(host, '127.0.0.1');
          return port == WindowsXrayProxyOptions.defaultHttpPort ||
              port == WindowsXrayProxyOptions.defaultSocksPort;
        },
        clock: () => fixedClock,
      );
      addTearDown(runtime.dispose);

      final observed = <EngineConnectionState>[];
      final sub = runtime.stateStream.listen(observed.add);
      addTearDown(sub.cancel);

      const sampleConfig = '{"log":{"loglevel":"none"}}';
      await runtime.start(profileId: 'prof-win-1', configJson: sampleConfig);
      await Future<void>.delayed(Duration.zero);

      expect(launchedExe, r'C:\fake\data\xray\xray.exe');
      expect(launchedArgs, equals(<String>['run', '-c', 'stdin:']));
      expect(spawnedProcess.stdinBuffer, sampleConfig);
      expect(spawnedProcess.stdinClosed, isTrue);

      expect(proxyCalls, hasLength(1));
      expect(
        proxyCalls.single.method,
        WindowsSystemProxyController.methodEnableProxy,
      );
      expect(
        proxyCalls.single.arguments,
        equals(<String, Object>{
          'host': '127.0.0.1',
          'port': WindowsXrayProxyOptions.defaultHttpPort,
        }),
      );

      expect(runtime.currentState.status, EngineConnectionStatus.connected);
      expect(runtime.currentState.activeProfileId, 'prof-win-1');
      expect(runtime.currentState.connectedAt, fixedClock);

      await runtime.stop();
      await Future<void>.delayed(Duration.zero);

      expect(spawnedProcess.killed, isTrue);
      expect(proxyCalls, hasLength(2));
      expect(
        proxyCalls.last.method,
        WindowsSystemProxyController.methodDisableProxy,
      );
      expect(runtime.currentState.status, EngineConnectionStatus.disconnected);
      expect(
        observed.map((EngineConnectionState s) => s.status).toList(),
        equals(<EngineConnectionStatus>[
          EngineConnectionStatus.connecting,
          EngineConnectionStatus.connected,
          EngineConnectionStatus.disconnecting,
          EngineConnectionStatus.disconnected,
        ]),
      );
    });

    test('fails with runtimeStartFailed when xray.exe is missing without enabling proxy', () async {
      final runtime = WindowsVpnRuntime(
        systemProxy: const WindowsSystemProxyController(channel: proxyChannel),
        executablePathResolver: () => r'C:\missing\xray.exe',
        executableExistsCheck: (_) => false,
      );
      addTearDown(runtime.dispose);

      await expectLater(
        runtime.start(profileId: 'prof-1', configJson: '{}'),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.runtimeStartFailed,
          ),
        ),
      );
      expect(proxyCalls, isEmpty);
      expect(runtime.currentState.status, EngineConnectionStatus.error);
    });

    test('fails cleanly when xray exits early before opening local ports', () async {
      late _FakeProcess spawnedProcess;
      final runtime = WindowsVpnRuntime(
        systemProxy: const WindowsSystemProxyController(channel: proxyChannel),
        executablePathResolver: () => r'C:\fake\xray.exe',
        executableExistsCheck: (_) => true,
        processStarter: (String exe, List<String> args) async {
          spawnedProcess = _FakeProcess();
          spawnedProcess.completeExit(1);
          return spawnedProcess;
        },
        portProbe: (String host, int port, Duration timeout) async => false,
        startupTimeout: const Duration(milliseconds: 300),
        pollInterval: const Duration(milliseconds: 20),
      );
      addTearDown(runtime.dispose);

      await expectLater(
        runtime.start(profileId: 'prof-1', configJson: '{}'),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.runtimeStartFailed,
          ),
        ),
      );
      expect(runtime.currentState.status, EngineConnectionStatus.error);
      expect(
        proxyCalls.where(
          (MethodCall c) =>
              c.method == WindowsSystemProxyController.methodEnableProxy,
        ),
        isEmpty,
      );
    });

    test('kills xray process if enabling system proxy fails', () async {
      late _FakeProcess spawnedProcess;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(proxyChannel, (MethodCall call) async {
        proxyCalls.add(call);
        if (call.method == WindowsSystemProxyController.methodEnableProxy) {
          throw PlatformException(code: 'SYSTEM_PROXY_FAILED');
        }
        return null;
      });

      final runtime = WindowsVpnRuntime(
        systemProxy: const WindowsSystemProxyController(channel: proxyChannel),
        executablePathResolver: () => r'C:\fake\xray.exe',
        executableExistsCheck: (_) => true,
        processStarter: (String exe, List<String> args) async {
          spawnedProcess = _FakeProcess();
          return spawnedProcess;
        },
        portProbe: (String host, int port, Duration timeout) async => true,
      );
      addTearDown(runtime.dispose);

      await expectLater(
        runtime.start(profileId: 'prof-1', configJson: '{}'),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.runtimeStartFailed,
          ),
        ),
      );
      expect(spawnedProcess.killed, isTrue);
      expect(runtime.currentState.status, EngineConnectionStatus.error);
    });

    test('disables system proxy and emits error when xray exits unexpectedly while connected', () async {
      late _FakeProcess spawnedProcess;
      final runtime = WindowsVpnRuntime(
        systemProxy: const WindowsSystemProxyController(channel: proxyChannel),
        executablePathResolver: () => r'C:\fake\xray.exe',
        executableExistsCheck: (_) => true,
        processStarter: (String exe, List<String> args) async {
          spawnedProcess = _FakeProcess();
          return spawnedProcess;
        },
        portProbe: (String host, int port, Duration timeout) async => true,
      );
      addTearDown(runtime.dispose);

      await runtime.start(profileId: 'prof-1', configJson: '{}');
      expect(runtime.currentState.status, EngineConnectionStatus.connected);

      spawnedProcess.completeExit(2);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(runtime.currentState.status, EngineConnectionStatus.error);
      expect(
        runtime.currentState.errorCode,
        EngineErrorCode.runtimeStartFailed,
      );
      expect(
        proxyCalls.last.method,
        WindowsSystemProxyController.methodDisableProxy,
      );
    });

    test('rejects start and stop after dispose', () async {
      final runtime = WindowsVpnRuntime(
        systemProxy: const WindowsSystemProxyController(channel: proxyChannel),
      );
      await runtime.dispose();

      await expectLater(
        runtime.start(profileId: 'prof-1', configJson: '{}'),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.runtimeStartFailed,
          ),
        ),
      );
      await expectLater(
        runtime.stop(),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.runtimeStopFailed,
          ),
        ),
      );
    });

    test('TUN mode checks admin and wintun.dll, attaches job, waits for elaraby-tun, and skips system proxy enable', () async {
      late _FakeProcess spawnedProcess;
      final fixedClock = DateTime.utc(2026, 12, 31, 5, 0, 0);

      final runtime = WindowsVpnRuntime(
        mode: WindowsConnectionMode.tun,
        systemProxy: const WindowsSystemProxyController(channel: proxyChannel),
        platformBridge: const WindowsVpnPlatformBridge(channel: vpnChannel),
        executablePathResolver: () => r'C:\fake\data\xray\xray.exe',
        wintunPathResolver: () => r'C:\fake\data\xray\wintun.dll',
        executableExistsCheck: (_) => true,
        processStarter: (String exe, List<String> args) async {
          spawnedProcess = _FakeProcess();
          return spawnedProcess;
        },
        clock: () => fixedClock,
        initialProbeDelay: Duration.zero,
      );
      addTearDown(runtime.dispose);

      await runtime.start(profileId: 'prof-tun-1', configJson: '{"inbounds":[]}');

      expect(runtime.currentState.status, EngineConnectionStatus.connected);
      expect(runtime.currentState.activeProfileId, 'prof-tun-1');
      expect(runtime.currentState.connectedAt, fixedClock);
      expect(
        vpnCalls.any(
          (MethodCall c) =>
              c.method == WindowsVpnPlatformBridge.methodAttachProcessToJob &&
              c.arguments == 4242,
        ),
        isTrue,
      );
      expect(
        vpnCalls.any(
          (MethodCall c) =>
              c.method == WindowsVpnPlatformBridge.methodHasNetworkInterface &&
              c.arguments == WindowsXrayTunOptions.defaultInterfaceName,
        ),
        isTrue,
      );
      expect(
        proxyCalls.where(
          (MethodCall c) =>
              c.method == WindowsSystemProxyController.methodEnableProxy,
        ),
        isEmpty,
      );

      await runtime.stop();
      expect(spawnedProcess.killed, isTrue);
      expect(runtime.currentState.status, EngineConnectionStatus.disconnected);
    });

    test('TUN mode rejects start with field permission when not running as admin', () async {
      mockIsAdmin = false;
      final runtime = WindowsVpnRuntime(
        mode: WindowsConnectionMode.tun,
        systemProxy: const WindowsSystemProxyController(channel: proxyChannel),
        platformBridge: const WindowsVpnPlatformBridge(channel: vpnChannel),
        executablePathResolver: () => r'C:\fake\data\xray\xray.exe',
        wintunPathResolver: () => r'C:\fake\data\xray\wintun.dll',
        executableExistsCheck: (_) => true,
      );
      addTearDown(runtime.dispose);

      await expectLater(
        runtime.start(profileId: 'prof-tun-1', configJson: '{}'),
        throwsA(
          isA<EngineException>()
              .having((e) => e.code, 'code', EngineErrorCode.runtimeStartFailed)
              .having((e) => e.field, 'field', 'permission'),
        ),
      );
      expect(runtime.currentState.status, EngineConnectionStatus.error);
    });

    test('TUN mode fails cleanly when wintun.dll is missing', () async {
      final runtime = WindowsVpnRuntime(
        mode: WindowsConnectionMode.tun,
        systemProxy: const WindowsSystemProxyController(channel: proxyChannel),
        platformBridge: const WindowsVpnPlatformBridge(channel: vpnChannel),
        executablePathResolver: () => r'C:\fake\data\xray\xray.exe',
        wintunPathResolver: () => r'C:\fake\data\xray\wintun.dll',
        executableExistsCheck: (String path) => path.endsWith('xray.exe'),
      );
      addTearDown(runtime.dispose);

      await expectLater(
        runtime.start(profileId: 'prof-tun-1', configJson: '{}'),
        throwsA(
          isA<EngineException>()
              .having((e) => e.code, 'code', EngineErrorCode.runtimeStartFailed)
              .having((e) => e.field, 'field', 'wintun'),
        ),
      );
      expect(runtime.currentState.status, EngineConnectionStatus.error);
    });
  });
}

class _FakeProcess implements Process {
  final Completer<int> _exitCompleter = Completer<int>();
  final _FakeIOSink _stdinSink = _FakeIOSink();
  bool killed = false;

  String get stdinBuffer => _stdinSink.buffer.toString();
  bool get stdinClosed => _stdinSink.closed;

  void completeExit(int code) {
    if (!_exitCompleter.isCompleted) {
      _exitCompleter.complete(code);
    }
  }

  @override
  Future<int> get exitCode => _exitCompleter.future;

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    killed = true;
    completeExit(0);
    return true;
  }

  @override
  int get pid => 4242;

  @override
  Stream<List<int>> get stderr => const Stream<List<int>>.empty();

  @override
  IOSink get stdin => _stdinSink;

  @override
  Stream<List<int>> get stdout => const Stream<List<int>>.empty();
}

class _FakeIOSink implements IOSink {
  final StringBuffer buffer = StringBuffer();
  bool closed = false;

  @override
  Encoding encoding = utf8;

  @override
  void add(List<int> data) {
    buffer.write(encoding.decode(data));
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await for (final chunk in stream) {
      add(chunk);
    }
  }

  @override
  Future<void> close() async {
    closed = true;
  }

  @override
  Future<void> get done => Future<void>.value();

  @override
  Future<void> flush() async {}

  @override
  void write(Object? object) {
    buffer.write(object);
  }

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) {
    buffer.writeAll(objects, separator);
  }

  @override
  void writeCharCode(int charCode) {
    buffer.writeCharCode(charCode);
  }

  @override
  void writeln([Object? object = '']) {
    buffer.writeln(object);
  }
}
