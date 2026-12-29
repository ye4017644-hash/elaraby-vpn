import 'engine_error.dart';

/// Optional subscription usage and expiration metadata parsed from the
/// provider's `subscription-userinfo` response header.
class SubscriptionUsage {
  SubscriptionUsage({
    this.uploadBytes,
    this.downloadBytes,
    this.totalBytes,
    DateTime? expireAt,
  }) : expireAt = expireAt?.toUtc();

  final int? uploadBytes;
  final int? downloadBytes;
  final int? totalBytes;
  final DateTime? expireAt;

  /// Combined upload and download bytes when either counter is reported.
  int? get usedBytes {
    if (uploadBytes == null && downloadBytes == null) {
      return null;
    }
    return (uploadBytes ?? 0) + (downloadBytes ?? 0);
  }

  /// Whether the provider reported any traffic counter or limit.
  bool get hasTrafficData =>
      uploadBytes != null || downloadBytes != null || totalBytes != null;

  /// Many panels send `total=0` to indicate unlimited traffic.
  bool get isUnlimitedTraffic => totalBytes != null && totalBytes == 0;

  bool get hasAnyData => hasTrafficData || expireAt != null;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      if (uploadBytes != null) 'uploadBytes': uploadBytes,
      if (downloadBytes != null) 'downloadBytes': downloadBytes,
      if (totalBytes != null) 'totalBytes': totalBytes,
      if (expireAt != null) 'expireAt': expireAt!.toUtc().toIso8601String(),
    };
  }

  factory SubscriptionUsage.fromJson(Map<String, dynamic> json) {
    final uploadBytes =
        _parseNonNegativeInt(json['uploadBytes'], 'uploadBytes');
    final downloadBytes = _parseNonNegativeInt(
      json['downloadBytes'],
      'downloadBytes',
    );
    final totalBytes = _parseNonNegativeInt(json['totalBytes'], 'totalBytes');

    DateTime? expireAt;
    final rawExpireAt = json['expireAt'];
    if (rawExpireAt != null) {
      if (rawExpireAt is! String) {
        throw const EngineException(
          EngineErrorCode.invalidJson,
          field: 'expireAt',
        );
      }
      expireAt = DateTime.tryParse(rawExpireAt)?.toUtc();
      if (expireAt == null) {
        throw const EngineException(
          EngineErrorCode.invalidJson,
          field: 'expireAt',
        );
      }
    }

    return SubscriptionUsage(
      uploadBytes: uploadBytes,
      downloadBytes: downloadBytes,
      totalBytes: totalBytes,
      expireAt: expireAt,
    );
  }

  static int? _parseNonNegativeInt(Object? raw, String field) {
    if (raw == null) return null;
    if (raw is! int || raw < 0) {
      throw EngineException(EngineErrorCode.invalidJson, field: field);
    }
    return raw;
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is SubscriptionUsage &&
            other.uploadBytes == uploadBytes &&
            other.downloadBytes == downloadBytes &&
            other.totalBytes == totalBytes &&
            other.expireAt == expireAt);
  }

  @override
  int get hashCode =>
      Object.hash(uploadBytes, downloadBytes, totalBytes, expireAt);
}

class Subscription {
  Subscription({
    required this.id,
    required this.name,
    required this.url,
    List<String> profileIds = const <String>[],
    required DateTime createdAt,
    DateTime? lastUpdatedAt,
    this.usage,
  })  : profileIds = List<String>.unmodifiable(profileIds),
        createdAt = createdAt.toUtc(),
        lastUpdatedAt = lastUpdatedAt?.toUtc();

  final String id;
  final String name;
  final String url;
  final List<String> profileIds;
  final DateTime createdAt;
  final DateTime? lastUpdatedAt;
  final SubscriptionUsage? usage;

