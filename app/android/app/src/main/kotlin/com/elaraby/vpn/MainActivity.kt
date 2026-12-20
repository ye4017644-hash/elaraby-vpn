package com.elaraby.vpn

import android.os.Handler
import android.os.Looper
import com.elaraby.vpn.security.AndroidKeystoreKeyWrapper
import com.elaraby.vpn.security.KeystoreOperationException
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

class MainActivity : FlutterActivity() {

    private val mainHandler = Handler(Looper.getMainLooper())
    private val keystoreExecutor: ExecutorService = Executors.newSingleThreadExecutor()
    private val keystoreWrapper = AndroidKeystoreKeyWrapper()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            KEYSTORE_CHANNEL_NAME,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                METHOD_WRAP_KEY -> handleWrapKey(call.arguments, result)
                METHOD_UNWRAP_KEY -> handleUnwrapKey(call.arguments, result)
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        keystoreExecutor.shutdown()
        super.onDestroy()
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
    }
}