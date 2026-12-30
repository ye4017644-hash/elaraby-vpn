import 'package:elaraby_engine/models/models.dart';
import 'package:flutter/services.dart';

import 'android_storage_paths.dart';

/// Resolves Windows' private per-user app storage directory
/// (`%LOCALAPPDATA%\ELARABY VPN`) via the `com.elaraby.vpn/storage`
/// MethodChannel hosted by the Windows runner.
class WindowsStoragePathResolver {
  const WindowsStoragePathResolver({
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
