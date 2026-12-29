package com.elaraby.vpn

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.elaraby.vpn.security.AndroidKeystoreKeyWrapper
import com.elaraby.vpn.security.KeystoreOperationException
import com.elaraby.vpn.vpn.ElarabyVpnService
import com.elaraby.vpn.vpn.VpnStateSnapshot
import com.elaraby.vpn.vpn.VpnStateStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

class MainActivity : FlutterActivity() {

    private data class PendingPermissionRequest(
        val profileId: String,
        val configJson: String,
        val result: MethodChannel.Result,
    )

    private val mainHandler = Handler(Looper.getMainLooper())
    private val keystoreExecutor: ExecutorService = Executors.newSingleThreadExecutor()
    private val keystoreWrapper = AndroidKeystoreKeyWrapper()

    private var pendingPermissionRequest: PendingPermissionRequest? = null
    private var pendingNotificationPermissionResult: MethodChannel.Result? = null
    private var vpnStateListener: ((VpnStateSnapshot) -> Unit)? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, KEYSTORE_CHANNEL_NAME).setMethodCallHandler { call, result ->
            when (call.method) {
                METHOD_WRAP_KEY -> handleWrapKey(call.arguments, result)
                METHOD_UNWRAP_KEY -> handleUnwrapKey(call.arguments, result)
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, STORAGE_CHANNEL_NAME).setMethodCallHandler { call, result ->
            when (call.method) {
                METHOD_GET_APP_STORAGE_DIR -> {
                    val dir = filesDir?.absolutePath
                    if (dir.isNullOrBlank()) {
                        result.error(ERROR_STORAGE_DIR_UNAVAILABLE, null, null)
                    } else {
                        result.success(dir)
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, DEVICE_INFO_CHANNEL_NAME).setMethodCallHandler { call, result ->
            when (call.method) {
                METHOD_GET_DEVICE_INFO -> {
                    result.success(
                        mapOf(
                            "deviceOs" to "Android",
                            "osVersion" to (Build.VERSION.RELEASE?.trim().orEmpty()),
                            "deviceModel" to resolveDeviceModel(),
                        ),
                    )
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, VPN_CHANNEL_NAME).setMethodCallHandler { call, result ->
            when (call.method) {
                METHOD_VPN_START -> handleVpnStart(call.arguments, result)
                METHOD_VPN_STOP -> handleVpnStop(result)
                METHOD_VPN_GET_STATE -> result.success(VpnStateStore.currentState().toChannelMap())
                METHOD_REQUEST_NOTIFICATION_PERMISSION -> handleRequestNotificationPermission(result)
                else -> result.notImplemented()
            }
        }

        EventChannel(messenger, VPN_STATE_CHANNEL_NAME).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    unregisterVpnStateListener()
                    if (events == null) {
                        return
                    }
                    val listener: (VpnStateSnapshot) -> Unit = { snapshot ->
                        mainHandler.post {
                            events.success(snapshot.toChannelMap())
                        }
                    }
                    vpnStateListener = listener
                    VpnStateStore.addListener(listener)
                    events.success(VpnStateStore.currentState().toChannelMap())
                }

                override fun onCancel(arguments: Any?) {
                    unregisterVpnStateListener()
                }
            },
        )
    }

    private fun resolveDeviceModel(): String {
        val manufacturer = Build.MANUFACTURER?.trim().orEmpty()
        val model = Build.MODEL?.trim().orEmpty()
        if (model.isEmpty()) return manufacturer
        if (manufacturer.isEmpty()) return model
        return if (model.startsWith(manufacturer, ignoreCase = true)) {
            model
        } else {
            "$manufacturer $model"
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQUEST_CODE_VPN_PERMISSION) {
            val pending = pendingPermissionRequest
            pendingPermissionRequest = null
            if (pending == null) {
                return
            }

            if (resultCode == Activity.RESULT_OK) {
                launchVpnStart(pending.profileId, pending.configJson, pending.result)
            } else {
                VpnStateStore.clearPendingStart()
                pending.result.error(ERROR_VPN_PERMISSION_DENIED, null, null)
            }
            return
        }

        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (requestCode == REQUEST_CODE_NOTIFICATION_PERMISSION) {
            val pendingResult = pendingNotificationPermissionResult
            pendingNotificationPermissionResult = null
            if (pendingResult != null) {
                val granted = grantResults.isNotEmpty() &&
                    grantResults[0] == PackageManager.PERMISSION_GRANTED
                pendingResult.success(granted)
            }
            return
        }

        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun onDestroy() {
        unregisterVpnStateListener()
        pendingPermissionRequest = null
        pendingNotificationPermissionResult = null
        keystoreExecutor.shutdown()
        super.onDestroy()
    }

    private fun handleRequestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(true)
            return
        }

        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }

        if (pendingNotificationPermissionResult != null) {
            result.success(false)
            return
        }

        pendingNotificationPermissionResult = result
        try {
            requestPermissions(
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                REQUEST_CODE_NOTIFICATION_PERMISSION,
            )
        } catch (_: Exception) {
            pendingNotificationPermissionResult = null
            result.success(false)
        }
    }

    private fun handleVpnStart(arguments: Any?, result: MethodChannel.Result) {
        val args = arguments as? Map<*, *>
        val profileId = (args?.get(ARG_PROFILE_ID) as? String)?.trim().orEmpty()
        val configJson = (args?.get(ARG_CONFIG_JSON) as? String)?.trim().orEmpty()

        if (profileId.isEmpty() || configJson.isEmpty()) {
            result.error(ERROR_INVALID_CONFIG, null, null)
            return
        }

        if (pendingPermissionRequest != null) {
            result.error(ERROR_RUNTIME_START_FAILED, null, null)
            return
        }

        val prepareIntent = try {
            VpnService.prepare(this)
        } catch (_: Exception) {
            result.error(ERROR_RUNTIME_START_FAILED, null, null)
            return
        }

        if (prepareIntent != null) {
            pendingPermissionRequest = PendingPermissionRequest(
                profileId = profileId,
                configJson = configJson,
                result = result,
            )
            try {
                @Suppress("DEPRECATION")
                startActivityForResult(prepareIntent, REQUEST_CODE_VPN_PERMISSION)
            } catch (_: Exception) {
                pendingPermissionRequest = null
                result.error(ERROR_RUNTIME_START_FAILED, null, null)
            }
            return
        }

        launchVpnStart(profileId, configJson, result)
    }

    private fun launchVpnStart(
        profileId: String,
        configJson: String,
        result: MethodChannel.Result,
    ) {
        VpnStateStore.stageStart(profileId = profileId, configJson = configJson)
        val startIntent = Intent(this, ElarabyVpnService::class.java).apply {
            action = ElarabyVpnService.ACTION_START
        }

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                startForegroundService(startIntent)
            } else {
                startService(startIntent)
            }
            result.success(null)
        } catch (_: Exception) {
            VpnStateStore.clearPendingStart()
            result.error(ERROR_RUNTIME_START_FAILED, null, null)
        }
    }

    private fun handleVpnStop(result: MethodChannel.Result) {
        val pending = pendingPermissionRequest
        if (pending != null) {
            pendingPermissionRequest = null
            pending.result.error(ERROR_VPN_PERMISSION_DENIED, null, null)
        }

        VpnStateStore.clearPendingStart()

        val currentStatus = VpnStateStore.currentState().status
        if (currentStatus == VpnStateStore.STATUS_ERROR) {
            VpnStateStore.update(status = VpnStateStore.STATUS_DISCONNECTED)
            result.success(null)
            return
        }
        if (currentStatus == VpnStateStore.STATUS_DISCONNECTED) {
            result.success(null)
            return
        }

        val stopIntent = Intent(this, ElarabyVpnService::class.java).apply {
            action = ElarabyVpnService.ACTION_STOP
        }

        try {
            startService(stopIntent)
            result.success(null)
        } catch (_: Exception) {
            result.error(ERROR_RUNTIME_STOP_FAILED, null, null)
        }
    }

    private fun unregisterVpnStateListener() {
        val listener = vpnStateListener ?: return
        vpnStateListener = null
        VpnStateStore.removeListener(listener)
    }

    private fun handleWrapKey(arguments: Any?, result: MethodChannel.Result) {
        val rawKey = arguments as? ByteArray
        if (rawKey == null) {
            result.error(AndroidKeystoreKeyWrapper.ERROR_INVALID_KEY_LENGTH, null, null)
            return
        }

        val inputCopy = rawKey.copyOf()
        try {
            keystoreExecutor.execute {
                try {
                    val wrapped = keystoreWrapper.wrapKey(inputCopy)
                    mainHandler.post { result.success(wrapped) }
                } catch (e: KeystoreOperationException) {
                    mainHandler.post { result.error(e.errorCode, null, null) }
                } catch (_: Exception) {
                    mainHandler.post {
                        result.error(
                            AndroidKeystoreKeyWrapper.ERROR_KEY_WRAP_FAILED,
                            null,
                            null,
                        )
                    }
                } finally {
                    inputCopy.fill(0)
                }
            }
        } catch (_: RejectedExecutionException) {
            inputCopy.fill(0)
            result.error(AndroidKeystoreKeyWrapper.ERROR_KEY_WRAP_FAILED, null, null)
        }
    }

    private fun handleUnwrapKey(arguments: Any?, result: MethodChannel.Result) {
        val wrappedKey = arguments as? ByteArray
        if (wrappedKey == null || wrappedKey.isEmpty()) {
            result.error(AndroidKeystoreKeyWrapper.ERROR_KEY_UNWRAP_FAILED, null, null)
            return
        }

        val inputCopy = wrappedKey.copyOf()
        try {
            keystoreExecutor.execute {
                try {
                    val unwrapped = keystoreWrapper.unwrapKey(inputCopy)
                    mainHandler.post { result.success(unwrapped) }
                } catch (e: KeystoreOperationException) {
                    mainHandler.post { result.error(e.errorCode, null, null) }
                } catch (_: Exception) {
                    mainHandler.post {
                        result.error(
                            AndroidKeystoreKeyWrapper.ERROR_KEY_UNWRAP_FAILED,
                            null,
                            null,
                        )
                    }
                } finally {
                    inputCopy.fill(0)
                }
            }
        } catch (_: RejectedExecutionException) {
            inputCopy.fill(0)
            result.error(AndroidKeystoreKeyWrapper.ERROR_KEY_UNWRAP_FAILED, null, null)
        }
    }

    companion object {
        private const val KEYSTORE_CHANNEL_NAME = "com.elaraby.vpn/keystore"
        private const val METHOD_WRAP_KEY = "wrapKey"
        private const val METHOD_UNWRAP_KEY = "unwrapKey"

        private const val STORAGE_CHANNEL_NAME = "com.elaraby.vpn/storage"
        private const val METHOD_GET_APP_STORAGE_DIR = "getAppStorageDir"

        private const val DEVICE_INFO_CHANNEL_NAME = "com.elaraby.vpn/device_info"
        private const val METHOD_GET_DEVICE_INFO = "getDeviceInfo"

        private const val VPN_CHANNEL_NAME = "com.elaraby.vpn/vpn"
        private const val VPN_STATE_CHANNEL_NAME = "com.elaraby.vpn/vpn_state"
        private const val METHOD_VPN_START = "start"
        private const val METHOD_VPN_STOP = "stop"
        private const val METHOD_VPN_GET_STATE = "getState"
        private const val METHOD_REQUEST_NOTIFICATION_PERMISSION = "requestNotificationPermission"
        private const val ARG_PROFILE_ID = "profileId"
        private const val ARG_CONFIG_JSON = "configJson"

        private const val REQUEST_CODE_VPN_PERMISSION = 4101
        private const val REQUEST_CODE_NOTIFICATION_PERMISSION = 4102

        private const val ERROR_INVALID_CONFIG = "INVALID_CONFIG"
        private const val ERROR_VPN_PERMISSION_DENIED = "VPN_PERMISSION_DENIED"
        private const val ERROR_RUNTIME_START_FAILED = "RUNTIME_START_FAILED"
        private const val ERROR_RUNTIME_STOP_FAILED = "RUNTIME_STOP_FAILED"
        private const val ERROR_STORAGE_DIR_UNAVAILABLE = "STORAGE_DIR_UNAVAILABLE"
    }
}