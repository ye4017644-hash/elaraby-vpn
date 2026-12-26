import 'dart:async';
import 'dart:math';

import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/parser/parser.dart';
import 'package:elaraby_engine/runtime/runtime.dart';
import 'package:elaraby_engine/storage/storage.dart';
import 'package:material_ui/material_ui.dart';

import 'android_keystore_key_wrapper.dart';
import 'android_storage_paths.dart';
import 'android_vpn_runtime.dart';
import 'app_device_id_store.dart';
import 'app_theme_store.dart';
import 'subscription_fetcher.dart';

enum ImportInputKind { profile, subscription, unrecognized }

/// Result of inspecting pasted/typed input before persisting it.
class ImportPreview {
  const ImportPreview({
    required this.kind,
    this.profile,
    this.subscriptionUri,
    this.isHysteria2 = false,
    this.engineErrorCode,
    this.fetchErrorCode,
  });

  final ImportInputKind kind;
  final Profile? profile;
  final Uri? subscriptionUri;
  final bool isHysteria2;
  final EngineErrorCode? engineErrorCode;
  final SubscriptionFetchErrorCode? fetchErrorCode;
}

/// Summary returned after importing or refreshing a subscription.
class SubscriptionImportResult {
  const SubscriptionImportResult({
    required this.subscription,
    required this.importedCount,
    required this.skippedDuplicates,
    required this.hasHysteria2Profiles,
  });

  final Subscription subscription;
  final int importedCount;
  final int skippedDuplicates;
  final bool hasHysteria2Profiles;
}

/// Coordinates encrypted vault persistence, app-scoped device ID consent,
/// subscription fetching/parsing, locale/theme preferences, and real VPN
/// runtime state.
///
/// Invariants:
/// - Zero logging and zero raw exception/secret exposure.
/// - No fabricated connection states; mirrors [ConnectionController.stateStream].
/// - Cascade subscription deletion delegates directly to
///   [EncryptedVaultRepository.deleteSubscription].
/// - Vault loading always runs before [AppDeviceIdStore.load]; if vault loading
///   fails, device ID initialization is skipped and never generates a new DEK.
class ElarabyAppController extends ChangeNotifier {
  ElarabyAppController({
    required EncryptedVaultRepository vaultRepository,
    required AppLocaleStore localeStore,
    required AppThemeStore themeStore,
    required ConnectionController connectionController,
    AppDeviceIdStore? deviceIdStore,
    SubscriptionFetcher subscriptionFetcher = const SubscriptionFetcher(),
    UriParser? uriParser,
    SubscriptionParser? subscriptionParser,
    DateTime Function()? clock,
    bool ownsConnectionController = true,
  }) : _vaultRepository = vaultRepository,
       _deviceIdStore = deviceIdStore,
       _localeStore = localeStore,
       _themeStore = themeStore,
       _connectionController = connectionController,
       _subscriptionFetcher = subscriptionFetcher,
       _uriParser = uriParser ?? UriParser(),
       _subscriptionParser = subscriptionParser ?? SubscriptionParser(),
       _clock = clock ?? _defaultUtcClock,
       _ownsConnectionController = ownsConnectionController,
       _connectionState = connectionController.currentState;

  static const Set<String> supportedLocaleCodes = <String>{'en', 'ar', 'ru'};

  static const Set<String> _unroutablePlaceholderHosts = <String>{
    '0.0.0.0',
    '::',
    '0:0:0:0:0:0:0:0',
    '127.0.0.1',
    '::1',
    'localhost',
  };

  final EncryptedVaultRepository _vaultRepository;
  final AppDeviceIdStore? _deviceIdStore;
  final AppLocaleStore _localeStore;
  final AppThemeStore _themeStore;
  final ConnectionController _connectionController;
  final SubscriptionFetcher _subscriptionFetcher;
  final UriParser _uriParser;
  final SubscriptionParser _subscriptionParser;
  final DateTime Function() _clock;
  final bool _ownsConnectionController;
  final Random _random = Random.secure();

