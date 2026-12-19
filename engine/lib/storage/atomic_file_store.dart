import 'dart:io';
import 'dart:typed_data';

import '../models/models.dart';

/// Atomic file store compatible with both Windows and Android.
///
/// Write protocol:
/// 1. Write full bytes to `<path>.tmp` with `flush: true`.
/// 2. If `<path>` exists: move `<path>` -> `<path>.bak`, then `<path>.tmp` -> `<path>`.
///    If the second move fails, restore `<path>.bak` -> `<path>` so original data is never lost.
/// 3. Delete `<path>.bak` after commit succeeds.
///
/// Read recovery:
/// - If `<path>` is missing but `<path>.bak` exists (crash mid-replace), restore `<path>.bak` -> `<path>`.
class AtomicFileStore {
  AtomicFileStore(
    String filePath, {
    Future<void> Function()? beforeCommitHook,
  })  : _targetFile = File(filePath),
        _tempFile = File('$filePath.tmp'),
        _backupFile = File('$filePath.bak'),
        _beforeCommitHook = beforeCommitHook;

  final File _targetFile;
  final File _tempFile;
  final File _backupFile;
  final Future<void> Function()? _beforeCommitHook;

  Future<bool> exists() async {
    try {
      await _recoverIfNeeded();
      return await _targetFile.exists();
    } on EngineException {
      rethrow;
    } catch (_) {
      throw const EngineException(
        EngineErrorCode.storageReadFailed,
        field: 'storage',
      );
    }
  }

  /// Reads raw bytes from disk after running crash recovery if needed.
  /// Returns `null` if no stored file exists yet.
  Future<Uint8List?> readBytes() async {
    try {
      await _recoverIfNeeded();
      if (!await _targetFile.exists()) {
        return null;
      }
      return await _targetFile.readAsBytes();
    } on EngineException {
      rethrow;
    } catch (_) {
      throw const EngineException(
        EngineErrorCode.storageReadFailed,
        field: 'storage',
      );
    }
  }

  /// Atomically writes [bytes] to disk without corrupting the previous file on failure.
  Future<void> writeBytes(Uint8List bytes) async {
    var movedOriginalToBackup = false;

    try {
      await _targetFile.parent.create(recursive: true);
      await _recoverIfNeeded();
      await _deleteQuietly(_tempFile);

      await _tempFile.writeAsBytes(bytes, flush: true);

      final targetExists = await _targetFile.exists();
      if (targetExists) {
        await _deleteQuietly(_backupFile);
        await _targetFile.rename(_backupFile.path);
        movedOriginalToBackup = true;
      }

      if (_beforeCommitHook != null) {
        await _beforeCommitHook!();
      }

      await _tempFile.rename(_targetFile.path);
      movedOriginalToBackup = false;

      await _deleteQuietly(_backupFile);
    } catch (_) {
      if (movedOriginalToBackup) {
        await _restoreBackupQuietly();
      }
      await _deleteQuietly(_tempFile);
      throw const EngineException(
        EngineErrorCode.storageWriteFailed,
        field: 'storage',
      );
    }
  }

  Future<void> _recoverIfNeeded() async {
    final targetExists = await _targetFile.exists();
    final backupExists = await _backupFile.exists();

    if (!targetExists && backupExists) {
      await _backupFile.rename(_targetFile.path);
      await _deleteQuietly(_tempFile);
      return;
    }

    if (targetExists) {
      await _deleteQuietly(_tempFile);
      await _deleteQuietly(_backupFile);
      return;
    }

    await _deleteQuietly(_tempFile);
  }

  Future<void> _restoreBackupQuietly() async {
    try {
      if (!await _targetFile.exists() && await _backupFile.exists()) {
        await _backupFile.rename(_targetFile.path);
      }
    } catch (_) {
      // Preserve backup file on disk so next read can still recover it.
    }
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Ignore best-effort cleanup errors.
    }
  }
}