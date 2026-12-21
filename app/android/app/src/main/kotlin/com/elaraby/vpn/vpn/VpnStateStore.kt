package com.elaraby.vpn.vpn

import java.util.concurrent.CopyOnWriteArraySet
import java.util.concurrent.atomic.AtomicReference

data class VpnStateSnapshot(
    val status: String,
    val activeProfileId: String? = null,
    val errorCode: String? = null,
    val updatedAtEpochMs: Long = System.currentTimeMillis(),
) {
    fun toChannelMap(): Map<String, Any?> = mapOf(
        "status" to status,
        "activeProfileId" to activeProfileId,
        "errorCode" to errorCode,
        "updatedAtEpochMs" to updatedAtEpochMs,
    )
}

data class PendingVpnStart(
    val profileId: String,
    val configJson: String,
)

/**
 * Process-local, thread-safe VPN state store.
 *
 * Security invariants:
 * - Zero Logcat output.
 * - Pending sing-box config JSON is held strictly in memory and cleared immediately upon consumption.
 * - Only real runtime states and standardized error codes are emitted.
 */
object VpnStateStore {

    const val STATUS_DISCONNECTED = "disconnected"
    const val STATUS_CONNECTING = "connecting"
    const val STATUS_CONNECTED = "connected"
    const val STATUS_DISCONNECTING = "disconnecting"
    const val STATUS_ERROR = "error"

    const val ERROR_INVALID_CONFIG = "invalidConfig"
    const val ERROR_RUNTIME_START_FAILED = "runtimeStartFailed"
    const val ERROR_RUNTIME_STOP_FAILED = "runtimeStopFailed"

    private val currentStateRef = AtomicReference(
        VpnStateSnapshot(status = STATUS_DISCONNECTED),
    )
    private val pendingStartRef = AtomicReference<PendingVpnStart?>(null)
    private val listeners = CopyOnWriteArraySet<(VpnStateSnapshot) -> Unit>()

    fun currentState(): VpnStateSnapshot = currentStateRef.get()

    fun addListener(listener: (VpnStateSnapshot) -> Unit) {
        listeners.add(listener)
    }

    fun removeListener(listener: (VpnStateSnapshot) -> Unit) {
        listeners.remove(listener)
    }

    fun stageStart(profileId: String, configJson: String) {
        pendingStartRef.set(PendingVpnStart(profileId = profileId, configJson = configJson))
    }

    fun consumePendingStart(): PendingVpnStart? = pendingStartRef.getAndSet(null)

    fun clearPendingStart() {
        pendingStartRef.set(null)
    }

    fun update(
        status: String,
        activeProfileId: String? = null,
        errorCode: String? = null,
    ) {
        val snapshot = VpnStateSnapshot(
            status = status,
            activeProfileId = activeProfileId,
            errorCode = errorCode,
            updatedAtEpochMs = System.currentTimeMillis(),
        )
        currentStateRef.set(snapshot)
        for (listener in listeners) {
            listener(snapshot)
        }
    }
}