  StreamSubscription<EngineConnectionState>? _connectionSubscription;

  VaultSnapshot _vault = VaultSnapshot.empty();
  AppDeviceIdState? _deviceIdState;
  EngineConnectionState _connectionState;
  Locale? _locale;
  ThemeMode _themeMode = ThemeMode.dark;

  bool _isInitialized = false;
  bool _isBusy = false;
  bool _disposed = false;
  EngineErrorCode? _lastEngineError;
  SubscriptionFetchErrorCode? _lastFetchError;

  /// Creates an [ElarabyAppController] wired to Android private storage,
  /// Android Keystore key wrapping, encrypted device ID storage, and the
  /// native Xray Android runtime.
  static Future<ElarabyAppController> createDefault({
    AndroidStoragePathResolver pathResolver =
        const AndroidStoragePathResolver(),
    SubscriptionFetcher subscriptionFetcher = const SubscriptionFetcher(),
  }) async {
    final paths = await pathResolver.resolve();
    final keyManager = StorageKeyManager(
      wrappedKeyStore: AtomicFileStore(paths.wrappedKeyFilePath),
      keyWrapper: AndroidKeystoreKeyWrapper(),
    );
    final vaultStore = AtomicFileStore(paths.vaultFilePath);
    final vaultRepository = EncryptedVaultRepository(
      vaultStore: vaultStore,
      keyManager: keyManager,
    );
    final deviceIdStore = AppDeviceIdStore(
      store: AtomicFileStore(paths.deviceIdFilePath),
      keyManager: keyManager,
      hasExistingVault: vaultStore.exists,
    );
    final localeStore = AppLocaleStore(
      store: AtomicFileStore(paths.localeFilePath),
    );
    final themeStore = AppThemeStore(
      store: AtomicFileStore(paths.themeFilePath),
    );
    final connectionController = ConnectionController(
      runtime: AndroidVpnRuntime(),
      configBuilder: const AndroidXrayConfigBuilder(),
    );

    return ElarabyAppController(
      vaultRepository: vaultRepository,
      deviceIdStore: deviceIdStore,
      localeStore: localeStore,
      themeStore: themeStore,
      connectionController: connectionController,
      subscriptionFetcher: subscriptionFetcher,
    );
  }

  VaultSnapshot get vault => _vault;
  List<Profile> get profiles => _vault.profiles;
  List<Subscription> get subscriptions => _vault.subscriptions;
  String? get activeProfileId => _vault.activeProfileId;

  Profile? get activeProfile {
    final id = _vault.activeProfileId;
    if (id == null) return null;
    for (final profile in _vault.profiles) {
      if (profile.id == id) return profile;
    }
    return null;
  }

  List<Profile> get manualProfiles {
    return List<Profile>.unmodifiable(
      _vault.profiles.where((p) => p.subscriptionId == null),
    );
  }

  List<Profile> profilesForSubscription(String subscriptionId) {
    return List<Profile>.unmodifiable(
      _vault.profiles.where((p) => p.subscriptionId == subscriptionId),
    );
  }

  int countProfilesForSubscription(String subscriptionId) {
    var count = 0;
    for (final profile in _vault.profiles) {
      if (profile.subscriptionId == subscriptionId) {
        count++;
      }
    }
    return count;
  }

  EngineConnectionState get connectionState => _connectionState;

  bool get isTunnelActive {
    return _connectionState.status == EngineConnectionStatus.connected ||
        _connectionState.status == EngineConnectionStatus.connecting ||
        _connectionState.status == EngineConnectionStatus.disconnecting;
  }

  bool get sendDeviceIdWithSubscriptions =>
      _deviceIdState?.sendWithSubscriptions ?? false;

  bool get isDeviceIdAvailable =>
      _deviceIdStore != null && _deviceIdState != null;

