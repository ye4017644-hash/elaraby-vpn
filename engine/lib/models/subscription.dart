import 'engine_error.dart';

class Subscription {
  Subscription({
    required this.id,
    required this.name,
    required this.url,
    List<String> profileIds = const <String>[],
    required DateTime createdAt,
    DateTime? lastUpdatedAt,
  })  : profileIds = List<String>.unmodifiable(profileIds),
        createdAt = createdAt.toUtc(),
        lastUpdatedAt = lastUpdatedAt?.toUtc();

  final String id;
  final String name;
  final String url;
  final List<String> profileIds;
  final DateTime createdAt;
  final DateTime? lastUpdatedAt;

  Subscription copyWith({
    String? id,
    String? name,
    String? url,
    List<String>? profileIds,
    DateTime? createdAt,
    DateTime? lastUpdatedAt,
  }) {
    return Subscription(
      id: id ?? this.id,
      name: name ?? this.name,
      url: url ?? this.url,
      profileIds: profileIds ?? this.profileIds,
      createdAt: createdAt ?? this.createdAt,
      lastUpdatedAt: lastUpdatedAt ?? this.lastUpdatedAt,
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

    return Subscription(
      id: id,
      name: name,
      url: url,
      profileIds: parsedProfileIds,
      createdAt: createdAt,
      lastUpdatedAt: lastUpdatedAt,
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
            other.lastUpdatedAt == lastUpdatedAt);
  }

  @override
  int get hashCode => Object.hash(
        id,
        name,
        url,
        Object.hashAll(profileIds),
        createdAt,
        lastUpdatedAt,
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