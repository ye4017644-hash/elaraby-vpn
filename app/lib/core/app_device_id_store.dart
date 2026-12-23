import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/storage/storage.dart';

/// Persisted app-scoped device identifier and explicit opt-in consent state
/// for subscription `x-hwid` requests.
///
/// Security invariants:
/// - Generated strictly via cryptographic randomness (no IMEI, Android ID, or
///   copied third-party identifiers).
/// - [toString] never exposes [deviceId].
class AppDeviceIdState {
  const AppDeviceIdState({
    required this.deviceId,
    required this.sendWithSubscriptions,
  });

  final String deviceId;
  final bool sendWithSubscriptions;

  AppDeviceIdState copyWith({String? deviceId, bool? sendWithSubscriptions}) {
    return AppDeviceIdState(
      deviceId: deviceId ?? this.deviceId,
      sendWithSubscriptions:
          sendWithSubscriptions ?? this.sendWithSubscriptions,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is AppDeviceIdState &&
        other.deviceId == deviceId &&
        other.sendWithSubscriptions == sendWithSubscriptions;
  }

  @override
  int get hashCode => Object.hash(deviceId, sendWithSubscriptions);

  @override
  String toString() =>
      'AppDeviceIdState(sendWithSubscriptions: $sendWithSubscriptions)';
}

/// Encrypted local store for ELARABY VPN's app-scoped random device ID and
/// opt-in `x-hwid` consent toggle.
///
/// Storage invariants:
/// - Uses the same AES-256-GCM envelope ([EncryptedPayloadCipher]) and
///   platform-wrapped DEK ([StorageKeyManager]) as the encrypted vault.
/// - Payload domain separation is enforced via the authenticated JSON `type`
///   field (`elaraby_device_id`) and `schemaVersion`, since
///   [EncryptedPayloadCipher] uses a fixed internal envelope AAD.
/// - Never calls [StorageKeyManager.getOrCreateKey] when [hasExistingVault]
///   reports that `vault.enc` already exists on disk; uses
///   [StorageKeyManager.getExistingKey] instead so a missing wrapped key never
///   generates a mismatched DEK that would orphan the existing vault.
/// - Defaults to `sendWithSubscriptions = false` (explicit opt-in).
class AppDeviceIdStore {
  AppDeviceIdStore({
    required AtomicFileStore store,
    required StorageKeyManager keyManager,
    Future<bool> Function()? hasExistingVault,
    EncryptedPayloadCipher? cipher,
    Random? random,
  }) : _store = store,
       _keyManager = keyManager,
       _hasExistingVault = hasExistingVault,
       _cipher = cipher ?? EncryptedPayloadCipher(),
       _random = random ?? Random.secure();

  static const int currentSchemaVersion = 1;
  static const String _recordType = 'elaraby_device_id';
  static const int _deviceIdByteLength = 16;
  static final RegExp _hexIdPattern = RegExp(r'^[0-9a-f]{32}$');

  final AtomicFileStore _store;
  final StorageKeyManager _keyManager;
  final Future<bool> Function()? _hasExistingVault;
  final EncryptedPayloadCipher _cipher;
  final Random _random;

  /// Loads the encrypted device ID state from disk.
  ///
  /// On first run (when no file exists yet), generates a fresh random app-scoped
  /// device ID with `sendWithSubscriptions = false`, encrypts it, and saves it
  /// atomically to disk. If an existing vault is present without a wrapped key,
  /// fails closed with `EngineErrorCode.invalidStorageKey` without creating a
  /// new key.
  Future<AppDeviceIdState> load() async {
    final encryptedBytes = await _store.readBytes();
    if (encryptedBytes == null) {
      final initial = AppDeviceIdState(
        deviceId: _generateDeviceId(),
        sendWithSubscriptions: false,
      );
      await _save(initial);
      return initial;
    }

    final key = await _keyManager.getExistingKey();
    final plaintextBytes = await _cipher.decrypt(encryptedBytes, key: key);
    return _decodePlaintext(plaintextBytes);
  }

  /// Updates the explicit opt-in consent flag while preserving the existing
  /// device ID.
  Future<AppDeviceIdState> setSendWithSubscriptions(bool enabled) async {
    final current = await load();
    if (current.sendWithSubscriptions == enabled) {
      return current;
    }
    final updated = current.copyWith(sendWithSubscriptions: enabled);
    await _save(updated);
    return updated;
  }

  /// Generates and persists a brand-new random device ID while preserving the
  /// current consent flag.
  Future<AppDeviceIdState> resetDeviceId() async {
    final current = await load();
    var nextId = _generateDeviceId();
    while (nextId == current.deviceId) {
      nextId = _generateDeviceId();
    }
    final updated = current.copyWith(deviceId: nextId);
    await _save(updated);
    return updated;
  }

  Future<void> _save(AppDeviceIdState state) async {
    final key = await _resolveKeyForWrite();
    final payload = <String, dynamic>{
      'schemaVersion': currentSchemaVersion,
      'type': _recordType,
      'deviceId': state.deviceId,
      'sendWithSubscriptions': state.sendWithSubscriptions,
    };
    final plaintext = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
    final encrypted = await _cipher.encrypt(plaintext, key: key);
    await _store.writeBytes(encrypted);
  }

  Future<Uint8List> _resolveKeyForWrite() async {
    final hasVault = await _hasExistingVault?.call() ?? false;
    if (hasVault) {
      return _keyManager.getExistingKey();
    }
    return _keyManager.getOrCreateKey();
  }

  AppDeviceIdState _decodePlaintext(Uint8List plaintextBytes) {
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(plaintextBytes));
    } catch (_) {
      throw const EngineException(
        EngineErrorCode.storageCorrupted,
        field: 'deviceId',
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw const EngineException(
        EngineErrorCode.storageCorrupted,
        field: 'deviceId',
      );
    }

    final version = decoded['schemaVersion'];
    final type = decoded['type'];
    final deviceId = decoded['deviceId'];
    final sendWithSubscriptions = decoded['sendWithSubscriptions'];

    if (version is! int ||
        version != currentSchemaVersion ||
        type is! String ||
        type != _recordType ||
        deviceId is! String ||
        !_hexIdPattern.hasMatch(deviceId) ||
        sendWithSubscriptions is! bool) {
      throw const EngineException(
        EngineErrorCode.storageCorrupted,
        field: 'deviceId',
      );
    }

    return AppDeviceIdState(
      deviceId: deviceId,
      sendWithSubscriptions: sendWithSubscriptions,
    );
  }

  String _generateDeviceId() {
    final buffer = StringBuffer();
    for (var i = 0; i < _deviceIdByteLength; i++) {
      buffer.write(_random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }
}
