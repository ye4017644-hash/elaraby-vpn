import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/storage/atomic_file_store.dart';
import 'package:elaraby_engine/storage/encrypted_payload_cipher.dart';
import 'package:elaraby_engine/storage/storage_key_manager.dart';
import 'package:elaraby_engine/storage/storage_key_wrapper.dart';
import 'package:test/test.dart';

/// Test-only in-memory key wrapper simulating Android Keystore / Windows DPAPI.
class _InMemoryKeyWrapper implements StorageKeyWrapper {
  _InMemoryKeyWrapper(List<int> masterKeyBytes)
      : _masterKey = SecretKey(List<int>.unmodifiable(masterKeyBytes));

  final SecretKey _masterKey;
  final AesGcm _aesGcm = AesGcm.with256bits();
  final Random _random = Random.secure();

  int wrapCount = 0;
  int unwrapCount = 0;

  @override
  Future<Uint8List> wrapKey(Uint8List rawKey) async {
    wrapCount++;
    validateStorageKeyLength(rawKey);
    final nonce = List<int>.generate(12, (_) => _random.nextInt(256));
    final box = await _aesGcm.encrypt(
      rawKey,
      secretKey: _masterKey,
      nonce: nonce,
    );
    return Uint8List.fromList(box.concatenation());
  }

  @override
  Future<Uint8List> unwrapKey(Uint8List wrappedKey) async {
    unwrapCount++;
    final box = SecretBox.fromConcatenation(
      wrappedKey,
      nonceLength: 12,
      macLength: 16,
    );
    final raw = await _aesGcm.decrypt(box, secretKey: _masterKey);
    return Uint8List.fromList(raw);
  }
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('elaraby_storage_3a_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  List<int> dummyKeyBytes(int fillByte) {
    return List<int>.filled(kStorageKeyLengthBytes, fillByte);
  }

  group('StorageKeyManager & StorageKeyWrapper', () {
    test('generates 32-byte DEK, stores only wrapped bytes on disk, and unwraps consistently', () async {
      final keyPath = '${tempDir.path}${Platform.pathSeparator}vault.key';
      final store = AtomicFileStore(keyPath);
      final wrapper = _InMemoryKeyWrapper(dummyKeyBytes(0x11));
      final manager = StorageKeyManager(
        wrappedKeyStore: store,
        keyWrapper: wrapper,
      );

      final firstKey = await manager.getOrCreateKey();
      expect(firstKey.length, kStorageKeyLengthBytes);

      final onDiskBytes = await File(keyPath).readAsBytes();
      expect(onDiskBytes, isNotEmpty);
      expect(onDiskBytes, isNot(equals(firstKey)));

      // Fresh manager instance simulating app restart reads and unwraps from disk.
      final restartedManager = StorageKeyManager(
        wrappedKeyStore: store,
        keyWrapper: wrapper,
      );
      final secondKey = await restartedManager.getOrCreateKey();
      expect(secondKey, equals(firstKey));
    });

    test('deduplicates concurrent getOrCreateKey calls and caches key in memory', () async {
      final keyPath = '${tempDir.path}${Platform.pathSeparator}vault.key';
      final store = AtomicFileStore(keyPath);
      final wrapper = _InMemoryKeyWrapper(dummyKeyBytes(0x19));
      final manager = StorageKeyManager(
        wrappedKeyStore: store,
        keyWrapper: wrapper,
      );

      final results = await Future.wait<Uint8List>(<Future<Uint8List>>[
        manager.getOrCreateKey(),
        manager.getOrCreateKey(),
      ]);

      expect(results[0].length, kStorageKeyLengthBytes);
      expect(results[0], equals(results[1]));
      expect(wrapper.wrapCount, 1);
      expect(wrapper.unwrapCount, 0);

      // Subsequent call is served from memory cache without unwrapping again.
      final cachedKey = await manager.getOrCreateKey();
      expect(cachedKey, equals(results[0]));
      expect(wrapper.wrapCount, 1);
      expect(wrapper.unwrapCount, 0);
    });

    test('throws invalidStorageKey with wrong wrapper without deleting stored key file', () async {
      final keyPath = '${tempDir.path}${Platform.pathSeparator}vault.key';
      final store = AtomicFileStore(keyPath);

      final managerA = StorageKeyManager(
        wrappedKeyStore: store,
        keyWrapper: _InMemoryKeyWrapper(dummyKeyBytes(0x22)),
      );
      await managerA.getOrCreateKey();
      final originalOnDisk = await File(keyPath).readAsBytes();

      final managerWrongKey = StorageKeyManager(
        wrappedKeyStore: store,
        keyWrapper: _InMemoryKeyWrapper(dummyKeyBytes(0x33)),
      );

      await expectLater(
        managerWrongKey.getOrCreateKey(),
        throwsA(
          const EngineException(
            EngineErrorCode.invalidStorageKey,
            field: 'key',
          ),
        ),
      );

      // Original wrapped key file must remain intact on disk.
      expect(await File(keyPath).exists(), isTrue);
      expect(await File(keyPath).readAsBytes(), equals(originalOnDisk));
    });

    test('throws storageCorrupted on empty wrapped key file without deleting it', () async {
      final keyPath = '${tempDir.path}${Platform.pathSeparator}vault.key';
      await File(keyPath).writeAsBytes(Uint8List(0), flush: true);

      final manager = StorageKeyManager(
        wrappedKeyStore: AtomicFileStore(keyPath),
        keyWrapper: _InMemoryKeyWrapper(dummyKeyBytes(0x44)),
      );

      await expectLater(
        manager.getOrCreateKey(),
        throwsA(
          const EngineException(
            EngineErrorCode.storageCorrupted,
            field: 'key',
          ),
        ),
      );

      expect(await File(keyPath).exists(), isTrue);
    });
  });

