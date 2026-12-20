import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/storage/storage.dart';
import 'package:flutter/services.dart';

/// Dart bridge to the native AndroidKeyStore wrapper over [MethodChannel].
class AndroidKeystoreKeyWrapper implements StorageKeyWrapper {
  AndroidKeystoreKeyWrapper({
    MethodChannel? channel,
  }) : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'com.elaraby.vpn/keystore';
  static const String methodWrapKey = 'wrapKey';
  static const String methodUnwrapKey = 'unwrapKey';

  static const String nativeErrorInvalidKeyLength = 'INVALID_KEY_LENGTH';
  static const String nativeErrorKeyWrapFailed = 'KEY_WRAP_FAILED';
  static const String nativeErrorKeyUnwrapFailed = 'KEY_UNWRAP_FAILED';
  static const String nativeErrorKeyInvalidated = 'KEY_INVALIDATED';

  final MethodChannel _channel;

  @override
  Future<Uint8List> wrapKey(Uint8List rawKey) async {
    validateStorageKeyLength(rawKey);

    try {
      final wrapped = await _channel.invokeMethod<Uint8List>(
        methodWrapKey,
        rawKey,
      );
      if (wrapped == null || wrapped.isEmpty) {
        throw const EngineException(
          EngineErrorCode.storageWriteFailed,
          field: 'key',
        );
      }
      return wrapped;
    } on EngineException {
      rethrow;
    } on PlatformException catch (e) {
      throw _mapWrapError(e.code);
    } on MissingPluginException {
      throw const EngineException(
        EngineErrorCode.storageWriteFailed,
        field: 'key',
      );
    } catch (_) {
      throw const EngineException(
        EngineErrorCode.storageWriteFailed,
        field: 'key',
      );
    }
  }

  @override
  Future<Uint8List> unwrapKey(Uint8List wrappedKey) async {
    if (wrappedKey.isEmpty) {
      throw const EngineException(
        EngineErrorCode.storageDecryptionFailed,
        field: 'key',
      );
    }

    try {
      final unwrapped = await _channel.invokeMethod<Uint8List>(
        methodUnwrapKey,
        wrappedKey,
      );
      if (unwrapped == null) {
        throw const EngineException(
          EngineErrorCode.storageDecryptionFailed,
          field: 'key',
        );
      }

      try {
        validateStorageKeyLength(unwrapped);
      } on EngineException {
        throw const EngineException(
          EngineErrorCode.storageDecryptionFailed,
          field: 'key',
        );
      }

      return unwrapped;
    } on EngineException {
      rethrow;
    } on PlatformException catch (e) {
      throw _mapUnwrapError(e.code);
    } on MissingPluginException {
      throw const EngineException(
        EngineErrorCode.storageDecryptionFailed,
        field: 'key',
      );
    } catch (_) {
      throw const EngineException(
        EngineErrorCode.storageDecryptionFailed,
        field: 'key',
      );
    }
  }

  EngineException _mapWrapError(String nativeCode) {
    if (nativeCode == nativeErrorInvalidKeyLength) {
      return const EngineException(
        EngineErrorCode.invalidStorageKey,
        field: 'key',
      );
    }
    if (nativeCode == nativeErrorKeyInvalidated) {
      return const EngineException(
        EngineErrorCode.storageDecryptionFailed,
        field: 'key',
      );
    }
    return const EngineException(
      EngineErrorCode.storageWriteFailed,
      field: 'key',
    );
  }

  EngineException _mapUnwrapError(String nativeCode) {
    if (nativeCode == nativeErrorInvalidKeyLength) {
      return const EngineException(
        EngineErrorCode.invalidStorageKey,
        field: 'key',
      );
    }
    return const EngineException(
      EngineErrorCode.storageDecryptionFailed,
      field: 'key',
    );
  }
}