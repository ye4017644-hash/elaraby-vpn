import 'dart:math';
import 'dart:typed_data';

import '../models/models.dart';
import 'atomic_file_store.dart';
import 'storage_key_wrapper.dart';

/// Manages creation and retrieval of the 32-byte data encryption key (DEK).
///
/// Only the platform-wrapped key bytes are ever written to disk.
/// The raw DEK exists only in memory.
class StorageKeyManager {
  StorageKeyManager({
    required AtomicFileStore wrappedKeyStore,
    required StorageKeyWrapper keyWrapper,
  })  : _wrappedKeyStore = wrappedKeyStore,
        _keyWrapper = keyWrapper,
        _random = Random.secure();

  final AtomicFileStore _wrappedKeyStore;
  final StorageKeyWrapper _keyWrapper;
  final Random _random;

  Uint8List? _cachedKey;
  Future<Uint8List>? _inFlight;

  /// Retrieves and unwraps an existing DEK only.
  /// Throws `invalidStorageKey` without creating any key file if the wrapped key is missing.
  Future<Uint8List> getExistingKey() async {
    final cached = _cachedKey;
    if (cached != null) {
      return Uint8List.fromList(cached);
    }

    final key = await _loadExistingKey();
    _cachedKey = Uint8List.fromList(key);
    return Uint8List.fromList(key);
  }

  /// Retrieves and unwraps the existing DEK, or creates and wraps a new one on first run.
  /// Deduplicates concurrent calls, caches the key in memory after first success,
  /// and never deletes or overwrites an existing wrapped key file on error.
  Future<Uint8List> getOrCreateKey() async {
    final cached = _cachedKey;
    if (cached != null) {
      return Uint8List.fromList(cached);
    }

    final existingFuture = _inFlight;
    if (existingFuture != null) {
      final key = await existingFuture;
      return Uint8List.fromList(key);
    }

    final future = _loadOrCreateKey();
    _inFlight = future;
    try {
      final key = await future;
      _cachedKey = Uint8List.fromList(key);
      return Uint8List.fromList(key);
    } finally {
      if (identical(_inFlight, future)) {
        _inFlight = null;
      }
    }
  }

  Future<Uint8List> _loadExistingKey() async {
    final existingWrapped = await _wrappedKeyStore.readBytes();
    if (existingWrapped == null) {
      throw const EngineException(
        EngineErrorCode.invalidStorageKey,
        field: 'key',
      );
    }
    return _unwrapExisting(existingWrapped);
  }

  Future<Uint8List> _loadOrCreateKey() async {
    final existingWrapped = await _wrappedKeyStore.readBytes();
    if (existingWrapped != null) {
      return _unwrapExisting(existingWrapped);
    }

    final rawKey = Uint8List.fromList(
      List<int>.generate(
        kStorageKeyLengthBytes,
        (_) => _random.nextInt(256),
        growable: false,
      ),
    );

    final Uint8List wrappedKey;
    try {
      wrappedKey = await _keyWrapper.wrapKey(rawKey);
    } on EngineException {
      rethrow;
    } catch (_) {
      throw const EngineException(
        EngineErrorCode.invalidStorageKey,
        field: 'key',
      );
    }

    if (wrappedKey.isEmpty) {
      throw const EngineException(
        EngineErrorCode.invalidStorageKey,
        field: 'key',
      );
    }

    await _wrappedKeyStore.writeBytes(wrappedKey);
    return rawKey;
  }

  Future<Uint8List> _unwrapExisting(Uint8List existingWrapped) async {
    if (existingWrapped.isEmpty) {
      throw const EngineException(
        EngineErrorCode.storageCorrupted,
        field: 'key',
      );
    }

    final Uint8List rawKey;
    try {
      rawKey = await _keyWrapper.unwrapKey(existingWrapped);
    } on EngineException {
      rethrow;
    } catch (_) {
      throw const EngineException(
        EngineErrorCode.invalidStorageKey,
        field: 'key',
      );
    }

    validateStorageKeyLength(rawKey);
    return Uint8List.fromList(rawKey);
  }
}