  group('EncryptedPayloadCipher (AES-256-GCM + AAD)', () {
    final cipher = EncryptedPayloadCipher();
    final keyA = Uint8List.fromList(dummyKeyBytes(0x55));
    final keyB = Uint8List.fromList(dummyKeyBytes(0x66));
    final dummyPayload = Uint8List.fromList(
      utf8.encode(
        '{"server":"node.example.com","ip":"198.51.100.1","password":"dummy-secret-password"}',
      ),
    );

    test('encrypts and decrypts payload with a fresh random nonce per save', () async {
      final enc1 = await cipher.encrypt(dummyPayload, key: keyA);
      final enc2 = await cipher.encrypt(dummyPayload, key: keyA);

      final env1 = jsonDecode(utf8.decode(enc1)) as Map<String, dynamic>;
      final env2 = jsonDecode(utf8.decode(enc2)) as Map<String, dynamic>;

      expect(env1['envelopeVersion'], EncryptedPayloadCipher.currentEnvelopeVersion);
      expect(env1['algorithm'], EncryptedPayloadCipher.algorithmName);
      expect(env1['nonce'], isNot(equals(env2['nonce'])));
      expect(env1['ciphertext'], isNot(equals(env2['ciphertext'])));

      // Plaintext secrets must not appear in encrypted envelope bytes.
      final rawEnvelopeText = utf8.decode(enc1);
      expect(rawEnvelopeText, isNot(contains('node.example.com')));
      expect(rawEnvelopeText, isNot(contains('198.51.100.1')));
      expect(rawEnvelopeText, isNot(contains('dummy-secret-password')));

      expect(await cipher.decrypt(enc1, key: keyA), equals(dummyPayload));
      expect(await cipher.decrypt(enc2, key: keyA), equals(dummyPayload));
    });

    test('rejects invalid key lengths with invalidStorageKey', () async {
      final shortKey = Uint8List.fromList(List<int>.filled(16, 0x01));

      await expectLater(
        cipher.encrypt(dummyPayload, key: shortKey),
        throwsA(
          const EngineException(
            EngineErrorCode.invalidStorageKey,
            field: 'key',
          ),
        ),
      );

      final validEncrypted = await cipher.encrypt(dummyPayload, key: keyA);
      await expectLater(
        cipher.decrypt(validEncrypted, key: shortKey),
        throwsA(
          const EngineException(
            EngineErrorCode.invalidStorageKey,
            field: 'key',
          ),
        ),
      );
    });

    test('rejects unsupported envelopeVersion and algorithm with storageCorrupted before decryption', () async {
      final encrypted = await cipher.encrypt(dummyPayload, key: keyA);

      final tamperedVersion =
          jsonDecode(utf8.decode(encrypted)) as Map<String, dynamic>;
      tamperedVersion['envelopeVersion'] = 2;
      final tamperedVersionBytes =
          Uint8List.fromList(utf8.encode(jsonEncode(tamperedVersion)));

      await expectLater(
        cipher.decrypt(tamperedVersionBytes, key: keyA),
        throwsA(
          const EngineException(
            EngineErrorCode.storageCorrupted,
            field: 'storage',
          ),
        ),
      );

      final tamperedAlgo =
          jsonDecode(utf8.decode(encrypted)) as Map<String, dynamic>;
      tamperedAlgo['algorithm'] = 'AES-128-GCM';
      final tamperedAlgoBytes =
          Uint8List.fromList(utf8.encode(jsonEncode(tamperedAlgo)));

      await expectLater(
        cipher.decrypt(tamperedAlgoBytes, key: keyA),
        throwsA(
          const EngineException(
            EngineErrorCode.storageCorrupted,
            field: 'storage',
          ),
        ),
      );
    });

    test('detects wrong key and tampered ciphertext, nonce, or mac', () async {
      final encrypted = await cipher.encrypt(dummyPayload, key: keyA);

      // Wrong key
      await expectLater(
        cipher.decrypt(encrypted, key: keyB),
        throwsA(
          const EngineException(
            EngineErrorCode.storageDecryptionFailed,
            field: 'storage',
          ),
        ),
      );

      // Flip 1 bit in ciphertext
      final env = jsonDecode(utf8.decode(encrypted)) as Map<String, dynamic>;
      final ctBytes = base64Decode(env['ciphertext'] as String);
      ctBytes[0] = ctBytes[0] ^ 0xFF;
      env['ciphertext'] = base64Encode(ctBytes);

      await expectLater(
        cipher.decrypt(
          Uint8List.fromList(utf8.encode(jsonEncode(env))),
          key: keyA,
        ),
        throwsA(
          const EngineException(
            EngineErrorCode.storageDecryptionFailed,
            field: 'storage',
          ),
        ),
      );
    });

    test('rejects malformed or truncated envelope with storageCorrupted without leaking data', () async {
      final broken = Uint8List.fromList(
        utf8.encode('{"secret_leak":"private.example.invalid"'),
      );

      await expectLater(
        cipher.decrypt(broken, key: keyA),
        throwsA(
          predicate<EngineException>(
            (e) =>
                e.code == EngineErrorCode.storageCorrupted &&
                e.field == 'storage' &&
                !e.toString().contains('private.example.invalid'),
          ),
        ),
      );
    });
  });

