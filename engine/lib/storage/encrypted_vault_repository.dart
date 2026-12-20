import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../models/models.dart';
import '../parser/parser_helpers.dart';
import 'atomic_file_store.dart';
import 'encrypted_payload_cipher.dart';
import 'storage_key_manager.dart';
import 'vault_snapshot.dart';

/// Encrypted local repository for profiles, subscriptions, and active profile selection.
///
/// All operations are serialized through an internal queue to prevent concurrent
/// read-modify-write races and file contention on Windows and Android.
class EncryptedVaultRepository {
  EncryptedVaultRepository({
    required AtomicFileStore vaultStore,
    required StorageKeyManager keyManager,
    EncryptedPayloadCipher? cipher,
  })  : _vaultStore = vaultStore,
        _keyManager = keyManager,
        _cipher = cipher ?? EncryptedPayloadCipher();

  final AtomicFileStore _vaultStore;
  final StorageKeyManager _keyManager;
  final EncryptedPayloadCipher _cipher;

  Future<void> _queue = Future<void>.value();

  /// Loads the decrypted vault snapshot, or returns an empty snapshot if none exists yet.
  Future<VaultSnapshot> load() {
    return _serialized(_readSnapshotUnlocked);
  }

  /// Replaces the full vault snapshot after validating full referential consistency.
  Future<void> saveSnapshot(VaultSnapshot snapshot) {
    return _serialized(() async {
      await _writeSnapshotUnlocked(snapshot);
    });
  }

  /// Inserts a new profile or replaces an existing profile with the same ID.
  Future<VaultSnapshot> upsertProfile(Profile profile) {
    return _serialized(() async {
      final current = await _readSnapshotUnlocked();
      final updatedProfiles = List<Profile>.of(current.profiles);
      final existingIndex = updatedProfiles.indexWhere((p) => p.id == profile.id);
      if (existingIndex >= 0) {
        updatedProfiles[existingIndex] = profile;
      } else {
        updatedProfiles.add(profile);
      }

      final next = current.copyWith(profiles: updatedProfiles);
      await _writeSnapshotUnlocked(next);
      return next;
    });
  }

  /// Deletes a profile by ID, removes its reference from subscriptions,
  /// and resets `activeProfileId` to `null` if it was the active profile.
  Future<VaultSnapshot> deleteProfile(String profileId) {
    return _serialized(() async {
      final current = await _readSnapshotUnlocked();
      final updatedProfiles = current.profiles
          .where((p) => p.id != profileId)
          .toList(growable: false);

      final updatedSubscriptions = current.subscriptions
          .map(
            (sub) => sub.profileIds.contains(profileId)
                ? sub.copyWith(
                    profileIds: sub.profileIds
                        .where((id) => id != profileId)
                        .toList(growable: false),
                  )
                : sub,
          )
          .toList(growable: false);

      final clearActive = current.activeProfileId == profileId;
      final next = current.copyWith(
        profiles: updatedProfiles,
        subscriptions: updatedSubscriptions,
        clearActiveProfile: clearActive,
      );

      await _writeSnapshotUnlocked(next);
      return next;
    });
  }

  /// Sets the active profile ID, or clears it when `null` is passed.
  /// Throws `invalidConfig` if the target profile does not exist.
  Future<VaultSnapshot> setActiveProfile(String? profileId) {
    return _serialized(() async {
      final current = await _readSnapshotUnlocked();
      if (profileId == null) {
        final next = current.copyWith(clearActiveProfile: true);
        await _writeSnapshotUnlocked(next);
        return next;
      }

      final exists = current.profiles.any((p) => p.id == profileId);
      if (!exists) {
        throw const EngineException(
          EngineErrorCode.invalidConfig,
          field: 'activeProfileId',
        );
      }

      final next = current.copyWith(activeProfileId: profileId);
      await _writeSnapshotUnlocked(next);
      return next;
    });
  }

