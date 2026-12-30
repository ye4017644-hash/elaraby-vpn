package com.elaraby.vpn.vpn

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import com.elaraby.vpn.MainActivity
import com.elaraby.vpn.R
import libXray.DialerController
import libXray.LibXray
import org.json.JSONObject
import java.net.Inet4Address
import java.net.Inet6Address
import java.net.URI
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

class ElarabyVpnService : VpnService() {

    private val workerExecutor: ExecutorService = Executors.newSingleThreadExecutor()
    private val serviceLock = Any()

    @Volatile
    private var latestStartId: Int = -1

    private var tunInterface: ParcelFileDescriptor? = null
    private var activeProfileId: String? = null
    private var xrayStarted: Boolean = false
    private var dnsConfigured: Boolean = false

    private val dialerController = object : DialerController {
        override fun protectFd(fd: Long): Boolean {
            if (fd < 0L || fd > Int.MAX_VALUE.toLong()) {
                return false
            }
            return protect(fd.toInt())
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        latestStartId = startId
        when (intent?.action) {
            ACTION_STOP -> {
                VpnStateStore.clearPendingStart()
                workerExecutor.execute {
                    if (latestStartId != startId) return@execute
                    stopTunnelLocked(emitDisconnected = true)
                    stopForegroundAndSelf(expectedStartId = startId)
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
                    stopForegroundAndSelf(expectedStartId = startId)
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
            updateForegroundNotification(connectedAtEpochMs = null)

            val configRoot = try {
                JSONObject(pending.configJson)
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
                LibXray.registerDialerController(dialerController)
                LibXray.registerListenerController(dialerController)

                val physicalDns = resolvePhysicalDnsEndpoint(connectivityManager)
                LibXray.setDNS(dialerController, physicalDns)
                dnsConfigured = true

                val pfd = establishTunInterface(configRoot)
                tunInterface = pfd

                val env = configRoot.optJSONObject("env") ?: JSONObject()
                env.put(ENV_XRAY_TUN_FD, pfd.fd.toString())
                configRoot.put("env", env)

                xrayStarted = true
                val runResponse = invokeLibXray(
                    method = METHOD_RUN_XRAY,
                    payload = JSONObject().put("xrayJson", configRoot.toString()),
                )
                if (!isInvokeSuccess(runResponse)) {
                    handleStartFailureLocked(
                        profileId = pending.profileId,
                        errorCode = VpnStateStore.ERROR_RUNTIME_START_FAILED,
                    )
                    return
                }

                val stateResponse = invokeLibXray(
                    method = METHOD_GET_XRAY_STATE,
                    payload = JSONObject(),
                )
                if (!isXrayRunning(stateResponse)) {
                    handleStartFailureLocked(
                        profileId = pending.profileId,
                        errorCode = VpnStateStore.ERROR_RUNTIME_START_FAILED,
                    )
                    return
                }

                val connectedAtEpochMs = System.currentTimeMillis()
                val connectedAtElapsedMs = SystemClock.elapsedRealtime()
                VpnStateStore.update(
                    status = VpnStateStore.STATUS_CONNECTED,
                    activeProfileId = pending.profileId,
                    connectedAtEpochMs = connectedAtEpochMs,
                    connectedAtElapsedMs = connectedAtElapsedMs,
                )
                updateForegroundNotification(connectedAtEpochMs = connectedAtEpochMs)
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
        val hasActiveResources = xrayStarted || dnsConfigured || tunInterface != null

        if (emitDisconnected && hasActiveResources) {
            VpnStateStore.update(
                status = VpnStateStore.STATUS_DISCONNECTING,
                activeProfileId = currentProfile,
            )
        }

        if (xrayStarted) {
            xrayStarted = false
            runCatching {
                invokeLibXray(method = METHOD_STOP_XRAY, payload = JSONObject())
            }
        }

        if (dnsConfigured) {
            dnsConfigured = false
            runCatching { LibXray.resetDNS() }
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

    private fun establishTunInterface(configRoot: JSONObject): ParcelFileDescriptor {
        val mtu = extractTunMtu(configRoot)
        val tunDnsIpv4 = extractTunDnsIpv4(configRoot)

        val builder = Builder()
            .setSession("ELARABY VPN")
            .setMtu(mtu)
            .addAddress(TUN_IPV4_ADDRESS, TUN_IPV4_PREFIX)
            .addAddress(TUN_IPV6_ADDRESS, TUN_IPV6_PREFIX)
            .addRoute("0.0.0.0", 0)
            .addRoute("::", 0)
            .addDnsServer(tunDnsIpv4)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            builder.setMetered(false)
        }

        try {
            builder.addDisallowedApplication(packageName)
        } catch (_: PackageManager.NameNotFoundException) {
            throw IllegalStateException("DISALLOW_SELF_FAILED")
        }

        return builder.establish() ?: throw IllegalStateException("TUN_ESTABLISH_FAILED")
    }

    private fun extractTunMtu(configRoot: JSONObject): Int {
        val inbounds = configRoot.optJSONArray("inbounds") ?: return DEFAULT_TUN_MTU
        for (i in 0 until inbounds.length()) {
            val inbound = inbounds.optJSONObject(i) ?: continue
            if (inbound.optString("protocol") == "tun") {
                val settings = inbound.optJSONObject("settings")
                val mtu = settings?.optInt("mtu", DEFAULT_TUN_MTU) ?: DEFAULT_TUN_MTU
                if (mtu in MIN_TUN_MTU..MAX_TUN_MTU) {
                    return mtu
                }
            }
        }
        return DEFAULT_TUN_MTU
    }

    private fun extractTunDnsIpv4(configRoot: JSONObject): String {
        val dns = configRoot.optJSONObject("dns") ?: return DEFAULT_TUN_DNS_IPV4
        val servers = dns.optJSONArray("servers") ?: return DEFAULT_TUN_DNS_IPV4
        for (i in 0 until servers.length()) {
            val raw = when (val entry = servers.opt(i)) {
                is String -> entry.trim()
                is JSONObject -> entry.optString("address", "").trim()
                else -> ""
            }
            if (raw.isEmpty()) continue
            val host = runCatching {
                if (raw.contains("://")) URI(raw).host else raw
            }.getOrNull()?.trim() ?: continue
            if (isIpv4Literal(host)) {
                return host
            }
        }
        return DEFAULT_TUN_DNS_IPV4
    }

    private fun isIpv4Literal(host: String): Boolean {
        val parts = host.split('.')
        if (parts.size != 4) return false
        for (part in parts) {
            val value = part.toIntOrNull() ?: return false
            if (value !in 0..255) return false
        }
        return true
    }

    private fun resolvePhysicalDnsEndpoint(connectivityManager: ConnectivityManager): String {
        val network = findActivePhysicalNetwork(connectivityManager) ?: return DEFAULT_BOOTSTRAP_DNS_ENDPOINT
        val linkProps = connectivityManager.getLinkProperties(network) ?: return DEFAULT_BOOTSTRAP_DNS_ENDPOINT
        val dnsServers = linkProps.dnsServers
        if (dnsServers.isEmpty()) {
            return DEFAULT_BOOTSTRAP_DNS_ENDPOINT
        }

        val ipv4 = dnsServers.firstOrNull { it is Inet4Address }?.hostAddress
        if (!ipv4.isNullOrBlank()) {
            return "$ipv4:53"
        }

        val ipv6 = dnsServers.firstOrNull { it is Inet6Address }?.hostAddress
        if (!ipv6.isNullOrBlank()) {
            val cleanIpv6 = ipv6.substringBefore('%')
            return "[$cleanIpv6]:53"
        }

        return DEFAULT_BOOTSTRAP_DNS_ENDPOINT
    }

    private fun findActivePhysicalNetwork(connectivityManager: ConnectivityManager): Network? {
        val active = connectivityManager.activeNetwork
        if (active != null && isUsablePhysicalNetwork(connectivityManager, active)) {
            return active
        }
        return connectivityManager.allNetworks.firstOrNull { network ->
            isUsablePhysicalNetwork(connectivityManager, network)
        }
    }

    private fun isUsablePhysicalNetwork(
        connectivityManager: ConnectivityManager,
        network: Network,
    ): Boolean {
        val caps = connectivityManager.getNetworkCapabilities(network) ?: return false
        return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
            !caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
    }

    private fun invokeLibXray(method: String, payload: JSONObject): JSONObject? {
        val request = JSONObject()
            .put("apiVersion", LibXray.LibXrayAPIVersion)
            .put("method", method)
            .put("payload", payload)
        val rawResponse = LibXray.invoke(request.toString())
        if (rawResponse.isNullOrBlank()) {
            return null
        }
        return runCatching { JSONObject(rawResponse) }.getOrNull()
    }

    private fun isInvokeSuccess(response: JSONObject?): Boolean {
        if (response == null) return false
        val success = response.optBoolean("success", false)
        val error = response.optString("error", "")
        return success && error.isEmpty()
    }

    private fun isXrayRunning(response: JSONObject?): Boolean {
        if (!isInvokeSuccess(response)) return false
        val data = response?.optJSONObject("data") ?: return false
        return data.optBoolean("running", false)
    }

    private fun promoteToForeground() {
        ensureNotificationChannel()
        val notification = buildForegroundNotification(connectedAtEpochMs = null)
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

    private fun updateForegroundNotification(connectedAtEpochMs: Long?) {
        runCatching {
            val manager = getSystemService(NotificationManager::class.java) ?: return
            manager.notify(
                NOTIFICATION_ID,
                buildForegroundNotification(connectedAtEpochMs = connectedAtEpochMs),
            )
        }
    }

    private fun stopForegroundAndSelf(expectedStartId: Int? = null) {
        if (expectedStartId != null && latestStartId != expectedStartId) {
            return
        }
        runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        }
        if (expectedStartId != null) {
            stopSelf(expectedStartId)
        } else {
            stopSelf()
        }
    }

    private fun ensureNotificationChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return
        }
        val manager = getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(LEGACY_NOTIFICATION_CHANNEL_ID) != null) {
            manager.deleteNotificationChannel(LEGACY_NOTIFICATION_CHANNEL_ID)
        }
        if (manager.getNotificationChannel(NOTIFICATION_CHANNEL_ID) != null) {
            return
        }
        val channel = NotificationChannel(
            NOTIFICATION_CHANNEL_ID,
            NOTIFICATION_CHANNEL_NAME,
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            setShowBadge(false)
            setSound(null, null)
            enableVibration(false)
            enableLights(false)
        }
        manager.createNotificationChannel(channel)
    }

    private fun pendingIntentFlags(): Int {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
    }

    private fun buildForegroundNotification(connectedAtEpochMs: Long?): Notification {
        val openAppIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentPendingIntent = PendingIntent.getActivity(
            this,
            NOTIFICATION_CONTENT_REQUEST_CODE,
            openAppIntent,
            pendingIntentFlags(),
        )

        val stopIntent = Intent(this, ElarabyVpnService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPendingIntent = PendingIntent.getService(
            this,
            NOTIFICATION_STOP_REQUEST_CODE,
            stopIntent,
            pendingIntentFlags(),
        )

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, NOTIFICATION_CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            val stopAction = Notification.Action.Builder(
                null,
                NOTIFICATION_ACTION_DISCONNECT,
                stopPendingIntent,
            ).build()
            builder.addAction(stopAction)
        } else {
            @Suppress("DEPRECATION")
            builder.addAction(0, NOTIFICATION_ACTION_DISCONNECT, stopPendingIntent)
        }

        builder
            .setSmallIcon(R.drawable.ic_stat_elaraby_vpn)
            .setLargeIcon(createNotificationLargeIcon())
            .setContentTitle("ELARABY VPN")
            .setContentText(
                if (connectedAtEpochMs != null) {
                    NOTIFICATION_TEXT_ACTIVE
                } else {
                    NOTIFICATION_TEXT_CONNECTING
                },
            )
            .setCategory(Notification.CATEGORY_SERVICE)
            .setContentIntent(contentPendingIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)

        if (connectedAtEpochMs != null) {
            builder
                .setShowWhen(true)
                .setUsesChronometer(true)
                .setWhen(connectedAtEpochMs)
        } else {
            builder
                .setShowWhen(false)
                .setUsesChronometer(false)
        }

        return builder.build()
    }

    private fun createNotificationLargeIcon(): Bitmap {
        val size = 192
        val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val background = getDrawable(R.drawable.ic_launcher_background)
        background?.setBounds(0, 0, size, size)
        background?.draw(canvas)
        val foreground = getDrawable(R.drawable.ic_launcher_foreground)
        foreground?.setBounds(0, 0, size, size)
        foreground?.draw(canvas)
        return bitmap
    }

    companion object {
        const val ACTION_START = "com.elaraby.vpn.action.START"
        const val ACTION_STOP = "com.elaraby.vpn.action.STOP"

        private const val LEGACY_NOTIFICATION_CHANNEL_ID = "elaraby_vpn_status"
        private const val NOTIFICATION_CHANNEL_ID = "elaraby_vpn_status_v2"
        private const val NOTIFICATION_CHANNEL_NAME = "VPN Status"
        private const val NOTIFICATION_TEXT_ACTIVE = "VPN service active"
        private const val NOTIFICATION_TEXT_CONNECTING = "Connecting..."
        private const val NOTIFICATION_ACTION_DISCONNECT = "Disconnect"
        private const val NOTIFICATION_ID = 1001
        private const val NOTIFICATION_CONTENT_REQUEST_CODE = 1002
        private const val NOTIFICATION_STOP_REQUEST_CODE = 1003

        private const val ENV_XRAY_TUN_FD = "xray.tun.fd"
        private const val METHOD_RUN_XRAY = "runXray"
        private const val METHOD_STOP_XRAY = "stopXray"
        private const val METHOD_GET_XRAY_STATE = "getXrayState"

        private const val TUN_IPV4_ADDRESS = "172.19.0.1"
        private const val TUN_IPV4_PREFIX = 30
        private const val TUN_IPV6_ADDRESS = "fdfe:dcba:9876::1"
        private const val TUN_IPV6_PREFIX = 126
        private const val DEFAULT_TUN_MTU = 1500
        private const val MIN_TUN_MTU = 1280
        private const val MAX_TUN_MTU = 9000
        private const val DEFAULT_TUN_DNS_IPV4 = "1.1.1.1"
        private const val DEFAULT_BOOTSTRAP_DNS_ENDPOINT = "1.1.1.1:53"
    }
}