package com.elaraby.vpn.security

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class KeystoreOperationException(val errorCode: String) : Exception()

/**
 * Wraps and unwraps the 32-byte vault DEK using a hardware-backed AndroidKeyStore
 * AES-256-GCM master key.
 *
 * Security invariants:
 * - Zero Logcat output and zero raw exception messages.
 * - Never deletes or silently regenerates an invalidated/missing master key on unwrap.
 */
class AndroidKeystoreKeyWrapper {

    @Synchronized
    fun wrapKey(rawKey: ByteArray): ByteArray {
        if (rawKey.size != EXPECTED_KEY_LENGTH_BYTES) {
            throw KeystoreOperationException(ERROR_INVALID_KEY_LENGTH)
        }

        return try {
            val masterKey = getOrCreateMasterKeyForWrap()
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.ENCRYPT_MODE, masterKey)

            val iv = cipher.iv
            if (iv == null || iv.size != EXPECTED_IV_LENGTH_BYTES) {
                throw KeystoreOperationException(ERROR_KEY_WRAP_FAILED)
            }

            val encrypted = cipher.doFinal(rawKey)
            val output = ByteArray(HEADER_LENGTH_BYTES + iv.size + encrypted.size)
            output[0] = FORMAT_VERSION
            output[1] = iv.size.toByte()
            System.arraycopy(iv, 0, output, HEADER_LENGTH_BYTES, iv.size)
            System.arraycopy(
                encrypted,
                0,
                output,
                HEADER_LENGTH_BYTES + iv.size,
                encrypted.size,
            )
            output
        } catch (e: KeystoreOperationException) {
            throw e
        } catch (_: KeyPermanentlyInvalidatedException) {
            throw KeystoreOperationException(ERROR_KEY_INVALIDATED)
        } catch (_: Exception) {
            throw KeystoreOperationException(ERROR_KEY_WRAP_FAILED)
        }
    }

    @Synchronized
    fun unwrapKey(wrappedKey: ByteArray): ByteArray {
        if (wrappedKey.size < MIN_WRAPPED_LENGTH_BYTES) {
            throw KeystoreOperationException(ERROR_KEY_UNWRAP_FAILED)
        }
        if (wrappedKey[0] != FORMAT_VERSION) {
            throw KeystoreOperationException(ERROR_KEY_UNWRAP_FAILED)
        }

        val ivLength = wrappedKey[1].toInt() and 0xFF
        if (ivLength != EXPECTED_IV_LENGTH_BYTES) {
            throw KeystoreOperationException(ERROR_KEY_UNWRAP_FAILED)
        }

        val ciphertextOffset = HEADER_LENGTH_BYTES + ivLength
        if (wrappedKey.size <= ciphertextOffset + GCM_TAG_LENGTH_BYTES) {
            throw KeystoreOperationException(ERROR_KEY_UNWRAP_FAILED)
        }

        val iv = wrappedKey.copyOfRange(HEADER_LENGTH_BYTES, ciphertextOffset)
        val ciphertext = wrappedKey.copyOfRange(ciphertextOffset, wrappedKey.size)

        return try {
            val masterKey = getExistingMasterKeyForUnwrap()
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(
                Cipher.DECRYPT_MODE,
                masterKey,
                GCMParameterSpec(GCM_TAG_LENGTH_BITS, iv),
            )

            val decrypted = cipher.doFinal(ciphertext)
            if (decrypted.size != EXPECTED_KEY_LENGTH_BYTES) {
                decrypted.fill(0)
                throw KeystoreOperationException(ERROR_KEY_UNWRAP_FAILED)
            }
            decrypted
        } catch (e: KeystoreOperationException) {
            throw e
        } catch (_: KeyPermanentlyInvalidatedException) {
            throw KeystoreOperationException(ERROR_KEY_INVALIDATED)
        } catch (_: Exception) {
            throw KeystoreOperationException(ERROR_KEY_UNWRAP_FAILED)
        }
    }

    private fun getOrCreateMasterKeyForWrap(): SecretKey {
        val keyStore = loadKeyStore()
        if (keyStore.containsAlias(KEY_ALIAS)) {
            return (keyStore.getKey(KEY_ALIAS, null) as? SecretKey)
                ?: throw KeystoreOperationException(ERROR_KEY_WRAP_FAILED)
        }

        val keyGenerator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES,
            ANDROID_KEYSTORE,
        )
        val spec = KeyGenParameterSpec.Builder(
            KEY_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(MASTER_KEY_SIZE_BITS)
            .setRandomizedEncryptionRequired(true)
            .build()

        keyGenerator.init(spec)
        return keyGenerator.generateKey()
    }

    private fun getExistingMasterKeyForUnwrap(): SecretKey {
        val keyStore = loadKeyStore()
        if (!keyStore.containsAlias(KEY_ALIAS)) {
            throw KeystoreOperationException(ERROR_KEY_UNWRAP_FAILED)
        }
        return (keyStore.getKey(KEY_ALIAS, null) as? SecretKey)
            ?: throw KeystoreOperationException(ERROR_KEY_UNWRAP_FAILED)
    }

    private fun loadKeyStore(): KeyStore {
        return KeyStore.getInstance(ANDROID_KEYSTORE).apply {
            load(null)
        }
    }

    companion object {
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
        private const val KEY_ALIAS = "com.elaraby.vpn.vault.master_key.v1"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"

        private const val FORMAT_VERSION: Byte = 0x01
        private const val HEADER_LENGTH_BYTES = 2
        private const val MASTER_KEY_SIZE_BITS = 256
        private const val EXPECTED_KEY_LENGTH_BYTES = 32
        private const val EXPECTED_IV_LENGTH_BYTES = 12
        private const val GCM_TAG_LENGTH_BITS = 128
        private const val GCM_TAG_LENGTH_BYTES = 16
        private const val MIN_WRAPPED_LENGTH_BYTES =
            HEADER_LENGTH_BYTES + EXPECTED_IV_LENGTH_BYTES + GCM_TAG_LENGTH_BYTES + 1

        const val ERROR_INVALID_KEY_LENGTH = "INVALID_KEY_LENGTH"
        const val ERROR_KEY_WRAP_FAILED = "KEY_WRAP_FAILED"
        const val ERROR_KEY_UNWRAP_FAILED = "KEY_UNWRAP_FAILED"
        const val ERROR_KEY_INVALIDATED = "KEY_INVALIDATED"
    }
}