  Subscription copyWith({
    String? id,
    String? name,
    String? url,
    List<String>? profileIds,
    DateTime? createdAt,
    DateTime? lastUpdatedAt,
    SubscriptionUsage? usage,
    bool clearUsage = false,
  }) {
    return Subscription(
      id: id ?? this.id,
      name: name ?? this.name,
      url: url ?? this.url,
      profileIds: profileIds ?? this.profileIds,
      createdAt: createdAt ?? this.createdAt,
      lastUpdatedAt: lastUpdatedAt ?? this.lastUpdatedAt,
      usage: clearUsage ? null : (usage ?? this.usage),
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'url': url,
      'profileIds': profileIds,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'lastUpdatedAt': lastUpdatedAt?.toUtc().toIso8601String(),
      if (usage != null) 'usage': usage!.toJson(),
    };
  }

  factory Subscription.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    if (id is! String || id.trim().isEmpty) {
      throw const EngineException(
        EngineErrorCode.missingRequiredField,
        field: 'id',
      );
    }

    final name = json['name'];
    if (name is! String || name.trim().isEmpty) {
      throw const EngineException(
        EngineErrorCode.missingRequiredField,
        field: 'name',
      );
    }

    final url = json['url'];
    if (url is! String || url.trim().isEmpty) {
      throw const EngineException(
        EngineErrorCode.missingRequiredField,
        field: 'url',
      );
    }

    final rawProfileIds = json['profileIds'];
    final parsedProfileIds = <String>[];
    if (rawProfileIds != null) {
      if (rawProfileIds is! List) {
        throw const EngineException(
          EngineErrorCode.invalidJson,
          field: 'profileIds',
        );
      }
      for (final item in rawProfileIds) {
        if (item is! String) {
          throw const EngineException(
            EngineErrorCode.invalidJson,
            field: 'profileIds',
          );
        }
        parsedProfileIds.add(item);
      }
    }

    final rawCreatedAt = json['createdAt'];
    if (rawCreatedAt is! String) {
      throw const EngineException(
        EngineErrorCode.missingRequiredField,
        field: 'createdAt',
      );
    }
    final createdAt = DateTime.tryParse(rawCreatedAt)?.toUtc();
    if (createdAt == null) {
      throw const EngineException(
        EngineErrorCode.invalidJson,
        field: 'createdAt',
      );
    }

    DateTime? lastUpdatedAt;
    final rawLastUpdatedAt = json['lastUpdatedAt'];
    if (rawLastUpdatedAt != null) {
      if (rawLastUpdatedAt is! String) {
        throw const EngineException(
          EngineErrorCode.invalidJson,
          field: 'lastUpdatedAt',
        );
      }
      lastUpdatedAt = DateTime.tryParse(rawLastUpdatedAt)?.toUtc();
      if (lastUpdatedAt == null) {
        throw const EngineException(
          EngineErrorCode.invalidJson,
          field: 'lastUpdatedAt',
        );
      }
    }

    SubscriptionUsage? usage;
    final rawUsage = json['usage'];
    if (rawUsage != null) {
      if (rawUsage is! Map) {
        throw const EngineException(
          EngineErrorCode.invalidJson,
          field: 'usage',
        );
      }
      usage = SubscriptionUsage.fromJson(
        Map<String, dynamic>.from(rawUsage),
      );
    }

    return Subscription(
      id: id,
      name: name,
      url: url,
      profileIds: parsedProfileIds,
      createdAt: createdAt,
      lastUpdatedAt: lastUpdatedAt,
      usage: usage,
    );
  }

  /// Strictly redacted representation to prevent leaking subscription URLs or names.
  @override
  String toString() {
    return 'Subscription(id: $id, profileCount: ${profileIds.length}, [REDACTED])';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is Subscription &&
            other.id == id &&
            other.name == name &&
            other.url == url &&
            _stringListEquals(other.profileIds, profileIds) &&
            other.createdAt == createdAt &&
            other.lastUpdatedAt == lastUpdatedAt &&
            other.usage == usage);
  }

  @override
  int get hashCode => Object.hash(
        id,
        name,
        url,
        Object.hashAll(profileIds),
        createdAt,
        lastUpdatedAt,
        usage,
      );
}

bool _stringListEquals(List<String> a, List<String> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
