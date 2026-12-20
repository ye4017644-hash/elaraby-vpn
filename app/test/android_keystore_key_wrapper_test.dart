
import 'package:elaraby_app/core/android_keystore_key_wrapper.dart';
import 'package:elaraby_engine/models/models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(AndroidKeystoreKeyWrapper.channelName);
  late AndroidKeystoreKeyWrapper wrapper;

  setUp(() {
    wrapper = AndroidKeystoreKeyWrapper(channel: channel);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('wraps and unwraps a 32-byte key through the platform channel', () async {
    final rawKey = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
    final fakeWrapped = Uint8List.fromList(<int>[0x01, 0x0C, ...rawKey]);
    final calls = <String>[];

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      calls.add(call.method);
      if (call.method == AndroidKeystoreKeyWrapper.methodWrapKey) {
        expect(call.arguments, equals(rawKey));
        return fakeWrapped;
      }
      if (call.method == AndroidKeystoreKeyWrapper.methodUnwrapKey) {
        expect(call.arguments, equals(fakeWrapped));
        return rawKey;
      }
      return null;
    });

    final wrapped = await wrapper.wrapKey(rawKey);
    expect(wrapped, equals(fakeWrapped));

    final unwrapped = await wrapper.unwrapKey(wrapped);
    expect(unwrapped, equals(rawKey));
    expect(calls, equals(<String>['wrapKey', 'unwrapKey']));
  });

  test('rejects invalid key length locally before calling platform channel', () async {
    var invoked = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      invoked = true;
      return Uint8List(0);
    });

    final shortKey = Uint8List(16);
    await expectLater(
      wrapper.wrapKey(shortKey),
      throwsA(
        const EngineException(
          EngineErrorCode.invalidStorageKey,
          field: 'key',
        ),
      ),
    );
    expect(invoked, isFalse);
  });

  test('rejects empty wrapped payload locally before calling platform channel', () async {
    var invoked = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      invoked = true;
      return Uint8List(32);
    });

    await expectLater(
      wrapper.unwrapKey(Uint8List(0)),
      throwsA(
        const EngineException(
          EngineErrorCode.storageDecryptionFailed,
          field: 'key',
        ),
      ),
    );
    expect(invoked, isFalse);
  });

  test('maps wrap failure to storageWriteFailed without leaking raw native message', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      throw PlatformException(
        code: AndroidKeystoreKeyWrapper.nativeErrorKeyWrapFailed,
        message: 'sensitive-keystore-detail-123',
      );
    });

    await expectLater(
      wrapper.wrapKey(Uint8List(32)),
      throwsA(
        predicate<EngineException>(
          (e) =>
              e.code == EngineErrorCode.storageWriteFailed &&
              e.field == 'key' &&
              !e.toString().contains('sensitive-keystore-detail-123'),
        ),
      ),
    );
  });

  test('maps invalidated key and unwrap failures to storageDecryptionFailed without leaking raw details', () async {
    for (final code in <String>[
      AndroidKeystoreKeyWrapper.nativeErrorKeyInvalidated,
      AndroidKeystoreKeyWrapper.nativeErrorKeyUnwrapFailed,
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        throw PlatformException(
          code: code,
          message: 'raw-secret-exception-text',
        );
      });

      await expectLater(
        wrapper.unwrapKey(Uint8List.fromList(<int>[1, 2, 3])),
        throwsA(
          predicate<EngineException>(
            (e) =>
                e.code == EngineErrorCode.storageDecryptionFailed &&
                e.field == 'key' &&
                !e.toString().contains('raw-secret-exception-text'),
          ),
        ),
      );
    }
  });

  test('rejects unwrapped key with invalid length as storageDecryptionFailed', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      return Uint8List(16);
    });

    await expectLater(
      wrapper.unwrapKey(Uint8List.fromList(<int>[1, 2, 3])),
      throwsA(
        const EngineException(
          EngineErrorCode.storageDecryptionFailed,
          field: 'key',
        ),
      ),
    );
  });

  test('maps MissingPluginException cleanly to standardized EngineException', () async {
    await expectLater(
      wrapper.wrapKey(Uint8List(32)),
      throwsA(
        const EngineException(
          EngineErrorCode.storageWriteFailed,
          field: 'key',
        ),
      ),
    );

    await expectLater(
      wrapper.unwrapKey(Uint8List.fromList(<int>[1, 2, 3])),
      throwsA(
        const EngineException(
          EngineErrorCode.storageDecryptionFailed,
          field: 'key',
        ),
      ),
    );
  });
}