  Locale? get locale => _locale;
  ThemeMode get themeMode => _themeMode;
  bool get isInitialized => _isInitialized;
  bool get isBusy => _isBusy;
  EngineErrorCode? get lastEngineError => _lastEngineError;
  SubscriptionFetchErrorCode? get lastFetchError => _lastFetchError;

  /// Loads locale/theme preferences, the encrypted vault first, and then the
  /// encrypted app-scoped device ID store, and subscribes to real VPN runtime
  /// state updates.
  Future<void> initialize() async {
    if (_isInitialized || _disposed) return;

    _connectionSubscription ??= _connectionController.stateStream.listen((
      EngineConnectionState nextState,
    ) {
      _connectionState = nextState;
      if (nextState.status == EngineConnectionStatus.error &&
          nextState.errorCode != null) {
        _lastEngineError = nextState.errorCode;
        _lastFetchError = null;
      } else if (nextState.status == EngineConnectionStatus.connected ||
          nextState.status == EngineConnectionStatus.connecting) {
        _lastEngineError = null;
        _lastFetchError = null;
      }
      _notifySafe();
    });

    _setBusy(true);
    try {
      final loadedLocaleCode = await _localeStore.loadLocaleCode();
      if (loadedLocaleCode != null &&
          supportedLocaleCodes.contains(loadedLocaleCode)) {
        _locale = Locale(loadedLocaleCode);
      }

      _themeMode = await _themeStore.loadThemeMode();

      var vaultLoadedSuccessfully = false;
      try {
        _vault = await _vaultRepository.load();
        _lastEngineError = null;
        vaultLoadedSuccessfully = true;
      } on EngineException catch (e) {
        _vault = VaultSnapshot.empty();
        _lastEngineError = e.code;
      } catch (_) {
        _vault = VaultSnapshot.empty();
        _lastEngineError = EngineErrorCode.storageReadFailed;
      }

      final deviceIdStore = _deviceIdStore;
      if (vaultLoadedSuccessfully && deviceIdStore != null) {
        try {
          _deviceIdState = await deviceIdStore.load();
        } on EngineException catch (e) {
          _deviceIdState = null;
          _lastEngineError = e.code;
        } catch (_) {
          _deviceIdState = null;
          _lastEngineError = EngineErrorCode.storageReadFailed;
        }
      } else {
        _deviceIdState = null;
      }

      _connectionState = _connectionController.currentState;
      _isInitialized = true;
    } finally {
      _setBusy(false);
    }
  }

  /// Immediately classifies pasted input as a single proxy URI, HTTPS
  /// subscription URL, or unrecognized link without mutating state.
  ImportPreview inspectImportInput(String rawInput) {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) {
      return const ImportPreview(kind: ImportInputKind.unrecognized);
    }

    if (SubscriptionFetcher.isValidHttpsUrl(trimmed)) {
      return ImportPreview(
        kind: ImportInputKind.subscription,
        subscriptionUri: Uri.parse(trimmed),
      );
    }

    final lower = trimmed.toLowerCase();
    if (lower.startsWith('http://')) {
      return const ImportPreview(
        kind: ImportInputKind.unrecognized,
        fetchErrorCode: SubscriptionFetchErrorCode.invalidUrl,
      );
    }

