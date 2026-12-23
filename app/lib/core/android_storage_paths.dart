import 'dart:io';

import 'package:elaraby_engine/models/models.dart';
import 'package:flutter/services.dart';

/// Deterministic file paths for ELARABY VPN's local encrypted storage and
/// non-sensitive UI preferences under a single base directory.
class AppStoragePaths {
  const AppStoragePaths({
    required this.baseDir,
    required this.vaultFilePath,
    required this.wrappedKeyFilePath,
    required this.localeFilePath,
    required this.themeFilePath,
    required this.deviceIdFilePath,
  });

  factory AppStoragePaths.fromBaseDir(String baseDir) {
    final trimmed = baseDir.trim();
    if (trimmed.isEmpty) {
      throw const EngineException(EngineErrorCode.storageReadFailed);
    }

    final separator = Platform.pathSeparator;
    final normalized = _stripTrailingSeparators(trimmed);
    final root = '$normalized${separator}elaraby_storage';

    return AppStoragePaths(
      baseDir: root,
      vaultFilePath: '$root${separator}vault.enc',
      wrappedKeyFilePath: '$root${separator}vault.key',
      localeFilePath: '$root${separator}locale.json',
      themeFilePath: '$root${separator}theme.txt',
      deviceIdFilePath: '$root${separator}device_id.enc',
    );
  }

  final String baseDir;
  final String vaultFilePath;
  final String wrappedKeyFilePath;
  final String localeFilePath;
  final String themeFilePath;
  final String deviceIdFilePath;

  static String _stripTrailingSeparators(String path) {
    var result = path;
    while (result.length > 1 &&
        (result.endsWith('/') || result.endsWith('\\'))) {
      result = result.substring(0, result.length - 1);
    }
    return result;
  }
}

/// Resolves Android's private app storage directory (`Context.filesDir`) via
/// the read-only `com.elaraby.vpn/storage` MethodChannel.
class AndroidStoragePathResolver {
  const AndroidStoragePathResolver({
    MethodChannel channel = const MethodChannel(channelName),
  }) : _channel = channel;

  static const String channelName = 'com.elaraby.vpn/storage';
  static const String methodGetAppStorageDir = 'getAppStorageDir';

  final MethodChannel _channel;

  Future<AppStoragePaths> resolve() async {
    try {
      final rawDir = await _channel.invokeMethod<String>(
        methodGetAppStorageDir,
      );
      if (rawDir == null || rawDir.trim().isEmpty) {
        throw const EngineException(EngineErrorCode.storageReadFailed);
      }
      return AppStoragePaths.fromBaseDir(rawDir);
    } on EngineException {
      rethrow;
    } catch (_) {
      throw const EngineException(EngineErrorCode.storageReadFailed);
    }
  }
}
