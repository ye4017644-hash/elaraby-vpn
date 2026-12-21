import 'package:elaraby_app/core/android_vpn_runtime.dart';
import 'package:elaraby_engine/models/models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const methodChannel = MethodChannel(AndroidVpnRuntime.methodChannelName);
  const eventChannel = EventChannel(AndroidVpnRuntime.stateEventChannelName);
  const eventCodec = StandardMethodCodec();

  late AndroidVpnRuntime runtime;

  Future<void> emitNativeState(Map<String, Object?> payload) async {
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
      AndroidVpnRuntime.stateEventChannelName,
      eventCodec.encodeSuccessEnvelope(payload),
      (_) {},
    );
  }

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel(AndroidVpnRuntime.stateEventChannelName),
      (MethodCall call) async => null,
    );
    runtime = AndroidVpnRuntime(
      methodChannel: methodChannel,
      stateEventChannel: eventChannel,
    );
  });

  tearDown(() async {
    await runtime.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel(AndroidVpnRuntime.stateEventChannelName),
      null,
    );
  });

  test('start invokes native start with profileId and configJson without fabricating connected state', () async {
    Map<Object?, Object?>? receivedArgs;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      if (call.method == AndroidVpnRuntime.methodStart) {
        receivedArgs = call.arguments as Map<Object?, Object?>?;
        return null;
      }
      return null;
    });

    await runtime.start(
      profileId: 'prof-1',
      configJson: '{"log":{"disabled":true}}',
    );

    expect(
      receivedArgs,
      equals(<String, String>{
        'profileId': 'prof-1',
        'configJson': '{"log":{"disabled":true}}',
      }),
    );
    // Must never fabricate connected; state stays disconnected until native emits an event.
    expect(runtime.currentState.status, EngineConnectionStatus.disconnected);
  });

  test('stateStream reflects real native state transitions and updates currentState', () async {
    final observed = <EngineConnectionState>[];
    final sub = runtime.stateStream.listen(observed.add);

    await emitNativeState(<String, Object?>{
      'status': 'connecting',
      'activeProfileId': 'prof-1',
      'errorCode': null,
      'updatedAtEpochMs': 1700000001000,
    });
    await emitNativeState(<String, Object?>{
      'status': 'connected',
      'activeProfileId': 'prof-1',
      'errorCode': null,
      'updatedAtEpochMs': 1700000002000,
    });
    await emitNativeState(<String, Object?>{
      'status': 'disconnecting',
      'activeProfileId': 'prof-1',
      'errorCode': null,
      'updatedAtEpochMs': 1700000003000,
    });
    await emitNativeState(<String, Object?>{
      'status': 'disconnected',
      'activeProfileId': null,
      'errorCode': null,
      'updatedAtEpochMs': 1700000004000,
    });

    await Future<void>.delayed(Duration.zero);

    expect(
      observed.map((s) => s.status).toList(),
      equals(<EngineConnectionStatus>[
        EngineConnectionStatus.connecting,
        EngineConnectionStatus.connected,
        EngineConnectionStatus.disconnecting,
        EngineConnectionStatus.disconnected,
      ]),
    );
    expect(observed[1].activeProfileId, 'prof-1');
    expect(runtime.currentState.status, EngineConnectionStatus.disconnected);
    expect(runtime.currentState.activeProfileId, isNull);

    await sub.cancel();
  });

  test('maps VPN_PERMISSION_DENIED to runtimeStartFailed with field permission and zero leakage', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      throw PlatformException(
        code: AndroidVpnRuntime.nativeErrorPermissionDenied,
        message: 'secret-raw-permission-text',
      );
    });

    await expectLater(
      runtime.start(
        profileId: 'prof-1',
        configJson: '{"log":{"disabled":true}}',
      ),
      throwsA(
        predicate<EngineException>(
          (e) =>
              e.code == EngineErrorCode.runtimeStartFailed &&
              e.field == 'permission' &&
              !e.toString().contains('secret-raw-permission-text'),
        ),
      ),
    );
  });

  test('rejects empty profileId or configJson locally before calling platform channel', () async {
    var invoked = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      invoked = true;
      return null;
    });

    await expectLater(
      runtime.start(profileId: '   ', configJson: '{"log":{"disabled":true}}'),
      throwsA(
        const EngineException(
          EngineErrorCode.invalidConfig,
          field: 'profileId',
        ),
      ),
    );
    await expectLater(
      runtime.start(profileId: 'prof-1', configJson: '   '),
      throwsA(
        const EngineException(
          EngineErrorCode.invalidConfig,
          field: 'config',
        ),
      ),
    );
    expect(invoked, isFalse);
  });

  test('maps native INVALID_CONFIG and generic start errors to standardized EngineException', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      throw PlatformException(
        code: AndroidVpnRuntime.nativeErrorInvalidConfig,
        message: 'raw-config-secret',
      );
    });

    await expectLater(
      runtime.start(profileId: 'prof-1', configJson: '{}'),
      throwsA(
        predicate<EngineException>(
          (e) =>
              e.code == EngineErrorCode.invalidConfig &&
              e.field == 'config' &&
              !e.toString().contains('raw-config-secret'),
        ),
      ),
    );

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      throw PlatformException(
        code: AndroidVpnRuntime.nativeErrorRuntimeStartFailed,
        message: 'raw-native-error-secret',
      );
    });

    await expectLater(
      runtime.start(profileId: 'prof-1', configJson: '{}'),
      throwsA(
        predicate<EngineException>(
          (e) =>
              e.code == EngineErrorCode.runtimeStartFailed &&
              e.field == 'runtime' &&
              !e.toString().contains('raw-native-error-secret'),
        ),
      ),
    );
  });

  test('stop invokes native stop and maps failures to runtimeStopFailed without leakage', () async {
    var stopCalled = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      if (call.method == AndroidVpnRuntime.methodStop) {
        stopCalled = true;
        return null;
      }
      return null;
    });

    await runtime.stop();
    expect(stopCalled, isTrue);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      throw PlatformException(
        code: AndroidVpnRuntime.nativeErrorRuntimeStopFailed,
        message: 'raw-stop-secret',
      );
    });

    await expectLater(
      runtime.stop(),
      throwsA(
        predicate<EngineException>(
          (e) =>
              e.code == EngineErrorCode.runtimeStopFailed &&
              e.field == 'runtime' &&
              !e.toString().contains('raw-stop-secret'),
        ),
      ),
    );
  });

  test('syncState fetches real native state including error code and updates currentState', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(methodChannel, (MethodCall call) async {
      if (call.method == AndroidVpnRuntime.methodGetState) {
        return <String, Object?>{
          'status': 'error',
          'activeProfileId': 'prof-err',
          'errorCode': 'runtimeStartFailed',
          'updatedAtEpochMs': 1700000005000,
        };
      }
      return null;
    });

    final synced = await runtime.syncState();
    expect(synced.status, EngineConnectionStatus.error);
    expect(synced.activeProfileId, 'prof-err');
    expect(synced.errorCode, EngineErrorCode.runtimeStartFailed);
    expect(runtime.currentState, equals(synced));
  });

  test('rejects start and stop after dispose', () async {
    await runtime.dispose();

    await expectLater(
      runtime.start(
        profileId: 'prof-1',
        configJson: '{"log":{"disabled":true}}',
      ),
      throwsA(
        const EngineException(
          EngineErrorCode.runtimeStartFailed,
          field: 'runtime',
        ),
      ),
    );
    await expectLater(
      runtime.stop(),
      throwsA(
        const EngineException(
          EngineErrorCode.runtimeStopFailed,
          field: 'runtime',
        ),
      ),
    );
  });
}