    try {
      final profile = _uriParser.parse(trimmed, source: ProfileSource.uri);
      return ImportPreview(
        kind: ImportInputKind.profile,
        profile: profile,
        isHysteria2: profile.protocol == VpnProtocol.hysteria2,
      );
    } on EngineException catch (e) {
      return ImportPreview(
        kind: ImportInputKind.unrecognized,
        engineErrorCode: e.code,
      );
    } catch (_) {
      return const ImportPreview(
        kind: ImportInputKind.unrecognized,
        engineErrorCode: EngineErrorCode.invalidUri,
      );
    }
  }

  /// Parses and saves a single proxy URI into the encrypted vault.
  /// Hysteria2 profiles are allowed to be saved; Android Xray rejects them on connect.
  Future<Profile> importSingleProfileUri(String rawUri) async {
    _clearErrorsInternal();
    _setBusy(true);
    try {
      final profile = _uriParser.parse(
        rawUri.trim(),
        source: ProfileSource.uri,
      );
      var updatedVault = await _vaultRepository.upsertProfile(profile);
      if (updatedVault.activeProfileId == null) {
        updatedVault = await _vaultRepository.setActiveProfile(profile.id);
      }
      _vault = updatedVault;
      _notifySafe();
      return profile;
    } on EngineException catch (e) {
      _lastEngineError = e.code;
      _notifySafe();
      rethrow;
    } catch (_) {
      _lastEngineError = EngineErrorCode.unknown;
      _notifySafe();
      throw const EngineException(EngineErrorCode.unknown);
    } finally {
      _setBusy(false);
    }
  }

  /// Downloads an HTTPS subscription, parses its profiles, filters out
  /// unroutable placeholder hosts, and persists the valid profiles into the
  /// encrypted vault.
  ///
  /// Sends the encrypted app-scoped `x-hwid` header only when the user has
  /// explicitly enabled [sendDeviceIdWithSubscriptions].
  Future<SubscriptionImportResult> importSubscriptionUrl(
    String rawUrl, {
    String? name,
  }) async {
    _clearErrorsInternal();
    _setBusy(true);
    try {
      final uri = SubscriptionFetcher.validateUrl(rawUrl);
      final normalizedUrl = uri.toString();
      final deviceIdToSend = (_deviceIdState?.sendWithSubscriptions ?? false)
          ? _deviceIdState?.deviceId
          : null;
      final rawPayload = await _subscriptionFetcher.fetch(
        normalizedUrl,
        deviceId: deviceIdToSend,
      );

      final existing = _findSubscriptionByUrl(normalizedUrl);
      final subscriptionId = existing?.id ?? _generateSubscriptionId();
      final parseResult = _subscriptionParser.parse(
        rawPayload,
        subscriptionId: subscriptionId,
      );

      final validProfiles = _filterRoutableSubscriptionProfiles(
        parseResult.profiles,
      );

      if (validProfiles.isEmpty) {
        throw const EngineException(EngineErrorCode.emptySubscription);
      }

      final now = _clock().toUtc();
      final trimmedName = name?.trim();
      final resolvedName = (trimmedName != null && trimmedName.isNotEmpty)
          ? trimmedName
          : (existing?.name ?? uri.host);

      final subscription = Subscription(
        id: subscriptionId,
        name: resolvedName,
        url: normalizedUrl,
        profileIds: validProfiles.map((p) => p.id).toList(growable: false),
        createdAt: existing?.createdAt ?? now,
        lastUpdatedAt: now,
      );

      final previousActiveId = _vault.activeProfileId;
      var updatedVault = await _vaultRepository.upsertSubscription(
        subscription,
        profiles: validProfiles,
      );

      if (previousActiveId != null &&
          updatedVault.activeProfileId == null &&
          isTunnelActive) {
        await _disconnectSafely();
      }

      if (updatedVault.activeProfileId == null &&
          updatedVault.profiles.isNotEmpty) {
        final firstFromSub = updatedVault.profiles.firstWhere(
          (p) => p.subscriptionId == subscription.id,
          orElse: () => updatedVault.profiles.first,
        );
        updatedVault = await _vaultRepository.setActiveProfile(firstFromSub.id);
      }

      _vault = updatedVault;
      _notifySafe();

      final savedSub = _findSubscriptionById(subscription.id) ?? subscription;
      return SubscriptionImportResult(
        subscription: savedSub,
        importedCount: validProfiles.length,
        skippedDuplicates: parseResult.skippedDuplicates,
        hasHysteria2Profiles: validProfiles.any(
          (p) => p.protocol == VpnProtocol.hysteria2,
        ),
      );
    } on SubscriptionFetchException catch (e) {
      _lastFetchError = e.code;
      _notifySafe();
      rethrow;
    } on EngineException catch (e) {
      _lastEngineError = e.code;
      _notifySafe();
      rethrow;
    } catch (_) {
      _lastEngineError = EngineErrorCode.unknown;
      _notifySafe();
      throw const EngineException(EngineErrorCode.unknown);
    } finally {
      _setBusy(false);
    }
  }

  /// Re-fetches and updates an existing subscription by [subscriptionId].
  Future<SubscriptionImportResult> refreshSubscription(
    String subscriptionId,
  ) async {
    final existing = _findSubscriptionById(subscriptionId);
    if (existing == null) {
      _lastEngineError = EngineErrorCode.invalidConfig;
      _notifySafe();
      throw const EngineException(EngineErrorCode.invalidConfig);
    }
    return importSubscriptionUrl(existing.url, name: existing.name);
  }

  /// Selects the active profile. Disconnects first if a tunnel is active for
  /// a different profile.
  Future<void> selectActiveProfile(String? profileId) async {
    if (profileId == _vault.activeProfileId) return;

    _clearErrorsInternal();
    _setBusy(true);
    try {
      if (isTunnelActive) {
        await _disconnectSafely();
      }
      _vault = await _vaultRepository.setActiveProfile(profileId);
      _notifySafe();
    } on EngineException catch (e) {
      _lastEngineError = e.code;
      _notifySafe();
      rethrow;
    } finally {
      _setBusy(false);
    }
  }

  /// Deletes a single saved profile. Disconnects first if it is currently active.
  Future<void> deleteProfile(String profileId) async {
    _clearErrorsInternal();
    _setBusy(true);
    try {
      if (_vault.activeProfileId == profileId && isTunnelActive) {
        await _disconnectSafely();
      }
      _vault = await _vaultRepository.deleteProfile(profileId);
      _notifySafe();
    } on EngineException catch (e) {
      _lastEngineError = e.code;
      _notifySafe();
      rethrow;
    } finally {
      _setBusy(false);
    }
  }

  /// Deletes a subscription and cascades deletion of all its profiles via
  /// [EncryptedVaultRepository.deleteSubscription].
  Future<void> deleteSubscription(String subscriptionId) async {
    _clearErrorsInternal();
    _setBusy(true);
    try {
      final currentActive = activeProfile;
      if (currentActive != null &&
          currentActive.subscriptionId == subscriptionId &&
          isTunnelActive) {
        await _disconnectSafely();
      }
      _vault = await _vaultRepository.deleteSubscription(subscriptionId);
      _notifySafe();
    } on EngineException catch (e) {
      _lastEngineError = e.code;
      _notifySafe();
      rethrow;
    } finally {
      _setBusy(false);
    }
  }

  /// Persists the explicit opt-in consent flag for sending the app-scoped
  /// `x-hwid` header with subscription requests.
  Future<void> setSendDeviceIdWithSubscriptions(bool enabled) async {
    final store = _deviceIdStore;
    if (store == null) return;

    _clearErrorsInternal();
    _setBusy(true);
    try {
      _deviceIdState = await store.setSendWithSubscriptions(enabled);
      _notifySafe();
    } on EngineException catch (e) {
      _lastEngineError = e.code;
      _notifySafe();
      rethrow;
    } catch (_) {
      _lastEngineError = EngineErrorCode.storageWriteFailed;
      _notifySafe();
      throw const EngineException(EngineErrorCode.storageWriteFailed);
    } finally {
      _setBusy(false);
    }
  }

  /// Generates and persists a new random app-scoped device identifier while
  /// preserving the current opt-in consent flag.
  Future<void> resetDeviceId() async {
    final store = _deviceIdStore;
    if (store == null) return;

    _clearErrorsInternal();
    _setBusy(true);
    try {
      _deviceIdState = await store.resetDeviceId();
      _notifySafe();
    } on EngineException catch (e) {
      _lastEngineError = e.code;
      _notifySafe();
      rethrow;
    } catch (_) {
      _lastEngineError = EngineErrorCode.storageWriteFailed;
      _notifySafe();
      throw const EngineException(EngineErrorCode.storageWriteFailed);
    } finally {
      _setBusy(false);
    }
  }

  /// Connects using the currently selected active profile.
  Future<void> connect() async {
    final profile = activeProfile;
    if (profile == null) return;

    _clearErrorsInternal();
    try {
      await _connectionController.connect(profile);
    } on EngineException catch (e) {
      _lastEngineError = e.code;
      _notifySafe();
    } catch (_) {
      _lastEngineError = EngineErrorCode.runtimeStartFailed;
      _notifySafe();
    }
  }

  /// Stops the active VPN tunnel cleanly.
  Future<void> disconnect() async {
    _clearErrorsInternal();
    await _disconnectSafely();
  }

  /// Persists and applies the user's selected locale (`en`, `ar`, or `ru`).
  Future<void> setLocale(Locale locale) async {
    final code = locale.languageCode.toLowerCase();
    if (!supportedLocaleCodes.contains(code)) return;

    await _localeStore.saveLocaleCode(code);
    _locale = Locale(code);
    _notifySafe();
  }

  /// Persists and applies the user's selected [ThemeMode].
  Future<void> setThemeMode(ThemeMode mode) async {
    await _themeStore.saveThemeMode(mode);
    _themeMode = mode;
    _notifySafe();
  }

  void clearErrors() {
    if (_lastEngineError == null && _lastFetchError == null) return;
    _clearErrorsInternal();
    _notifySafe();
  }

  static List<Profile> _filterRoutableSubscriptionProfiles(
    List<Profile> profiles,
  ) {
    return profiles
        .where(
          (Profile profile) => !_isUnroutablePlaceholderHost(profile.server),
        )
        .toList(growable: false);
  }

  static bool _isUnroutablePlaceholderHost(String server) {
    var normalized = server.trim().toLowerCase();
    if (normalized.startsWith('[') &&
        normalized.endsWith(']') &&
        normalized.length >= 2) {
      normalized = normalized.substring(1, normalized.length - 1).trim();
    }
    if (normalized.endsWith('.')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return _unroutablePlaceholderHosts.contains(normalized);
  }

  Future<void> _disconnectSafely() async {
    try {
      await _connectionController.disconnect();
    } on EngineException catch (e) {
      _lastEngineError = e.code;
      _notifySafe();
    } catch (_) {
      _lastEngineError = EngineErrorCode.runtimeStopFailed;
      _notifySafe();
    }
  }

  Subscription? _findSubscriptionByUrl(String normalizedUrl) {
    for (final sub in _vault.subscriptions) {
      if (sub.url == normalizedUrl) return sub;
    }
    return null;
  }

  Subscription? _findSubscriptionById(String subscriptionId) {
    for (final sub in _vault.subscriptions) {
      if (sub.id == subscriptionId) return sub;
    }
    return null;
  }

  String _generateSubscriptionId() {
    final buffer = StringBuffer('sub_');
    for (var i = 0; i < 8; i++) {
      buffer.write(_random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  void _clearErrorsInternal() {
    _lastEngineError = null;
    _lastFetchError = null;
  }

  void _setBusy(bool value) {
    if (_isBusy == value) return;
    _isBusy = value;
    _notifySafe();
  }

  void _notifySafe() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  static DateTime _defaultUtcClock() => DateTime.now().toUtc();

  @override
  void dispose() {
    _disposed = true;
    unawaited(_connectionSubscription?.cancel());
    if (_ownsConnectionController) {
      unawaited(_connectionController.dispose());
    }
    super.dispose();
  }
}
