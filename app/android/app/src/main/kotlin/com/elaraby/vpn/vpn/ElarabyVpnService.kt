package com.elaraby.vpn.vpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import io.nekohasekai.libbox.CommandServer
import io.nekohasekai.libbox.CommandServerHandler
import io.nekohasekai.libbox.Libbox
import io.nekohasekai.libbox.OverrideOptions
import io.nekohasekai.libbox.SetupOptions
import io.nekohasekai.libbox.SystemProxyStatus
import java.io.File
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Foreground Android VpnService hosting sing-box v1.14.10 via libbox CommandServer.
 *
 * Security invariants:
 * - Zero Logcat output and zero raw exception messages.
 * - Static privacy-safe foreground notification (no server IP, domain, or profile name).
 * - Config JSON is never passed through Intent extras.
 */
class ElarabyVpnService : VpnService() {

    private val workerExecutor: ExecutorService = Executors.newSingleThreadExecutor()
    private val serviceLock = Any()

    private var commandServer: CommandServer? = null
    private var platformInterface: ElarabyPlatformInterface? = null
    private var tunInterface: ParcelFileDescriptor? = null
    private var activeProfileId: String? = null

    private val commandServerHandler = object : CommandServerHandler {
        override fun serviceReload() {
            // Reloads are initiated explicitly from Dart via stop + start.
        }

        override fun serviceStop() {
            workerExecutor.execute {
                stopTunnelLocked(emitDisconnected = true)
                stopForegroundAndSelf()
            }
        }

        override fun writeDebugMessage(message: String?) {
            // Zero-logging policy: intentionally discard all debug messages.
        }

        override fun getSystemProxyStatus(): SystemProxyStatus {
            throw UnsupportedOperationException("UNSUPPORTED")
        }

        override fun setSystemProxyEnabled(isEnabled: Boolean) {
            // Not used on Android.
        }

        override fun connectSSHAgent(): Int {
            throw UnsupportedOperationException("UNSUPPORTED")
        }

        override fun triggerNativeCrash() {
            throw UnsupportedOperationException("UNSUPPORTED")
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                VpnStateStore.clearPendingStart()
                workerExecutor.execute {
                    stopTunnelLocked(emitDisconnected = true)
                    stopForegroundAndSelf()
                }
                return START_NOT_STICKY
            }

            ACTION_START -> {
                promoteToForeground()
                val pending = VpnStateStore.consumePendingStart()
                if (pending == null) {
                    VpnStateStore.update(
                        status = VpnStateStore.STATUS_ERROR,
                        errorCode = VpnStateStore.ERROR_INVALID_CONFIG,
                    )
                    stopForegroundAndSelf()
                    return START_NOT_STICKY
                }

                workerExecutor.execute {
                    startTunnelLocked(pending)
                }
                return START_NOT_STICKY
            }

            else -> {
                stopSelf()
                return START_NOT_STICKY
            }
        }
    }

    override fun onRevoke() {
        VpnStateStore.clearPendingStart()
        workerExecutor.execute {
            stopTunnelLocked(emitDisconnected = true)
            stopForegroundAndSelf()
        }
        super.onRevoke()
    }

    override fun onDestroy() {
        VpnStateStore.clearPendingStart()
        synchronized(serviceLock) {
            stopTunnelInternal(emitDisconnected = true)
        }
        workerExecutor.shutdownNow()
        super.onDestroy()
    }

    private fun startTunnelLocked(pending: PendingVpnStart) {
        synchronized(serviceLock) {
            stopTunnelInternal(emitDisconnected = false)

            activeProfileId = pending.profileId
            VpnStateStore.update(
                status = VpnStateStore.STATUS_CONNECTING,
                activeProfileId = pending.profileId,
            )

            try {
                ensureLibboxSetup()
            } catch (_: Exception) {
                handleStartFailureLocked(
                    profileId = pending.profileId,
                    errorCode = VpnStateStore.ERROR_RUNTIME_START_FAILED,
                )
                return
            }

            try {
                Libbox.checkConfig(pending.configJson)
            } catch (_: Exception) {
                handleStartFailureLocked(
                    profileId = pending.profileId,
                    errorCode = VpnStateStore.ERROR_INVALID_CONFIG,
                )
                return
            }

            val connectivityManager = getSystemService(ConnectivityManager::class.java)
            if (connectivityManager == null) {
                handleStartFailureLocked(
                    profileId = pending.profileId,
                    errorCode = VpnStateStore.ERROR_RUNTIME_START_FAILED,
                )
                return
            }

            try {
                val platform = ElarabyPlatformInterface(
                    vpnService = this,
                    connectivityManager = connectivityManager,
                    onTunOpened = { pfd ->
                        synchronized(serviceLock) {
                            tunInterface?.let { old -> runCatching { old.close() } }
                            tunInterface = pfd
                        }
                    },
                )
                platformInterface = platform

                val server = Libbox.newCommandServer(commandServerHandler, platform)
                commandServer = server
                server.start()
                server.startOrReloadService(pending.configJson, OverrideOptions())

                VpnStateStore.update(
                    status = VpnStateStore.STATUS_CONNECTED,
                    activeProfileId = pending.profileId,
                )
            } catch (_: Exception) {
                handleStartFailureLocked(
                    profileId = pending.profileId,
                    errorCode = VpnStateStore.ERROR_RUNTIME_START_FAILED,
                )
            }
        }
    }

    private fun handleStartFailureLocked(profileId: String, errorCode: String) {
        stopTunnelInternal(emitDisconnected = false)
        activeProfileId = null
        VpnStateStore.update(
            status = VpnStateStore.STATUS_ERROR,
            activeProfileId = profileId,
            errorCode = errorCode,
        )
        stopForegroundAndSelf()
    }

    private fun stopTunnelLocked(emitDisconnected: Boolean) {
        synchronized(serviceLock) {
            stopTunnelInternal(emitDisconnected = emitDisconnected)
        }
    }

    private fun stopTunnelInternal(emitDisconnected: Boolean) {
        val currentProfile = activeProfileId
        val hasActiveResources = commandServer != null || tunInterface != null || platformInterface != null

        if (emitDisconnected && hasActiveResources) {
            VpnStateStore.update(
                status = VpnStateStore.STATUS_DISCONNECTING,
                activeProfileId = currentProfile,
            )
        }

        val server = commandServer
        commandServer = null
        if (server != null) {
            runCatching { server.closeService() }
            runCatching { server.close() }
        }

        val platform = platformInterface
        platformInterface = null
        if (platform != null) {
            runCatching { platform.releaseMonitors() }
        }

        val pfd = tunInterface
        tunInterface = null
        if (pfd != null) {
            runCatching { pfd.close() }
        }

        activeProfileId = null
        if (emitDisconnected) {
            VpnStateStore.update(status = VpnStateStore.STATUS_DISCONNECTED)
        }
    }

    private fun ensureLibboxSetup() {
        if (libboxInitialized.get()) {
            return
        }
        synchronized(libboxSetupLock) {
            if (libboxInitialized.get()) {
                return
            }
            val workingDir = File(filesDir, "singbox").apply { mkdirs() }
            val setupOptions = SetupOptions().apply {
                basePath = filesDir.absolutePath
                workingPath = workingDir.absolutePath
                tempPath = cacheDir.absolutePath
                fixAndroidStack = true
                debug = false
                logMaxLines = 0
            }
            Libbox.setup(setupOptions)
            libboxInitialized.set(true)
        }
    }

    private fun promoteToForeground() {
        ensureNotificationChannel()
        val notification = buildForegroundNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun stopForegroundAndSelf() {
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        }
        stopSelf()
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return
        }
        val manager = getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(NOTIFICATION_CHANNEL_ID) != null) {
            return
        }
        val channel = NotificationChannel(
            NOTIFICATION_CHANNEL_ID,
            NOTIFICATION_CHANNEL_NAME,
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            setShowBadge(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun buildForegroundNotification(): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, NOTIFICATION_CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        return builder
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle("ELARABY VPN")
            .setContentText("VPN service active")
            .setOngoing(true)
            .build()
    }

    companion object {
        const val ACTION_START = "com.elaraby.vpn.action.START"
        const val ACTION_STOP = "com.elaraby.vpn.action.STOP"

        private const val NOTIFICATION_CHANNEL_ID = "elaraby_vpn_status"
        private const val NOTIFICATION_CHANNEL_NAME = "VPN Status"
        private const val NOTIFICATION_ID = 1001

        private val libboxSetupLock = Any()
        private val libboxInitialized = AtomicBoolean(false)
    }
}