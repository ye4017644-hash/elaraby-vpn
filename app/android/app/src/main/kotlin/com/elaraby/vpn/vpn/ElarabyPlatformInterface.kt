package com.elaraby.vpn.vpn

import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.IpPrefix
import android.net.LinkProperties
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import io.nekohasekai.libbox.BridgeOptions
import io.nekohasekai.libbox.BridgeSession
import io.nekohasekai.libbox.ConnectionOwner
import io.nekohasekai.libbox.InterfaceUpdateListener
import io.nekohasekai.libbox.Libbox
import io.nekohasekai.libbox.LocalDNSTransport
import io.nekohasekai.libbox.NeighborUpdateListener
import io.nekohasekai.libbox.NetworkInterface as LibboxNetworkInterface
import io.nekohasekai.libbox.NetworkInterfaceIterator
import io.nekohasekai.libbox.Notification
import io.nekohasekai.libbox.PlatformInterface
import io.nekohasekai.libbox.PlatformUser
import io.nekohasekai.libbox.RoutePrefixIterator
import io.nekohasekai.libbox.ShellSession
import io.nekohasekai.libbox.StringIterator
import io.nekohasekai.libbox.TunOptions
import io.nekohasekai.libbox.WIFIState
import java.net.InetAddress
import java.net.NetworkInterface as JavaNetworkInterface

/**
 * Android PlatformInterface implementation matching sing-box v1.14.10 (libbox.aar).
 *
 * Security invariants:
 * - Zero Logcat output.
 * - Protects outbound sockets via VpnService.protect(fd).
 * - Monitors only underlying non-VPN networks to avoid routing loops.
 */
