import 'package:elaraby_app/core/windows_dpapi_key_wrapper.dart';
import 'package:elaraby_app/core/windows_storage_paths.dart';
import 'package:elaraby_engine/models/models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const dpapiChannel = MethodChannel(WindowsDpapiKeyWrapper.channelName);
  const storageChannel = MethodChannel(WindowsStoragePathResolver.channelName);

  late WindowsDpapiKeyWrapper wrapper;
  late WindowsStoragePathResolver storageResolver;

  setUp(() {
    wrapper = WindowsDpapiKeyWrapper(channel: dpapiChannel);
    storageResolver = const WindowsStoragePathResolver(channel: storageChannel);
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(dpapiChannel, null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(storageChannel, null);
  });

  group('WindowsDpapiKeyWrapper', () {
    test('wraps and unwraps a 32-byte key through the DPAPI channel', () async {
      final rawKey = Uint8List.fromList(List<int>.generate(32, (i) => i + 10));
      final fakeWrapped = Uint8List.fromList(<int>[0x01, 0xAA, 0xBB, 0xCC]);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(dpapiChannel, (MethodCall call) async {
        if (call.method == WindowsDpapiKeyWrapper.methodWrapKey) {
          expect(call.arguments, equals(rawKey));
          return fakeWrapped;
        }
        if (call.method == WindowsDpapiKeyWrapper.methodUnwrapKey) {
          expect(call.arguments, equals(fakeWrapped));
          return rawKey;
        }
        return null;
      });

      final wrapped = await wrapper.wrapKey(rawKey);
      expect(wrapped, equals(fakeWrapped));

      final unwrapped = await wrapper.unwrapKey(wrapped);
      expect(unwrapped, equals(rawKey));
    });

    test('rejects invalid key length locally before calling channel', () async {
      var channelCalled = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(dpapiChannel, (MethodCall call) async {
        channelCalled = true;
        return null;
      });

      await expectLater(
        wrapper.wrapKey(Uint8List(16)),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.invalidStorageKey,
          ),
        ),
      );
      expect(channelCalled, isFalse);
    });

    test('rejects empty wrapped payload locally before calling channel', () async {
      var channelCalled = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(dpapiChannel, (MethodCall call) async {
        channelCalled = true;
        return null;
      });

      await expectLater(
        wrapper.unwrapKey(Uint8List(0)),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.storageDecryptionFailed,
          ),
        ),
      );
      expect(channelCalled, isFalse);
    });

    test('maps wrap failure to storageWriteFailed without leaking raw message', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(dpapiChannel, (MethodCall call) async {
        throw PlatformException(
          code: WindowsDpapiKeyWrapper.nativeErrorKeyWrapFailed,
          message: 'SENSITIVE_WIN32_DETAIL',
        );
      });

      await expectLater(
        wrapper.wrapKey(Uint8List(32)),
        throwsA(
          isA<EngineException>()
              .having((e) => e.code, 'code', EngineErrorCode.storageWriteFailed)
              .having(
                (e) => e.toString(),
                'toString',
                isNot(contains('SENSITIVE_WIN32_DETAIL')),
              ),
        ),
      );
    });

    test('maps unwrap failure and invalid length to storageDecryptionFailed', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(dpapiChannel, (MethodCall call) async {
        throw PlatformException(
          code: WindowsDpapiKeyWrapper.nativeErrorKeyUnwrapFailed,
          message: 'RAW_DPAPI_ERROR',
        );
      });

      await expectLater(
        wrapper.unwrapKey(Uint8List.fromList(<int>[0x01, 0x02])),
        throwsA(
          isA<EngineException>()
              .having(
                (e) => e.code,
                'code',
                EngineErrorCode.storageDecryptionFailed,
              )
              .having(
                (e) => e.toString(),
                'toString',
                isNot(contains('RAW_DPAPI_ERROR')),
              ),
        ),
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(dpapiChannel, (MethodCall call) async {
        return Uint8List(12);
      });

      await expectLater(
        wrapper.unwrapKey(Uint8List.fromList(<int>[0x01, 0x02])),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.storageDecryptionFailed,
          ),
        ),
      );
    });

    test('maps MissingPluginException cleanly without leakage', () async {
      await expectLater(
        wrapper.wrapKey(Uint8List(32)),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.storageWriteFailed,
          ),
        ),
      );

      await expectLater(
        wrapper.unwrapKey(Uint8List.fromList(<int>[0x01, 0x02])),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.storageDecryptionFailed,
          ),
        ),
      );
    });
  });

  group('WindowsStoragePathResolver', () {
    test('resolves expected storage files under native base directory', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(storageChannel, (MethodCall call) async {
        expect(
          call.method,
          WindowsStoragePathResolver.methodGetAppStorageDir,
        );
        return r'C:\Users\tester\AppData\Local\ELARABY VPN';
      });

      final paths = await storageResolver.resolve();
      expect(paths.vaultFilePath, endsWith('vault.enc'));
      expect(paths.wrappedKeyFilePath, endsWith('vault.key'));
      expect(paths.localeFilePath, endsWith('locale.json'));
      expect(paths.themeFilePath, endsWith('theme.txt'));
      expect(paths.deviceIdFilePath, endsWith('device_id.enc'));
    });

    test('fails closed with storageReadFailed on empty or missing channel', () async {
      await expectLater(
        storageResolver.resolve(),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.storageReadFailed,
          ),
        ),
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(storageChannel, (MethodCall call) async {
        return '   ';
      });

      await expectLater(
        storageResolver.resolve(),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.storageReadFailed,
          ),
        ),
      );
    });
  });
}