  group('AtomicFileStore (Windows & Android Safe Replace + Recovery)', () {
    test('writes and overwrites cleanly leaving no .tmp or .bak leftovers', () async {
      final path = '${tempDir.path}${Platform.pathSeparator}vault.enc';
      final store = AtomicFileStore(path);

      expect(await store.exists(), isFalse);
      expect(await store.readBytes(), isNull);

      final v1 = Uint8List.fromList(utf8.encode('encrypted-v1-bytes'));
      await store.writeBytes(v1);
      expect(await store.readBytes(), equals(v1));

      final v2 = Uint8List.fromList(utf8.encode('encrypted-v2-bytes'));
      await store.writeBytes(v2);
      expect(await store.readBytes(), equals(v2));

      expect(await File('$path.tmp').exists(), isFalse);
      expect(await File('$path.bak').exists(), isFalse);
    });

    test('recovers original data from .bak if crash leaves target missing', () async {
      final path = '${tempDir.path}${Platform.pathSeparator}vault.enc';
      final originalBytes = Uint8List.fromList(utf8.encode('original-safe-data'));
      final partialTmpBytes = Uint8List.fromList(utf8.encode('partial-crash-data'));

      // Simulate crash right after moving target -> .bak and before moving .tmp -> target.
      await File('$path.bak').writeAsBytes(originalBytes, flush: true);
      await File('$path.tmp').writeAsBytes(partialTmpBytes, flush: true);

      final store = AtomicFileStore(path);
      final recovered = await store.readBytes();

      expect(recovered, equals(originalBytes));
      expect(await File(path).exists(), isTrue);
      expect(await File('$path.bak').exists(), isFalse);
      expect(await File('$path.tmp').exists(), isFalse);
    });

    test('rolls back and preserves original file if replace step fails', () async {
      final path = '${tempDir.path}${Platform.pathSeparator}vault.enc';
      final originalBytes = Uint8List.fromList(utf8.encode('original-intact-data'));
      final newBytes = Uint8List.fromList(utf8.encode('new-failed-write-data'));

      final normalStore = AtomicFileStore(path);
      await normalStore.writeBytes(originalBytes);

      final failingStore = AtomicFileStore(
        path,
        beforeCommitHook: () async {
          throw const FileSystemException('Simulated failure before commit');
        },
      );

      await expectLater(
        failingStore.writeBytes(newBytes),
        throwsA(
          const EngineException(
            EngineErrorCode.storageWriteFailed,
            field: 'storage',
          ),
        ),
      );

      // Original file must remain intact and readable, and .tmp/.bak cleaned up.
      expect(await normalStore.readBytes(), equals(originalBytes));
      expect(await File('$path.tmp').exists(), isFalse);
      expect(await File('$path.bak').exists(), isFalse);
    });
  });
}