class ElarabyPlatformInterface(
    private val vpnService: VpnService,
    private val connectivityManager: ConnectivityManager,
    private val onTunOpened: (ParcelFileDescriptor) -> Unit,
) : PlatformInterface {

    private val monitorLock = Any()
    private var defaultNetworkCallback: ConnectivityManager.NetworkCallback? = null
    private var defaultInterfaceListener: InterfaceUpdateListener? = null
    private var activePhysicalNetwork: Network? = null

    override fun usePlatformAutoDetectInterfaceControl(): Boolean = true

    override fun autoDetectInterfaceControl(fd: Int) {
        if (!vpnService.protect(fd)) {
            throw IllegalStateException("SOCKET_PROTECT_FAILED")
        }
    }

    override fun openTun(options: TunOptions?): Int {
        if (options == null) {
            throw IllegalArgumentException("TUN_OPTIONS_NULL")
        }

        val builder = vpnService.Builder()
            .setSession("ELARABY VPN")
            .setMtu(options.mtu)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            builder.setMetered(false)
        }

        options.inet4Address?.forEachPrefix { address, prefix ->
            builder.addAddress(address, prefix)
        }
        options.inet6Address?.forEachPrefix { address, prefix ->
            builder.addAddress(address, prefix)
        }

        if (options.autoRoute) {
            options.dnsServerAddress?.forEachString { dnsAddress ->
                if (dnsAddress.isNotEmpty()) {
                    builder.addDnsServer(dnsAddress)
                }
            }

            configureRoutes(builder, options)
            configureAppRouting(builder, options)
        }

        val pfd = builder.establish() ?: throw IllegalStateException("TUN_ESTABLISH_FAILED")
        onTunOpened(pfd)
        return pfd.fd
    }

    override fun startDefaultInterfaceMonitor(listener: InterfaceUpdateListener?) {
        if (listener == null) {
            return
        }

        synchronized(monitorLock) {
            unregisterNetworkCallbackLocked()
            defaultInterfaceListener = listener

            val callback = object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) {
                    handleNetworkUpdate(network)
                }

                override fun onCapabilitiesChanged(
                    network: Network,
                    networkCapabilities: NetworkCapabilities,
                ) {
                    handleNetworkUpdate(network)
                }

                override fun onLinkPropertiesChanged(
                    network: Network,
                    linkProperties: LinkProperties,
                ) {
                    handleNetworkUpdate(network)
                }

                override fun onLost(network: Network) {
                    synchronized(monitorLock) {
                        if (activePhysicalNetwork == network) {
                            activePhysicalNetwork = null
                            defaultInterfaceListener?.updateDefaultInterface("", -1, false, false)
                        }
                    }
                }
            }

            val request = NetworkRequest.Builder()
                .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
                .addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
                .build()

            defaultNetworkCallback = callback
            connectivityManager.registerNetworkCallback(request, callback)

            val current = findActivePhysicalNetwork()
            if (current != null) {
                handleNetworkUpdate(current)
            }
        }
    }

    override fun closeDefaultInterfaceMonitor(listener: InterfaceUpdateListener?) {
        synchronized(monitorLock) {
            unregisterNetworkCallbackLocked()
            defaultInterfaceListener = null
            activePhysicalNetwork = null
        }
    }

    fun releaseMonitors() {
        closeDefaultInterfaceMonitor(null)
    }

    override fun getInterfaces(): NetworkInterfaceIterator {
        val result = ArrayList<LibboxNetworkInterface>()
        val networks = connectivityManager.allNetworks

        for (network in networks) {
            val caps = connectivityManager.getNetworkCapabilities(network) ?: continue
            if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) {
                continue
            }
            val linkProps = connectivityManager.getLinkProperties(network) ?: continue
            val ifaceName = linkProps.interfaceName ?: continue
            if (ifaceName.isEmpty()) {
                continue
            }

            val javaIface = runCatching { JavaNetworkInterface.getByName(ifaceName) }.getOrNull()
            val libIface = LibboxNetworkInterface().apply {
                name = ifaceName
                index = javaIface?.index ?: -1
                mtu = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && linkProps.mtu > 0) {
                    linkProps.mtu
                } else {
                    javaIface?.mtu ?: 1500
                }
                type = mapInterfaceType(caps)
                metered = !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
                addresses = ListStringIterator(
                    linkProps.linkAddresses.mapNotNull { addr ->
                        val host = addr.address?.hostAddress ?: return@mapNotNull null
                        "$host/${addr.prefixLength}"
                    },
                )
                dnsServer = ListStringIterator(
                    linkProps.dnsServers.mapNotNull { it.hostAddress },
                )
            }
            result.add(libIface)
        }

        return ListNetworkInterfaceIterator(result)
    }

    override fun includeAllNetworks(): Boolean = false

    override fun underNetworkExtension(): Boolean = false

    override fun underAppStore(): Boolean = false

    override fun usePlatformBridge(): Boolean = false

    override fun usePlatformShell(): Boolean = false

    override fun localDNSTransport(): LocalDNSTransport? = null

    override fun readWIFIState(): WIFIState? = null

    override fun tailscaleHostname(): String = ""

    override fun clearDNSCache() {
        // No-op on Android.
    }

    override fun registerMyInterface(name: String?) {
        // No-op on Android.
    }

    override fun sendNotification(notification: Notification?) {
        // Managed by ElarabyVpnService with a privacy-safe static notification.
    }

    override fun cancelNotification(identifier: String?, id: Int) {
        // No-op.
    }

    override fun startNeighborMonitor(listener: NeighborUpdateListener?) {
        // Not used.
    }

    override fun closeNeighborMonitor(listener: NeighborUpdateListener?) {
        // Not used.
    }

    override fun findConnectionOwner(
        ipProtocol: Int,
        sourceAddress: String?,
        sourcePort: Int,
        destinationAddress: String?,
        destinationPort: Int,
    ): ConnectionOwner {
        throw UnsupportedOperationException("UNSUPPORTED")
    }

    override fun createBridge(options: BridgeOptions?): BridgeSession {
        throw UnsupportedOperationException("UNSUPPORTED")
    }

    override fun checkPlatformShell() {
        throw UnsupportedOperationException("UNSUPPORTED")
    }

    override fun lookupSFTPServer(): String {
        throw UnsupportedOperationException("UNSUPPORTED")
    }

    override fun lookupUser(name: String?): PlatformUser {
        throw UnsupportedOperationException("UNSUPPORTED")
    }

    override fun openShellSession(
        user: PlatformUser?,
        command: String?,
        args: StringIterator?,
        workDir: String?,
        rows: Int,
        cols: Int,
    ): ShellSession {
        throw UnsupportedOperationException("UNSUPPORTED")
    }

    override fun readSystemSSHHostKey(): String {
        throw UnsupportedOperationException("UNSUPPORTED")
    }

    private fun configureRoutes(builder: VpnService.Builder, options: TunOptions) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            var hasV4Explicit = false
            options.inet4RouteAddress?.forEachPrefix { address, prefix ->
                hasV4Explicit = true
                builder.addRoute(address, prefix)
            }
            if (!hasV4Explicit) {
                builder.addRoute("0.0.0.0", 0)
            }
            options.inet4RouteExcludeAddress?.forEachPrefix { address, prefix ->
                runCatching {
                    builder.excludeRoute(IpPrefix(InetAddress.getByName(address), prefix))
                }
            }

            var hasV6Explicit = false
            options.inet6RouteAddress?.forEachPrefix { address, prefix ->
                hasV6Explicit = true
                builder.addRoute(address, prefix)
            }
            if (!hasV6Explicit) {
                builder.addRoute("::", 0)
            }
            options.inet6RouteExcludeAddress?.forEachPrefix { address, prefix ->
                runCatching {
                    builder.excludeRoute(IpPrefix(InetAddress.getByName(address), prefix))
                }
            }
        } else {
            var hasV4Range = false
            options.inet4RouteRange?.forEachPrefix { address, prefix ->
                hasV4Range = true
                builder.addRoute(address, prefix)
            }
            if (!hasV4Range) {
                builder.addRoute("0.0.0.0", 0)
            }

            var hasV6Range = false
            options.inet6RouteRange?.forEachPrefix { address, prefix ->
                hasV6Range = true
                builder.addRoute(address, prefix)
            }
            if (!hasV6Range) {
                builder.addRoute("::", 0)
            }
        }
    }

    private fun configureAppRouting(builder: VpnService.Builder, options: TunOptions) {
        var hasIncludePackages = false
        options.includePackage?.forEachString { pkg ->
            if (pkg.isNotEmpty()) {
                hasIncludePackages = true
                try {
                    builder.addAllowedApplication(pkg)
                } catch (_: PackageManager.NameNotFoundException) {
                    // Ignore missing package.
                }
            }
        }

        if (!hasIncludePackages) {
            options.excludePackage?.forEachString { pkg ->
                if (pkg.isNotEmpty()) {
                    try {
                        builder.addDisallowedApplication(pkg)
                    } catch (_: PackageManager.NameNotFoundException) {
                        // Ignore missing package.
                    }
                }
            }
        }
    }

    private fun findActivePhysicalNetwork(): Network? {
        val active = connectivityManager.activeNetwork
        if (active != null) {
            val caps = connectivityManager.getNetworkCapabilities(active)
            if (caps != null &&
                caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                !caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
            ) {
                return active
            }
        }

        return connectivityManager.allNetworks.firstOrNull { network ->
            val caps = connectivityManager.getNetworkCapabilities(network)
            caps != null &&
                caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                !caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
        }
    }

    private fun handleNetworkUpdate(network: Network) {
        val caps = connectivityManager.getNetworkCapabilities(network) ?: return
        if (caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) {
            return
        }
        val linkProps = connectivityManager.getLinkProperties(network) ?: return
        val ifaceName = linkProps.interfaceName ?: return
        if (ifaceName.isEmpty()) {
            return
        }

        val ifaceIndex = runCatching {
            JavaNetworkInterface.getByName(ifaceName)?.index ?: -1
        }.getOrDefault(-1)
        val isExpensive = !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)

        synchronized(monitorLock) {
            activePhysicalNetwork = network
            defaultInterfaceListener?.updateDefaultInterface(
                ifaceName,
                ifaceIndex,
                isExpensive,
                false,
            )
        }
    }

    private fun unregisterNetworkCallbackLocked() {
        val cb = defaultNetworkCallback ?: return
        defaultNetworkCallback = null
        runCatching { connectivityManager.unregisterNetworkCallback(cb) }
    }

    private fun mapInterfaceType(caps: NetworkCapabilities): Int {
        return when {
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) -> Libbox.InterfaceTypeWIFI
            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> Libbox.InterfaceTypeCellular
            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> Libbox.InterfaceTypeEthernet
            else -> Libbox.InterfaceTypeOther
        }
    }

    private inline fun RoutePrefixIterator.forEachPrefix(action: (String, Int) -> Unit) {
        while (hasNext()) {
            val item = next() ?: continue
            val addr = item.address()
            if (!addr.isNullOrEmpty()) {
                action(addr, item.prefix())
            }
        }
    }

    private inline fun StringIterator.forEachString(action: (String) -> Unit) {
        while (hasNext()) {
            val item = next()
            if (item != null) {
                action(item)
            }
        }
    }

    private class ListStringIterator(private val items: List<String>) : StringIterator {
        private var cursor = 0
        override fun hasNext(): Boolean = cursor < items.size
        override fun len(): Int = items.size
        override fun next(): String = items[cursor++]
    }

    private class ListNetworkInterfaceIterator(
        private val items: List<LibboxNetworkInterface>,
    ) : NetworkInterfaceIterator {
        private var cursor = 0
        override fun hasNext(): Boolean = cursor < items.size
        override fun next(): LibboxNetworkInterface = items[cursor++]
    }
}