import 'dart:typed_data';

import '../models/models.dart';

/// Required length in bytes for the AES-256 data encryption key (DEK).
const int kStorageKeyLengthBytes = 32;

/// Platform-implemented key wrapper interface.
///
/// - On Android: wraps/unwraps the 32-byte DEK using a key inside Android Keystore.
/// - On Windows: wraps/unwraps the 32-byte DEK using Windows DPAPI.
/// - In unit tests: an in-memory wrapper inside `engine/test/`.
abstract interface class StorageKeyWrapper {
  Future<Uint8List> wrapKey(Uint8List rawKey);

  Future<Uint8List> unwrapKey(Uint8List wrappedKey);
}

/// Validates that a raw storage key is exactly 32 bytes (256 bits).
void validateStorageKeyLength(List<int> keyBytes) {
  if (keyBytes.length != kStorageKeyLengthBytes) {
    throw const EngineException(
      EngineErrorCode.invalidStorageKey,
      field: 'key',
    );
  }
}