  /// Inserts or updates a subscription.
  ///
  /// When [profiles] is provided, replaces previously stored profiles belonging to
  /// this subscription while preserving the existing profile `id` and `createdAt`
  /// for any connection-equivalent profile (via `areConnectionEquivalent`) so
  /// `activeProfileId` survives subscription updates.
  Future<VaultSnapshot> upsertSubscription(
    Subscription subscription, {
    List<Profile>? profiles,
  }) {
    return _serialized(() async {
      final current = await _readSnapshotUnlocked();

      var updatedProfiles = List<Profile>.of(current.profiles);
      var subscriptionToSave = subscription;

      if (profiles != null) {
        final existingSubIndex =
            current.subscriptions.indexWhere((s) => s.id == subscription.id);
        final oldLinkedIds = existingSubIndex >= 0
            ? current.subscriptions[existingSubIndex].profileIds.toSet()
            : <String>{};

        final oldSubscriptionProfiles = current.profiles
            .where(
              (p) =>
                  p.subscriptionId == subscription.id ||
                  oldLinkedIds.contains(p.id),
            )
            .toList(growable: false);

        final matchedOldIds = <String>{};
        final normalizedProfiles = <Profile>[];

        for (final incoming in profiles) {
          Profile? matchedOld;
          for (final candidate in oldSubscriptionProfiles) {
            if (!matchedOldIds.contains(candidate.id) &&
                areConnectionEquivalent(candidate, incoming)) {
              matchedOld = candidate;
              matchedOldIds.add(candidate.id);
              break;
            }
          }

          if (matchedOld != null) {
            normalizedProfiles.add(
              incoming.copyWith(
                id: matchedOld.id,
                subscriptionId: subscription.id,
                createdAt: matchedOld.createdAt,
              ),
            );
          } else {
            normalizedProfiles.add(
              incoming.subscriptionId == subscription.id
                  ? incoming
                  : incoming.copyWith(subscriptionId: subscription.id),
            );
          }
        }

        updatedProfiles = updatedProfiles
            .where(
              (p) =>
                  p.subscriptionId != subscription.id &&
                  !oldLinkedIds.contains(p.id),
            )
            .toList(growable: true)
          ..addAll(normalizedProfiles);

        subscriptionToSave = subscription.copyWith(
          profileIds:
              normalizedProfiles.map((p) => p.id).toList(growable: false),
        );
      }

      final updatedSubscriptions = List<Subscription>.of(current.subscriptions);
      final subIndex =
          updatedSubscriptions.indexWhere((s) => s.id == subscription.id);
      if (subIndex >= 0) {
        updatedSubscriptions[subIndex] = subscriptionToSave;
      } else {
        updatedSubscriptions.add(subscriptionToSave);
      }

      final activeStillExists = current.activeProfileId == null ||
          updatedProfiles.any((p) => p.id == current.activeProfileId);

      final next = current.copyWith(
        profiles: updatedProfiles,
        subscriptions: updatedSubscriptions,
        clearActiveProfile: !activeStillExists,
      );

      await _writeSnapshotUnlocked(next);
      return next;
    });
  }

  /// Cascade-deletes a subscription along with all profiles belonging to it,
  /// and resets `activeProfileId` to `null` if the active profile was deleted.
  Future<VaultSnapshot> deleteSubscription(String subscriptionId) {
    return _serialized(() async {
      final current = await _readSnapshotUnlocked();

      final targetIndex =
          current.subscriptions.indexWhere((s) => s.id == subscriptionId);
      final linkedIds = targetIndex >= 0
          ? current.subscriptions[targetIndex].profileIds.toSet()
          : <String>{};

      final updatedSubscriptions = current.subscriptions
          .where((s) => s.id != subscriptionId)
          .toList(growable: false);

      final updatedProfiles = current.profiles
          .where(
            (p) =>
                p.subscriptionId != subscriptionId &&
                !linkedIds.contains(p.id),
          )
          .toList(growable: false);

      final activeStillExists = current.activeProfileId == null ||
          updatedProfiles.any((p) => p.id == current.activeProfileId);

      final next = current.copyWith(
        profiles: updatedProfiles,
        subscriptions: updatedSubscriptions,
        clearActiveProfile: !activeStillExists,
      );

      await _writeSnapshotUnlocked(next);
      return next;
    });
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        final result = await action();
        completer.complete(result);
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  Future<VaultSnapshot> _readSnapshotUnlocked() async {
    final encryptedBytes = await _vaultStore.readBytes();
    if (encryptedBytes == null) {
      return VaultSnapshot.empty();
    }

    // Vault already exists on disk: never generate a new key if the key file is missing.
    final key = await _keyManager.getExistingKey();
    final plaintextBytes = await _cipher.decrypt(encryptedBytes, key: key);

    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(plaintextBytes));
    } catch (_) {
      throw const EngineException(
        EngineErrorCode.storageCorrupted,
        field: 'storage',
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw const EngineException(
        EngineErrorCode.storageCorrupted,
        field: 'storage',
      );
    }

    return VaultSnapshot.fromJson(decoded);
  }

  Future<void> _writeSnapshotUnlocked(VaultSnapshot snapshot) async {
    snapshot.validateConsistency(errorCode: EngineErrorCode.invalidConfig);

    final vaultExists = await _vaultStore.exists();
    final key = vaultExists
        ? await _keyManager.getExistingKey()
        : await _keyManager.getOrCreateKey();

    final payloadBytes = Uint8List.fromList(
      utf8.encode(jsonEncode(snapshot.toJson())),
    );
    final encryptedBytes = await _cipher.encrypt(payloadBytes, key: key);
    await _vaultStore.writeBytes(encryptedBytes);
  }
}