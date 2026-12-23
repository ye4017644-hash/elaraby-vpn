import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:elaraby_app/core/app_device_id_store.dart';
import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/storage/storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('elaraby_device_id_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  String pathOf(String name) => '${tempDir.path}${Platform.pathSeparator}$name';

  StorageKeyManager buildKeyManager() {
    return StorageKeyManager(
      wrappedKeyStore: AtomicFileStore(pathOf('vault.key')),
      keyWrapper: _FakeKeyWrapper(),
    );
  }

  group('AppDeviceIdStore', () {
    test('first load generates 32-char lowercase hex ID with opt-in disabled, encrypts on disk without plaintext leakage, and persists across reloads', () async {
      final keyManager = buildKeyManager();
      final deviceIdFilePath = pathOf('device_id.enc');
      final store = AppDeviceIdStore(
        store: AtomicFileStore(deviceIdFilePath),
        keyManager: keyManager,
      );

      final initial = await store.load();

      expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(initial.deviceId), isTrue);
      expect(initial.sendWithSubscriptions, isFalse);
      expect(initial.toString(), isNot(contains(initial.deviceId)));

      final rawDiskBytes = await File(deviceIdFilePath).readAsBytes();
      final rawDiskText = utf8.decode(rawDiskBytes, allowMalformed: true);
      expect(rawDiskText, contains('AES-256-GCM'));
      expect(rawDiskText, isNot(contains(initial.deviceId)));
      expect(rawDiskText, isNot(contains('elaraby_device_id')));
      expect(rawDiskText, isNot(contains('sendWithSubscriptions')));

      final reloadedStore = AppDeviceIdStore(
        store: AtomicFileStore(deviceIdFilePath),
        keyManager: buildKeyManager(),
      );
      final reloaded = await reloadedStore.load();

      expect(reloaded, equals(initial));
    });

    test('setSendWithSubscriptions persists opt-in consent while keeping deviceId unchanged', () async {
      final deviceIdFilePath = pathOf('device_id.enc');
      final store = AppDeviceIdStore(
        store: AtomicFileStore(deviceIdFilePath),
        keyManager: buildKeyManager(),
      );

      final initial = await store.load();
      expect(initial.sendWithSubscriptions, isFalse);

      final enabled = await store.setSendWithSubscriptions(true);
      expect(enabled.deviceId, initial.deviceId);
      expect(enabled.sendWithSubscriptions, isTrue);

      final reloadedAfterEnable = await AppDeviceIdStore(
        store: AtomicFileStore(deviceIdFilePath),
        keyManager: buildKeyManager(),
      ).load();
      expect(reloadedAfterEnable.deviceId, initial.deviceId);
      expect(reloadedAfterEnable.sendWithSubscriptions, isTrue);

      final disabled = await store.setSendWithSubscriptions(false);
      expect(disabled.deviceId, initial.deviceId);
      expect(disabled.sendWithSubscriptions, isFalse);
    });

    test('resetDeviceId generates a new random ID while preserving consent flag across reloads', () async {
      final deviceIdFilePath = pathOf('device_id.enc');
      final store = AppDeviceIdStore(
        store: AtomicFileStore(deviceIdFilePath),
        keyManager: buildKeyManager(),
      );

      final initial = await store.load();
      await store.setSendWithSubscriptions(true);

      final reset = await store.resetDeviceId();
      expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(reset.deviceId), isTrue);
      expect(reset.deviceId, isNot(initial.deviceId));
      expect(reset.sendWithSubscriptions, isTrue);

      final reloaded = await AppDeviceIdStore(
        store: AtomicFileStore(deviceIdFilePath),
        keyManager: buildKeyManager(),
      ).load();
      expect(reloaded, equals(reset));
    });

    test('fails closed with invalidStorageKey without creating vault.key or device_id.enc when vault.enc already exists and wrapped key is missing', () async {
      final vaultFile = File(pathOf('vault.enc'));
      await vaultFile.writeAsBytes(utf8.encode('existing-encrypted-vault'));

      final keyFile = File(pathOf('vault.key'));
      final deviceIdFile = File(pathOf('device_id.enc'));
      final vaultStore = AtomicFileStore(vaultFile.path);

      final store = AppDeviceIdStore(
        store: AtomicFileStore(deviceIdFile.path),
        keyManager: buildKeyManager(),
        hasExistingVault: vaultStore.exists,
      );

      await expectLater(
        store.load(),
        throwsA(
          isA<EngineException>().having(
            (EngineException e) => e.code,
            'code',
            EngineErrorCode.invalidStorageKey,
          ),
        ),
      );

      expect(await keyFile.exists(), isFalse);
      expect(await deviceIdFile.exists(), isFalse);
    });

    test('rejects valid encrypted payload of another type due to domain separation check', () async {
      final keyManager = buildKeyManager();
      final key = await keyManager.getOrCreateKey();
      final cipher = EncryptedPayloadCipher();

      final wrongTypePayload = Uint8List.fromList(
        utf8.encode(
          jsonEncode(<String, dynamic>{
            'schemaVersion': 1,
            'type': 'vault_snapshot',
            'profiles': <dynamic>[],
            'subscriptions': <dynamic>[],
          }),
        ),
      );
      final encrypted = await cipher.encrypt(wrongTypePayload, key: key);

      final deviceIdStore = AtomicFileStore(pathOf('device_id.enc'));
      await deviceIdStore.writeBytes(encrypted);

      final store = AppDeviceIdStore(
        store: deviceIdStore,
        keyManager: keyManager,
      );

      await expectLater(
        store.load(),
        throwsA(
          isA<EngineException>().having(
            (EngineException e) => e.code,
            'code',
            EngineErrorCode.storageCorrupted,
          ),
        ),
      );
    });

    test('rejects corrupt envelope bytes with storageCorrupted and tampered ciphertext with storageDecryptionFailed', () async {
      final deviceIdFilePath = pathOf('device_id.enc');
      final store = AppDeviceIdStore(
        store: AtomicFileStore(deviceIdFilePath),
        keyManager: buildKeyManager(),
      );

      await store.load();

      final envelopeMap = jsonDecode(
        await File(deviceIdFilePath).readAsString(),
      ) as Map<String, dynamic>;
      final ciphertext = base64Decode(envelopeMap['ciphertext'] as String);
      ciphertext[0] = ciphertext[0] ^ 0xFF;
      envelopeMap['ciphertext'] = base64Encode(ciphertext);
      await File(deviceIdFilePath).writeAsString(jsonEncode(envelopeMap));

      await expectLater(
        store.load(),
        throwsA(
          isA<EngineException>().having(
            (EngineException e) => e.code,
            'code',
            EngineErrorCode.storageDecryptionFailed,
          ),
        ),
      );

      await File(deviceIdFilePath).writeAsString('not-a-valid-envelope');

      await expectLater(
        store.load(),
        throwsA(
          isA<EngineException>().having(
            (EngineException e) => e.code,
            'code',
            EngineErrorCode.storageCorrupted,
          ),
        ),
      );
    });
  });
}

class _FakeKeyWrapper implements StorageKeyWrapper {
  @override
  Future<Uint8List> wrapKey(Uint8List rawKey) async {
    validateStorageKeyLength(rawKey);
    return Uint8List.fromList(
      rawKey.map((int b) => b ^ 0x5A).toList(growable: false),
    );
  }

  @override
  Future<Uint8List> unwrapKey(Uint8List wrappedKey) async {
    validateStorageKeyLength(wrappedKey);
    return Uint8List.fromList(
      wrappedKey.map((int b) => b ^ 0x5A).toList(growable: false),
    );
  }
}
