import '../models/models.dart';

class VaultSnapshot {
  VaultSnapshot({
    this.schemaVersion = currentSchemaVersion,
    List<Profile> profiles = const <Profile>[],
    List<Subscription> subscriptions = const <Subscription>[],
    this.activeProfileId,
  })  : profiles = List<Profile>.unmodifiable(profiles),
        subscriptions = List<Subscription>.unmodifiable(subscriptions);

  factory VaultSnapshot.empty() => VaultSnapshot();

  static const int currentSchemaVersion = 1;

  final int schemaVersion;
  final List<Profile> profiles;
  final List<Subscription> subscriptions;
  final String? activeProfileId;

  /// Validates full referential consistency and uniqueness of IDs inside the vault.
  void validateConsistency({required EngineErrorCode errorCode}) {
    final profileIds = <String>{};
    for (final profile in profiles) {
      if (!profileIds.add(profile.id)) {
        throw EngineException(errorCode, field: 'profiles');
      }
    }

    final subscriptionIds = <String>{};
    for (final subscription in subscriptions) {
      if (!subscriptionIds.add(subscription.id)) {
        throw EngineException(errorCode, field: 'subscriptions');
      }
    }

    if (activeProfileId != null && !profileIds.contains(activeProfileId)) {
      throw EngineException(errorCode, field: 'activeProfileId');
    }

    for (final subscription in subscriptions) {
      for (final linkedProfileId in subscription.profileIds) {
        if (!profileIds.contains(linkedProfileId)) {
          throw EngineException(errorCode, field: 'profileIds');
        }
      }
    }

    for (final profile in profiles) {
      final subId = profile.subscriptionId;
      if (subId != null && !subscriptionIds.contains(subId)) {
        throw EngineException(errorCode, field: 'subscriptionId');
      }
    }
  }

  VaultSnapshot copyWith({
    int? schemaVersion,
    List<Profile>? profiles,
    List<Subscription>? subscriptions,
    String? activeProfileId,
    bool clearActiveProfile = false,
  }) {
    return VaultSnapshot(
      schemaVersion: schemaVersion ?? this.schemaVersion,
      profiles: profiles ?? this.profiles,
      subscriptions: subscriptions ?? this.subscriptions,
      activeProfileId: clearActiveProfile
          ? null
          : (activeProfileId ?? this.activeProfileId),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'schemaVersion': schemaVersion,
      'profiles': profiles.map((p) => p.toJson()).toList(growable: false),
      'subscriptions':
          subscriptions.map((s) => s.toJson()).toList(growable: false),
      'activeProfileId': activeProfileId,
    };
  }

  factory VaultSnapshot.fromJson(Map<String, dynamic> json) {
    final rawVersion = json['schemaVersion'];
    if (rawVersion is! int || rawVersion != currentSchemaVersion) {
      throw const EngineException(
        EngineErrorCode.storageCorrupted,
        field: 'storage',
      );
    }

    final rawProfiles = json['profiles'];
    if (rawProfiles is! List) {
      throw const EngineException(
        EngineErrorCode.storageCorrupted,
        field: 'storage',
      );
    }

    final parsedProfiles = <Profile>[];
    for (final item in rawProfiles) {
      if (item is! Map<String, dynamic>) {
        throw const EngineException(
          EngineErrorCode.storageCorrupted,
          field: 'storage',
        );
      }
      try {
        parsedProfiles.add(Profile.fromJson(item));
      } catch (_) {
        throw const EngineException(
          EngineErrorCode.storageCorrupted,
          field: 'storage',
        );
      }
    }

    final rawSubscriptions = json['subscriptions'];
    if (rawSubscriptions is! List) {
      throw const EngineException(
        EngineErrorCode.storageCorrupted,
        field: 'storage',
      );
    }

    final parsedSubscriptions = <Subscription>[];
    for (final item in rawSubscriptions) {
      if (item is! Map<String, dynamic>) {
        throw const EngineException(
          EngineErrorCode.storageCorrupted,
          field: 'storage',
        );
      }
      try {
        parsedSubscriptions.add(Subscription.fromJson(item));
      } catch (_) {
        throw const EngineException(
          EngineErrorCode.storageCorrupted,
          field: 'storage',
        );
      }
    }

    final rawActiveId = json['activeProfileId'];
    String? activeProfileId;
    if (rawActiveId != null) {
      if (rawActiveId is! String) {
        throw const EngineException(
          EngineErrorCode.storageCorrupted,
          field: 'storage',
        );
      }
      final trimmed = rawActiveId.trim();
      activeProfileId = trimmed.isEmpty ? null : trimmed;
    }

    final snapshot = VaultSnapshot(
      schemaVersion: rawVersion,
      profiles: parsedProfiles,
      subscriptions: parsedSubscriptions,
      activeProfileId: activeProfileId,
    );
    snapshot.validateConsistency(errorCode: EngineErrorCode.storageCorrupted);
    return snapshot;
  }

  /// Strictly redacted representation to prevent leaking profiles or subscriptions.
  @override
  String toString() {
    return 'VaultSnapshot('
        'schemaVersion: $schemaVersion, '
        'profileCount: ${profiles.length}, '
        'subscriptionCount: ${subscriptions.length}, '
        'hasActiveProfile: ${activeProfileId != null}, '
        '[REDACTED]'
        ')';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is VaultSnapshot &&
            other.schemaVersion == schemaVersion &&
            _listEquals(other.profiles, profiles) &&
            _listEquals(other.subscriptions, subscriptions) &&
            other.activeProfileId == activeProfileId);
  }

  @override
  int get hashCode => Object.hash(
        schemaVersion,
        Object.hashAll(profiles),
        Object.hashAll(subscriptions),
        activeProfileId,
      );
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}