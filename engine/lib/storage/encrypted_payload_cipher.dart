import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../models/models.dart';
import 'storage_key_wrapper.dart';

/// Encrypts and decrypts storage payloads using AES-256-GCM with AAD-bound envelope metadata.
class EncryptedPayloadCipher {
  EncryptedPayloadCipher()
      : _aesGcm = AesGcm.with256bits(),
        _random = Random.secure();

  static const int currentEnvelopeVersion = 1;
  static const String algorithmName = 'AES-256-GCM';
  static const int nonceLengthBytes = 12;
  static const int macLengthBytes = 16;

  final AesGcm _aesGcm;
  final Random _random;

  Future<Uint8List> encrypt(
    Uint8List plaintext, {
    required Uint8List key,
  }) async {
    validateStorageKeyLength(key);

    final nonce = List<int>.generate(
      nonceLengthBytes,
      (_) => _random.nextInt(256),
      growable: false,
    );
    final aad = _buildAad(currentEnvelopeVersion, algorithmName);

    final secretBox = await _aesGcm.encrypt(
      plaintext,
      secretKey: SecretKey(key),
      nonce: nonce,
      aad: aad,
    );

    final envelope = <String, dynamic>{
      'envelopeVersion': currentEnvelopeVersion,
      'algorithm': algorithmName,
      'nonce': base64Encode(secretBox.nonce),
      'ciphertext': base64Encode(secretBox.cipherText),
      'mac': base64Encode(secretBox.mac.bytes),
    };

    return Uint8List.fromList(utf8.encode(jsonEncode(envelope)));
  }

  Future<Uint8List> decrypt(
    Uint8List envelopeBytes, {
    required Uint8List key,
  }) async {
    validateStorageKeyLength(key);

    final Map<String, dynamic> envelope = _decodeEnvelope(envelopeBytes);

    final rawVersion = envelope['envelopeVersion'];
    final rawAlgorithm = envelope['algorithm'];
    if (rawVersion is! int ||
        rawVersion != currentEnvelopeVersion ||
        rawAlgorithm is! String ||
        rawAlgorithm != algorithmName) {
      throw const EngineException(
        EngineErrorCode.storageCorrupted,
        field: 'storage',
      );
    }

    final nonce = _decodeBase64Field(envelope, 'nonce');
    final ciphertext = _decodeBase64Field(envelope, 'ciphertext');
    final macBytes = _decodeBase64Field(envelope, 'mac');

    if (nonce.length != nonceLengthBytes || macBytes.length != macLengthBytes) {
      throw const EngineException(
        EngineErrorCode.storageCorrupted,
        field: 'storage',
      );
    }

    // Bind envelopeVersion and algorithm into AAD during authentication.
    final aad = _buildAad(rawVersion, rawAlgorithm);
    final secretBox = SecretBox(
      ciphertext,
      nonce: nonce,
      mac: Mac(macBytes),
    );

    final List<int> decrypted;
    try {
      decrypted = await _aesGcm.decrypt(
        secretBox,
        secretKey: SecretKey(key),
        aad: aad,
      );
    } on SecretBoxAuthenticationError {
      throw const EngineException(
        EngineErrorCode.storageDecryptionFailed,
        field: 'storage',
      );
    } catch (_) {
      throw const EngineException(
        EngineErrorCode.storageDecryptionFailed,
        field: 'storage',
      );
    }

    return Uint8List.fromList(decrypted);
  }

  List<int> _buildAad(int envelopeVersion, String algorithm) {
    return utf8.encode('elaraby-vpn:envelope:v$envelopeVersion:$algorithm');
  }

  Map<String, dynamic> _decodeEnvelope(Uint8List envelopeBytes) {
    if (envelopeBytes.isEmpty) {
      throw const EngineException(
        EngineErrorCode.storageCorrupted,
        field: 'storage',
      );
    }

    final Object? decoded;
    try {
      final text = utf8.decode(envelopeBytes);
      decoded = jsonDecode(text);
    } catch (_) {
      throw const EngineException(
        EngineErrorCode.storageCorrupted,
        field: 'storage',
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw const EngineException(
        EngineErrorCode.storageCorrupted,
        field: 'storage',
      );
    }
    return decoded;
  }

  List<int> _decodeBase64Field(Map<String, dynamic> map, String key) {
    final value = map[key];
    if (value is! String) {
      throw const EngineException(
        EngineErrorCode.storageCorrupted,
        field: 'storage',
      );
    }
    try {
      return base64Decode(value);
    } catch (_) {
      throw const EngineException(
        EngineErrorCode.storageCorrupted,
        field: 'storage',
      );
    }
  }
}