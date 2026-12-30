import 'engine_error.dart';

enum EngineConnectionStatus {
  disconnected,
  connecting,
  connected,
  disconnecting,
  error,
}

class EngineConnectionState {
  EngineConnectionState({
    required this.status,
    this.activeProfileId,
    this.errorCode,
    DateTime? updatedAt,
    DateTime? connectedAt,
  })  : updatedAt = updatedAt?.toUtc(),
        connectedAt = connectedAt?.toUtc();

  factory EngineConnectionState.disconnected({DateTime? updatedAt}) {
    return EngineConnectionState(
      status: EngineConnectionStatus.disconnected,
      updatedAt: updatedAt,
    );
  }

  factory EngineConnectionState.connecting(
    String profileId, {
    DateTime? updatedAt,
  }) {
    return EngineConnectionState(
      status: EngineConnectionStatus.connecting,
      activeProfileId: profileId,
      updatedAt: updatedAt,
    );
  }

  factory EngineConnectionState.connected(
    String profileId, {
    DateTime? updatedAt,
    DateTime? connectedAt,
  }) {
    return EngineConnectionState(
      status: EngineConnectionStatus.connected,
      activeProfileId: profileId,
      updatedAt: updatedAt,
      connectedAt: connectedAt,
    );
  }

  factory EngineConnectionState.disconnecting(
    String? profileId, {
    DateTime? updatedAt,
  }) {
    return EngineConnectionState(
      status: EngineConnectionStatus.disconnecting,
      activeProfileId: profileId,
      updatedAt: updatedAt,
    );
  }

  factory EngineConnectionState.error(
    EngineErrorCode errorCode, {
    String? activeProfileId,
    DateTime? updatedAt,
  }) {
    return EngineConnectionState(
      status: EngineConnectionStatus.error,
      activeProfileId: activeProfileId,
      errorCode: errorCode,
      updatedAt: updatedAt,
    );
  }

  final EngineConnectionStatus status;
  final String? activeProfileId;
  final EngineErrorCode? errorCode;
  final DateTime? updatedAt;
  final DateTime? connectedAt;

  @override
  String toString() {
    return 'EngineConnectionState('
        'status: ${status.name}, '
        'activeProfileId: $activeProfileId, '
        'errorCode: ${errorCode?.name}'
        ')';
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is EngineConnectionState &&
            other.status == status &&
            other.activeProfileId == activeProfileId &&
            other.errorCode == errorCode &&
            other.updatedAt == updatedAt &&
            other.connectedAt == connectedAt);
  }

  @override
  int get hashCode =>
      Object.hash(status, activeProfileId, errorCode, updatedAt, connectedAt);
}
