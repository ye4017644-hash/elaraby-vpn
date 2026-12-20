import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/storage/storage.dart';
import 'package:test/test.dart';

/// Test-only in-memory key wrapper simulating Android Keystore / Windows DPAPI.
class _InMemoryKeyWrapper implements StorageKeyWrapper {
  _InMemoryKeyWrapper(List<int> masterKeyBytes)
      : _masterKey = SecretKey(List<int>.unmodifiable(masterKeyBytes));

  final SecretKey _masterKey;
  final AesGcm _aesGcm = AesGcm.with256bits();
  final Random _random = Random.secure();

  @override
  Future<Uint8List> wrapKey(Uint8List rawKey) async {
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
  final fixedTime = DateTime.utc(2026, 12, 20, 10, 0, 0);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('elaraby_vault_3b_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  String fileInTemp(String name) => '${tempDir.path}${Platform.pathSeparator}$name';

  List<int> dummyKeyBytes(int fillByte) =>
      List<int>.filled(kStorageKeyLengthBytes, fillByte);

  Profile dummyProfile({
    required String id,
    String name = 'Dummy Secret Node',
    String server = 'node.example.com',
    int port = 443,
    String? password,
    String? subscriptionId,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Profile(
      id: id,
      name: name,
      protocol: VpnProtocol.trojan,
      source: subscriptionId == null
          ? ProfileSource.manual
          : ProfileSource.subscription,
      subscriptionId: subscriptionId,
      server: server,
      port: port,
      password: password ?? 'DUMMY_SECRET_PASSWORD_$id',
      security: SecurityType.tls,
      sni: server,
      createdAt: createdAt ?? fixedTime,
      updatedAt: updatedAt ?? fixedTime,
    );
  }

  Subscription dummySubscription({
    required String id,
    List<String> profileIds = const <String>[],
  }) {
    return Subscription(
      id: id,
      name: 'Dummy Private Subscription',
      url: 'https://sub.example.com/feed?token=DUMMY_SUB_TOKEN_$id',
      profileIds: profileIds,
      createdAt: fixedTime,
      lastUpdatedAt: fixedTime,
    );
  }

  EncryptedVaultRepository createRepository({
    int masterKeyByte = 0x41,
  }) {
    return EncryptedVaultRepository(
      vaultStore: AtomicFileStore(fileInTemp('vault.enc')),
      keyManager: StorageKeyManager(
        wrappedKeyStore: AtomicFileStore(fileInTemp('vault.key')),
        keyWrapper: _InMemoryKeyWrapper(dummyKeyBytes(masterKeyByte)),
      ),
    );
  }

  group('VaultSnapshot', () {
    test('round-trips through JSON with schemaVersion and redacts toString()', () {
      final p1 = dummyProfile(id: 'p-1', subscriptionId: 'sub-1');
      final s1 = dummySubscription(id: 'sub-1', profileIds: const <String>['p-1']);
      final snapshot = VaultSnapshot(
        profiles: <Profile>[p1],
        subscriptions: <Subscription>[s1],
        activeProfileId: 'p-1',
      );

      final decoded = VaultSnapshot.fromJson(snapshot.toJson());
      expect(decoded, equals(snapshot));
      expect(decoded.schemaVersion, VaultSnapshot.currentSchemaVersion);

      final text = snapshot.toString();
      expect(text, contains('schemaVersion: 1'));
      expect(text, contains('profileCount: 1'));
      expect(text, contains('subscriptionCount: 1'));
      expect(text, contains('[REDACTED]'));
      expect(text, isNot(contains('Dummy Secret Node')));
      expect(text, isNot(contains('node.example.com')));
      expect(text, isNot(contains('DUMMY_SECRET_PASSWORD_p-1')));
      expect(text, isNot(contains('DUMMY_SUB_TOKEN_sub-1')));
    });

    test('rejects unsupported schemaVersion or malformed JSON with storageCorrupted', () {
      final badVersion = VaultSnapshot.empty().toJson()..['schemaVersion'] = 99;
      expect(
        () => VaultSnapshot.fromJson(badVersion),
        throwsA(
          const EngineException(
            EngineErrorCode.storageCorrupted,
            field: 'storage',
          ),
        ),
      );

      final badActiveType = VaultSnapshot.empty().toJson()
        ..['activeProfileId'] = 12345;
      expect(
        () => VaultSnapshot.fromJson(badActiveType),
        throwsA(
          const EngineException(
            EngineErrorCode.storageCorrupted,
            field: 'storage',
          ),
        ),
      );
    });

    test('rejects inconsistent snapshot on read with storageCorrupted (duplicates and broken refs)', () {
      final p1 = dummyProfile(id: 'p-1');
      final p1Dup = dummyProfile(id: 'p-1', server: '198.51.100.2');
      final s1 = dummySubscription(id: 'sub-1');
      final s1Dup = dummySubscription(id: 'sub-1');

      // Duplicate profile IDs
      expect(
        () => VaultSnapshot.fromJson(
          VaultSnapshot(profiles: <Profile>[p1, p1Dup]).toJson(),
        ),
        throwsA(
          const EngineException(
            EngineErrorCode.storageCorrupted,
            field: 'profiles',
          ),
        ),
      );

      // Duplicate subscription IDs
      expect(
        () => VaultSnapshot.fromJson(
          VaultSnapshot(subscriptions: <Subscription>[s1, s1Dup]).toJson(),
        ),
        throwsA(
          const EngineException(
            EngineErrorCode.storageCorrupted,
            field: 'subscriptions',
          ),
        ),
      );

      // activeProfileId pointing to missing profile
      expect(
        () => VaultSnapshot.fromJson(
          VaultSnapshot(
            profiles: <Profile>[p1],
            activeProfileId: 'missing-id',
          ).toJson(),
        ),
        throwsA(
          const EngineException(
            EngineErrorCode.storageCorrupted,
            field: 'activeProfileId',
          ),
        ),
      );

      // subscription.profileIds pointing to missing profile
      expect(
        () => VaultSnapshot.fromJson(
          VaultSnapshot(
            subscriptions: <Subscription>[
              dummySubscription(id: 'sub-1', profileIds: const <String>['missing-p']),
            ],
          ).toJson(),
        ),
        throwsA(
          const EngineException(
            EngineErrorCode.storageCorrupted,
            field: 'profileIds',
          ),
        ),
      );

      // profile.subscriptionId pointing to missing subscription
      expect(
        () => VaultSnapshot.fromJson(
          VaultSnapshot(
            profiles: <Profile>[
              dummyProfile(id: 'p-orphan', subscriptionId: 'missing-sub'),
            ],
          ).toJson(),
        ),
        throwsA(
          const EngineException(
            EngineErrorCode.storageCorrupted,
            field: 'subscriptionId',
          ),
        ),
      );
    });
  });

  group('EncryptedVaultRepository', () {
    test('returns empty snapshot when vault file does not exist yet', () async {
      final repo = createRepository();
      final snapshot = await repo.load();

      expect(snapshot.schemaVersion, VaultSnapshot.currentSchemaVersion);
      expect(snapshot.profiles, isEmpty);
      expect(snapshot.subscriptions, isEmpty);
      expect(snapshot.activeProfileId, isNull);
    });

    test('persists profiles, subscriptions, and activeProfileId across restarts', () async {
      final repo1 = createRepository();
      final p1 = dummyProfile(id: 'p-1', server: '198.51.100.1');
      final p2 = dummyProfile(id: 'p-2', server: '198.51.100.2');
      final sub = dummySubscription(id: 'sub-1');

      await repo1.upsertProfile(p1);
      await repo1.upsertSubscription(sub, profiles: <Profile>[p2]);
      await repo1.setActiveProfile('p-2');

      // Simulate fresh app restart with new repository & key manager instances.
      final repo2 = createRepository();
      final loaded = await repo2.load();

      expect(loaded.profiles.length, 2);
      expect(loaded.subscriptions.length, 1);
      expect(loaded.subscriptions.first.profileIds, equals(<String>['p-2']));
      expect(loaded.activeProfileId, 'p-2');
    });

    test('stores vault bytes encrypted on disk with zero plaintext leakage', () async {
      final repo = createRepository();
      final p1 = dummyProfile(
        id: 'p-secret',
        name: 'Ultra Secret Node Name',
        server: 'secret-host.example.com',
        subscriptionId: 'sub-secret',
      );
      final sub = dummySubscription(
        id: 'sub-secret',
        profileIds: const <String>['p-secret'],
      );

      await repo.upsertSubscription(sub, profiles: <Profile>[p1]);
      await repo.setActiveProfile('p-secret');

      final rawBytes = await File(fileInTemp('vault.enc')).readAsBytes();
      final rawText = utf8.decode(rawBytes, allowMalformed: true);

      expect(rawText, isNot(contains('Ultra Secret Node Name')));
      expect(rawText, isNot(contains('secret-host.example.com')));
      expect(rawText, isNot(contains('DUMMY_SECRET_PASSWORD_p-secret')));
      expect(rawText, isNot(contains('Dummy Private Subscription')));
      expect(rawText, isNot(contains('sub.example.com')));
      expect(rawText, isNot(contains('DUMMY_SUB_TOKEN_sub-secret')));
    });

    test('resets activeProfileId to null when deleting the active profile', () async {
      final repo = createRepository();
      final p1 = dummyProfile(id: 'p-1');
      final p2 = dummyProfile(id: 'p-2');

      await repo.upsertProfile(p1);
      await repo.upsertProfile(p2);
      await repo.setActiveProfile('p-1');

      final afterDelete = await repo.deleteProfile('p-1');
      expect(afterDelete.profiles.map((p) => p.id), equals(<String>['p-2']));
      expect(afterDelete.activeProfileId, isNull);

      final reloaded = await createRepository().load();
      expect(reloaded.activeProfileId, isNull);
    });

    test('rejects setting activeProfileId to a non-existent profile', () async {
      final repo = createRepository();

      await expectLater(
        repo.setActiveProfile('missing-profile-id'),
        throwsA(
          const EngineException(
            EngineErrorCode.invalidConfig,
            field: 'activeProfileId',
          ),
        ),
      );
    });

    test('cascade-deletes subscription profiles and resets activeProfileId when deleting subscription', () async {
      final repo = createRepository();
      final manualProfile = dummyProfile(id: 'p-manual', server: '198.51.100.10');
      final subProfile1 = dummyProfile(
        id: 'p-sub-1',
        server: '198.51.100.11',
        subscriptionId: 'sub-1',
      );
      final subProfile2 = dummyProfile(
        id: 'p-sub-2',
        server: '198.51.100.12',
        subscriptionId: 'sub-1',
      );
      final sub = dummySubscription(id: 'sub-1');

      await repo.upsertProfile(manualProfile);
      await repo.upsertSubscription(
        sub,
        profiles: <Profile>[subProfile1, subProfile2],
      );
      await repo.setActiveProfile('p-sub-1');

      final afterDelete = await repo.deleteSubscription('sub-1');

      expect(afterDelete.subscriptions, isEmpty);
      expect(
        afterDelete.profiles.map((p) => p.id),
        equals(<String>['p-manual']),
      );
      expect(afterDelete.activeProfileId, isNull);
    });

    test('preserves matched profile IDs, createdAt, and activeProfileId when updating subscription', () async {
      final repo = createRepository();
      final initialTime = DateTime.utc(2026, 12, 1, 8, 0, 0);
      final refreshTime = DateTime.utc(2026, 12, 20, 12, 0, 0);

      final originalP1 = dummyProfile(
        id: 'old-id-1',
        name: 'Node One',
        server: 'node1.example.com',
        password: 'SHARED_DUMMY_PASSWORD_1',
        subscriptionId: 'sub-refresh',
        createdAt: initialTime,
        updatedAt: initialTime,
      );
      final originalP2 = dummyProfile(
        id: 'old-id-2',
        name: 'Node Two',
        server: 'node2.example.com',
        password: 'SHARED_DUMMY_PASSWORD_2',
        subscriptionId: 'sub-refresh',
        createdAt: initialTime,
        updatedAt: initialTime,
      );

      final sub = dummySubscription(id: 'sub-refresh');
      await repo.upsertSubscription(
        sub,
        profiles: <Profile>[originalP1, originalP2],
      );
      await repo.setActiveProfile('old-id-1');

      // Simulate subscription refresh where parser assigns brand new IDs and timestamps.
      final refreshedP1 = dummyProfile(
        id: 'new-random-id-101',
        name: 'Node One (Renamed)',
        server: 'NODE1.EXAMPLE.COM.',
        password: 'SHARED_DUMMY_PASSWORD_1',
        subscriptionId: 'sub-refresh',
        createdAt: refreshTime,
        updatedAt: refreshTime,
      );
      final refreshedP2 = dummyProfile(
        id: 'new-random-id-102',
        name: 'Node Two',
        server: 'node2.example.com',
        password: 'SHARED_DUMMY_PASSWORD_2',
        subscriptionId: 'sub-refresh',
        createdAt: refreshTime,
        updatedAt: refreshTime,
      );

      final afterRefresh = await repo.upsertSubscription(
        sub.copyWith(lastUpdatedAt: refreshTime),
        profiles: <Profile>[refreshedP1, refreshedP2],
      );

      expect(afterRefresh.activeProfileId, 'old-id-1');
      expect(
        afterRefresh.subscriptions.first.profileIds,
        equals(<String>['old-id-1', 'old-id-2']),
      );

      final savedP1 = afterRefresh.profiles.firstWhere((p) => p.id == 'old-id-1');
      expect(savedP1.name, 'Node One (Renamed)');
      expect(savedP1.createdAt, initialTime);
      expect(savedP1.updatedAt, refreshTime);
    });

    test('serializes concurrent writes without losing profiles', () async {
      final repo = createRepository();
      final profiles = List<Profile>.generate(
        5,
        (i) => dummyProfile(
          id: 'p-concurrent-$i',
          server: '198.51.100.${20 + i}',
        ),
      );

      await Future.wait<VaultSnapshot>(
        profiles.map(repo.upsertProfile),
      );

      final loaded = await createRepository().load();
      expect(loaded.profiles.length, 5);
      expect(
        loaded.profiles.map((p) => p.id).toSet(),
        equals(profiles.map((p) => p.id).toSet()),
      );
    });

    test('preserves original vault file on disk when decryption fails with wrong key', () async {
      final repo = createRepository(masterKeyByte: 0x51);
      await repo.upsertProfile(dummyProfile(id: 'p-keep'));
      final originalVaultBytes = await File(fileInTemp('vault.enc')).readAsBytes();

      final wrongKeyRepo = createRepository(masterKeyByte: 0x52);
      await expectLater(
        wrongKeyRepo.load(),
        throwsA(
          const EngineException(
            EngineErrorCode.invalidStorageKey,
            field: 'key',
          ),
        ),
      );

      expect(await File(fileInTemp('vault.enc')).exists(), isTrue);
      expect(
        await File(fileInTemp('vault.enc')).readAsBytes(),
        equals(originalVaultBytes),
      );
    });

    test('throws invalidStorageKey without creating key file when vault exists but key file is missing', () async {
      final repo1 = createRepository(masterKeyByte: 0x53);
      await repo1.upsertProfile(dummyProfile(id: 'p-protected'));
      final originalVaultBytes = await File(fileInTemp('vault.enc')).readAsBytes();

      // Remove the wrapped key file while leaving the encrypted vault on disk.
      final keyFile = File(fileInTemp('vault.key'));
      await keyFile.delete();
      expect(await keyFile.exists(), isFalse);

      final repoAfterRestart = createRepository(masterKeyByte: 0x53);

      await expectLater(
        repoAfterRestart.load(),
        throwsA(
          const EngineException(
            EngineErrorCode.invalidStorageKey,
            field: 'key',
          ),
        ),
      );
      expect(await keyFile.exists(), isFalse);

      // Even saveSnapshot must refuse to create a new key when vault already exists.
      await expectLater(
        repoAfterRestart.saveSnapshot(VaultSnapshot.empty()),
        throwsA(
          const EngineException(
            EngineErrorCode.invalidStorageKey,
            field: 'key',
          ),
        ),
      );
      expect(await keyFile.exists(), isFalse);
      expect(
        await File(fileInTemp('vault.enc')).readAsBytes(),
        equals(originalVaultBytes),
      );
    });

    test('rejects inconsistent snapshots before saving with invalidConfig', () async {
      final repo = createRepository();
      final p1 = dummyProfile(id: 'p-1');
      final p1Dup = dummyProfile(id: 'p-1', server: '198.51.100.3');
      final s1 = dummySubscription(id: 'sub-1');
      final s1Dup = dummySubscription(id: 'sub-1');

      // Duplicate profile IDs
      await expectLater(
        repo.saveSnapshot(VaultSnapshot(profiles: <Profile>[p1, p1Dup])),
        throwsA(
          const EngineException(EngineErrorCode.invalidConfig, field: 'profiles'),
        ),
      );

      // Duplicate subscription IDs
      await expectLater(
        repo.saveSnapshot(VaultSnapshot(subscriptions: <Subscription>[s1, s1Dup])),
        throwsA(
          const EngineException(
            EngineErrorCode.invalidConfig,
            field: 'subscriptions',
          ),
        ),
      );

      // activeProfileId pointing to missing profile
      await expectLater(
        repo.saveSnapshot(
          VaultSnapshot(profiles: <Profile>[p1], activeProfileId: 'missing'),
        ),
        throwsA(
          const EngineException(
            EngineErrorCode.invalidConfig,
            field: 'activeProfileId',
          ),
        ),
      );

      // subscription.profileIds pointing to missing profile
      await expectLater(
        repo.saveSnapshot(
          VaultSnapshot(
            subscriptions: <Subscription>[
              dummySubscription(id: 'sub-1', profileIds: const <String>['missing']),
            ],
          ),
        ),
        throwsA(
          const EngineException(EngineErrorCode.invalidConfig, field: 'profileIds'),
        ),
      );

      // profile.subscriptionId pointing to missing subscription
      await expectLater(
        repo.saveSnapshot(
          VaultSnapshot(
            profiles: <Profile>[
              dummyProfile(id: 'p-orphan', subscriptionId: 'missing-sub'),
            ],
          ),
        ),
        throwsA(
          const EngineException(
            EngineErrorCode.invalidConfig,
            field: 'subscriptionId',
          ),
        ),
      );

      // None of the invalid saves should have written a vault file.
      expect(await File(fileInTemp('vault.enc')).exists(), isFalse);
    });
  });

  group('AppLocaleStore (Outside Encrypted Vault)', () {
    test('saves and loads supported locale codes (ar, en, ru) and rejects unsupported codes on save', () async {
      final localeStore = AppLocaleStore(
        store: AtomicFileStore(fileInTemp('locale.json')),
      );

      expect(await localeStore.loadLocaleCode(), isNull);

      for (final code in <String>['ar', 'EN', ' ru ']) {
        await localeStore.saveLocaleCode(code);
        expect(await localeStore.loadLocaleCode(), code.trim().toLowerCase());
      }

      await expectLater(
        localeStore.saveLocaleCode('fr'),
        throwsA(
          const EngineException(
            EngineErrorCode.invalidConfig,
            field: 'locale',
          ),
        ),
      );
    });

    test('returns null when locale file is corrupted or contains an unsupported locale value', () async {
      final localePath = fileInTemp('locale.json');
      final localeStore = AppLocaleStore(store: AtomicFileStore(localePath));

      // Corrupted JSON
      await File(localePath).writeAsString('{broken-json', flush: true);
      expect(await localeStore.loadLocaleCode(), isNull);

      // Unsupported locale value
      await File(localePath).writeAsString('{"localeCode":"fr"}', flush: true);
      expect(await localeStore.loadLocaleCode(), isNull);

      // Wrong value type
      await File(localePath).writeAsString('{"localeCode":123}', flush: true);
      expect(await localeStore.loadLocaleCode(), isNull);
    });

    test('loads localeCode successfully even when encrypted vault decryption fails', () async {
      final localeStore = AppLocaleStore(
        store: AtomicFileStore(fileInTemp('locale.json')),
      );
      await localeStore.saveLocaleCode('ru');

      final vaultRepo = createRepository(masterKeyByte: 0x61);
      await vaultRepo.upsertProfile(dummyProfile(id: 'p-locked'));

      // Vault decryption fails with a different key...
      final brokenVaultRepo = createRepository(masterKeyByte: 0x62);
      await expectLater(
        brokenVaultRepo.load(),
        throwsA(
          const EngineException(
            EngineErrorCode.invalidStorageKey,
            field: 'key',
          ),
        ),
      );

      // ...while locale preference remains readable so UI can localize the error.
      expect(await localeStore.loadLocaleCode(), 'ru');
    });
  });
}