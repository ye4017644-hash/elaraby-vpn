import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../models/models.dart';
import 'atomic_file_store.dart';

/// Supported V1 locale codes: Arabic (RTL), English, and Russian.
const Set<String> kSupportedLocaleCodes = <String>{'ar', 'en', 'ru'};

/// Unencrypted atomic store for non-sensitive UI language preference (`localeCode`).
///
/// Kept intentionally outside the encrypted vault so decryption errors can still
/// be displayed in the user's chosen language.
class AppLocaleStore {
  AppLocaleStore({
    required AtomicFileStore store,
  }) : _store = store;

  final AtomicFileStore _store;
  Future<void> _queue = Future<void>.value();

  /// Loads the saved locale code (`ar`, `en`, or `ru`).
  /// Returns `null` if not set yet, if the file is corrupted, or if the stored value is unsupported.
  Future<String?> loadLocaleCode() {
    return _serialized(() async {
      final bytes = await _store.readBytes();
      if (bytes == null) {
        return null;
      }

      final Object? decoded;
      try {
        decoded = jsonDecode(utf8.decode(bytes));
      } catch (_) {
        return null;
      }

      if (decoded is! Map<String, dynamic>) {
        return null;
      }

      final rawLocale = decoded['localeCode'];
      if (rawLocale is! String) {
        return null;
      }

      final normalized = rawLocale.trim().toLowerCase();
      if (!kSupportedLocaleCodes.contains(normalized)) {
        return null;
      }

      return normalized;
    });
  }

  /// Saves a supported locale code (`ar`, `en`, or `ru`) atomically.
  Future<void> saveLocaleCode(String localeCode) {
    final normalized = localeCode.trim().toLowerCase();
    if (!kSupportedLocaleCodes.contains(normalized)) {
      return Future<void>.error(
        const EngineException(
          EngineErrorCode.invalidConfig,
          field: 'locale',
        ),
      );
    }

    return _serialized(() async {
      final bytes = Uint8List.fromList(
        utf8.encode(jsonEncode(<String, dynamic>{'localeCode': normalized})),
      );
      await _store.writeBytes(bytes);
    });
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _queue = _queue.then((_) async {
      try {
        final result = await action();
        completer.complete(result);
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }
}