import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/parser/parser.dart';
import 'package:elaraby_engine/runtime/runtime.dart';
import 'package:elaraby_engine/storage/storage.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'android_keystore_key_wrapper.dart';
import 'android_storage_paths.dart';
import 'android_vpn_runtime.dart';
import 'app_device_id_store.dart';
import 'app_theme_store.dart';
import 'server_latency_tester.dart';
import 'subscription_fetcher.dart';
import 'windows_dpapi_key_wrapper.dart';
import 'windows_storage_paths.dart';
import 'windows_vpn_runtime.dart';

enum ImportInputKind { profile, jsonConfig, subscription, unrecognized }

/// Result of inspecting pasted/typed input before persisting it.
class ImportPreview {
  const ImportPreview({
    required this.kind,
    this.profile,
    this.profiles = const <Profile>[],
    this.subscriptionUri,
    this.isHysteria2 = false,
    this.rejectedCount = 0,
    this.engineErrorCode,
    this.fetchErrorCode,
  });

  final ImportInputKind kind;
  final Profile? profile;
  final List<Profile> profiles;
  final Uri? subscriptionUri;
  final bool isHysteria2;
  final int rejectedCount;
  final EngineErrorCode? engineErrorCode;
  final SubscriptionFetchErrorCode? fetchErrorCode;
}

/// Summary returned after importing pasted Xray JSON configuration(s).
class JsonImportResult {
  const JsonImportResult({
    required this.profiles,
    required this.importedCount,
    required this.skippedDuplicates,
    required this.rejectedCount,
  });

  final List<Profile> profiles;
  final int importedCount;
  final int skippedDuplicates;
  final int rejectedCount;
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

/// Summary returned after refreshing every saved subscription.
class RefreshAllSubscriptionsResult {
  const RefreshAllSubscriptionsResult({
    required this.succeededCount,
    required this.failedCount,
  });

  final int succeededCount;
  final int failedCount;

  int get totalCount => succeededCount + failedCount;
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
    Future<SubscriptionDeviceMetadata?> Function()? deviceMetadataLoader,
    Future<bool> Function()? notificationPermissionRequester,
    UriParser? uriParser,
    SubscriptionParser? subscriptionParser,
    XrayJsonParser? xrayJsonParser,
    ServerLatencyTester latencyTester = const ServerLatencyTester(),
    DateTime Function()? clock,
    bool ownsConnectionController = true,
    WindowsVpnRuntime? windowsRuntime,
    WindowsVpnPlatformBridge? windowsPlatformBridge,
    AtomicFileStore? windowsModeStore,
    void Function(String? interfaceName)? onWindowsOutboundInterfaceResolved,
  }) : _vaultRepository = vaultRepository,
       _deviceIdStore = deviceIdStore,
       _localeStore = localeStore,
       _themeStore = themeStore,
       _connectionController = connectionController,
       _subscriptionFetcher = subscriptionFetcher,
       _deviceMetadataLoader = deviceMetadataLoader,
       _notificationPermissionRequester = notificationPermissionRequester,
       _uriParser = uriParser ?? UriParser(),
       _subscriptionParser = subscriptionParser ?? SubscriptionParser(),
       _xrayJsonParser = xrayJsonParser ?? XrayJsonParser(),
       _latencyTester = latencyTester,
       _clock = clock ?? _defaultUtcClock,
       _ownsConnectionController = ownsConnectionController,
       _windowsRuntime = windowsRuntime,
       _windowsPlatformBridge = windowsPlatformBridge,
       _windowsModeStore = windowsModeStore,
       _onWindowsOutboundInterfaceResolved = onWindowsOutboundInterfaceResolved,
       _connectionState = connectionController.currentState;

  static const Set<String> supportedLocaleCodes = <String>{'en', 'ar', 'ru'};

  static const MethodChannel _deviceInfoChannel = MethodChannel(
    'com.elaraby.vpn/device_info',
  );
  static const String _methodGetDeviceInfo = 'getDeviceInfo';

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
  final Future<SubscriptionDeviceMetadata?> Function()? _deviceMetadataLoader;
  final Future<bool> Function()? _notificationPermissionRequester;
  final UriParser _uriParser;
  final SubscriptionParser _subscriptionParser;
  final XrayJsonParser _xrayJsonParser;
  final ServerLatencyTester _latencyTester;
  final DateTime Function() _clock;
  final bool _ownsConnectionController;
  final WindowsVpnRuntime? _windowsRuntime;
  final WindowsVpnPlatformBridge? _windowsPlatformBridge;
  final AtomicFileStore? _windowsModeStore;
  final void Function(String? interfaceName)?
  _onWindowsOutboundInterfaceResolved;
  final Random _random = Random.secure();
  final Map<String, ServerLatencyResult> _latencies =
      <String, ServerLatencyResult>{};

  StreamSubscription<EngineConnectionState>? _connectionSubscription;

  VaultSnapshot _vault = VaultSnapshot.empty();
  AppDeviceIdState? _deviceIdState;
  SubscriptionDeviceMetadata? _cachedDeviceMetadata;
  bool _deviceMetadataLoaded = false;
  EngineConnectionState _connectionState;
  Locale? _locale;
  ThemeMode _themeMode = ThemeMode.dark;
  WindowsConnectionMode _windowsConnectionMode =
      WindowsConnectionMode.systemProxy;
  bool _isWindowsAdmin = false;

  bool _isInitialized = false;
  bool _isBusy = false;
  bool _disposed = false;
  bool _isTestingLatencies = false;
  int _latencyTestGeneration = 0;
  EngineErrorCode? _lastEngineError;
  SubscriptionFetchErrorCode? _lastFetchError;

  /// Creates an [ElarabyAppController] wired to the current platform's private
  /// storage, OS key wrapping (Android Keystore or Windows DPAPI), encrypted
  /// device ID storage, and real Xray runtime.
  static Future<ElarabyAppController> createDefault({
    AndroidStoragePathResolver pathResolver =
        const AndroidStoragePathResolver(),
    WindowsStoragePathResolver windowsPathResolver =
        const WindowsStoragePathResolver(),
    SubscriptionFetcher subscriptionFetcher = const SubscriptionFetcher(),
  }) async {
    final isWindows = Platform.isWindows;
    final paths = isWindows
        ? await windowsPathResolver.resolve()
        : await pathResolver.resolve();
    final StorageKeyWrapper keyWrapper = isWindows
        ? WindowsDpapiKeyWrapper()
        : AndroidKeystoreKeyWrapper();
    final keyManager = StorageKeyManager(
      wrappedKeyStore: AtomicFileStore(paths.wrappedKeyFilePath),
      keyWrapper: keyWrapper,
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

    if (isWindows) {
      const proxyOptions = WindowsXrayProxyOptions();
      const platformBridge = WindowsVpnPlatformBridge();
      final runtime = WindowsVpnRuntime(
        proxyOptions: proxyOptions,
        platformBridge: platformBridge,
      );
      String? resolvedOutboundInterface;
      final configBuilder = _DynamicWindowsXrayConfigBuilder(
        proxyOptions: proxyOptions,
        modeProvider: () => runtime.mode,
        outboundInterfaceProvider: () => resolvedOutboundInterface,
      );
      final connectionController = ConnectionController(
        runtime: runtime,
        configBuilder: configBuilder,
      );
      final windowsModeStore = AtomicFileStore(
        '${paths.baseDir}${Platform.pathSeparator}windows_mode.txt',
      );
      return ElarabyAppController(
        vaultRepository: vaultRepository,
        deviceIdStore: deviceIdStore,
        localeStore: localeStore,
        themeStore: themeStore,
        connectionController: connectionController,
        subscriptionFetcher: subscriptionFetcher,
        deviceMetadataLoader: _loadWindowsDeviceMetadata,
        windowsRuntime: runtime,
        windowsPlatformBridge: platformBridge,
        windowsModeStore: windowsModeStore,
        onWindowsOutboundInterfaceResolved: (String? iface) {
          resolvedOutboundInterface = iface;
        },
      );
    }

    final runtime = AndroidVpnRuntime();
    final connectionController = ConnectionController(
      runtime: runtime,
      configBuilder: const AndroidXrayConfigBuilder(),
    );

    return ElarabyAppController(
      vaultRepository: vaultRepository,
      deviceIdStore: deviceIdStore,
      localeStore: localeStore,
      themeStore: themeStore,
      connectionController: connectionController,
      subscriptionFetcher: subscriptionFetcher,
      deviceMetadataLoader: _loadAndroidDeviceMetadata,
      notificationPermissionRequester: runtime.requestNotificationPermission,
    );
  }

  static Future<SubscriptionDeviceMetadata?>
  _loadWindowsDeviceMetadata() async {
    return SubscriptionDeviceMetadata(
      deviceOs: 'Windows',
      osVersion: Platform.operatingSystemVersion.trim(),
      deviceModel: 'PC',
    );
  }

  static Future<SubscriptionDeviceMetadata?>
  _loadAndroidDeviceMetadata() async {
    try {
      final raw = await _deviceInfoChannel.invokeMethod<dynamic>(
        _methodGetDeviceInfo,
      );
      if (raw is! Map<Object?, Object?>) {
        return null;
      }
      final deviceOs = (raw['deviceOs'] as String?)?.trim() ?? '';
      final osVersion = (raw['osVersion'] as String?)?.trim() ?? '';
      final deviceModel = (raw['deviceModel'] as String?)?.trim() ?? '';
      if (deviceOs.isEmpty && osVersion.isEmpty && deviceModel.isEmpty) {
        return null;
      }
      return SubscriptionDeviceMetadata(
        deviceOs: deviceOs,
        osVersion: osVersion,
        deviceModel: deviceModel,
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    } catch (_) {
      return null;
    }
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

  /// The subscription the active profile belongs to, if any.
  Subscription? get activeSubscription {
    final subscriptionId = activeProfile?.subscriptionId;
    if (subscriptionId == null) return null;
    return _findSubscriptionById(subscriptionId);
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
  bool get supportsWindowsConnectionMode => _windowsRuntime != null;
  WindowsConnectionMode get windowsConnectionMode => _windowsConnectionMode;
  bool get isWindowsAdmin => _isWindowsAdmin;
  bool get isInitialized => _isInitialized;
  bool get isBusy => _isBusy;
  EngineErrorCode? get lastEngineError => _lastEngineError;
  SubscriptionFetchErrorCode? get lastFetchError => _lastFetchError;

  bool get isTestingLatencies => _isTestingLatencies;

  Map<String, ServerLatencyResult> get latencies =>
      Map<String, ServerLatencyResult>.unmodifiable(_latencies);

  ServerLatencyResult latencyForProfile(String profileId) {
    return _latencies[profileId] ?? const ServerLatencyResult.untested();
  }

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

      if (_windowsPlatformBridge != null) {
        _isWindowsAdmin = await _windowsPlatformBridge.isRunningAsAdmin();
        final savedMode = await _loadSavedWindowsMode();
        if (savedMode == WindowsConnectionMode.tun && _isWindowsAdmin) {
          _windowsConnectionMode = WindowsConnectionMode.tun;
        } else {
          _windowsConnectionMode = WindowsConnectionMode.systemProxy;
        }
        _windowsRuntime?.setMode(_windowsConnectionMode);
      }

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

  /// Immediately classifies pasted input as a single proxy URI, Xray JSON,
  /// HTTPS subscription URL, or unrecognized link without mutating state.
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

    if (XrayJsonParser.looksLikeJson(trimmed)) {
      try {
        final parseResult = _xrayJsonParser.parse(
          trimmed,
          source: ProfileSource.manual,
        );
        final validProfiles = _filterRoutableSubscriptionProfiles(
          parseResult.profiles,
        );
        if (validProfiles.isEmpty) {
          final errorCode = parseResult.errors.isNotEmpty
              ? parseResult.errors.first.code
              : EngineErrorCode.invalidHost;
          return ImportPreview(
            kind: ImportInputKind.unrecognized,
            engineErrorCode: errorCode,
          );
        }
        return ImportPreview(
          kind: ImportInputKind.jsonConfig,
          profile: validProfiles.length == 1 ? validProfiles.single : null,
          profiles: validProfiles,
          isHysteria2: validProfiles.any(
            (Profile p) => p.protocol == VpnProtocol.hysteria2,
          ),
          rejectedCount: parseResult.errors.length,
        );
      } on EngineException catch (e) {
        return ImportPreview(
          kind: ImportInputKind.unrecognized,
          engineErrorCode: e.code,
        );
      } catch (_) {
        return const ImportPreview(
          kind: ImportInputKind.unrecognized,
          engineErrorCode: EngineErrorCode.invalidJson,
        );
      }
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

  /// Parses pasted Xray JSON configuration(s), filters out unroutable
  /// placeholder hosts and duplicates already in the vault, and persists the
  /// valid profiles into the encrypted vault.
  Future<JsonImportResult> importXrayJson(String rawJson) async {
    _clearErrorsInternal();
    _setBusy(true);
    try {
      final parseResult = _xrayJsonParser.parse(
        rawJson.trim(),
        source: ProfileSource.manual,
      );
      final validProfiles = _filterRoutableSubscriptionProfiles(
        parseResult.profiles,
      );

      if (validProfiles.isEmpty) {
        final errorCode = parseResult.errors.isNotEmpty
            ? parseResult.errors.first.code
            : EngineErrorCode.invalidHost;
        throw EngineException(errorCode);
      }

      final existingProfiles = _vault.profiles;
      final profilesToSave = <Profile>[];
      var skippedDuplicates = parseResult.skippedDuplicates;

      for (final candidate in validProfiles) {
        final alreadyInVault = existingProfiles.any(
          (Profile existing) => areConnectionEquivalent(existing, candidate),
        );
        if (alreadyInVault) {
          skippedDuplicates++;
        } else {
          profilesToSave.add(candidate);
        }
      }

      var updatedVault = _vault;
      for (final profile in profilesToSave) {
        updatedVault = await _vaultRepository.upsertProfile(profile);
      }

      if (updatedVault.activeProfileId == null && profilesToSave.isNotEmpty) {
        updatedVault = await _vaultRepository.setActiveProfile(
          profilesToSave.first.id,
        );
      }

      _vault = updatedVault;
      _notifySafe();

      return JsonImportResult(
        profiles: List<Profile>.unmodifiable(profilesToSave),
        importedCount: profilesToSave.length,
        skippedDuplicates: skippedDuplicates,
        rejectedCount: parseResult.errors.length,
      );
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
  /// Sends the encrypted app-scoped `x-hwid` header and real device/OS
  /// metadata only when the user has explicitly enabled
  /// [sendDeviceIdWithSubscriptions]. Provider-reported usage/expiry
  /// metadata is stored as-is; when the provider sends none, any previously
  /// stored usage is cleared instead of showing stale numbers.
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
      final deviceMetadataToSend = deviceIdToSend != null
          ? await _resolveDeviceMetadata()
          : null;
      final fetchResult = await _subscriptionFetcher.fetchWithUsage(
        normalizedUrl,
        deviceId: deviceIdToSend,
        deviceMetadata: deviceMetadataToSend,
      );

      final existing = _findSubscriptionByUrl(normalizedUrl);
      final subscriptionId = existing?.id ?? _generateSubscriptionId();
      final parseResult = _subscriptionParser.parse(
        fetchResult.body,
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
        usage: fetchResult.usage,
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
      _pruneStaleLatencies();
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

  /// Refreshes every saved subscription one by one through the same path as
  /// [refreshSubscription], continuing past individual failures and
  /// reporting only success/failure counts.
  Future<RefreshAllSubscriptionsResult> refreshAllSubscriptions() async {
    final subscriptionIds = _vault.subscriptions
        .map((Subscription sub) => sub.id)
        .toList(growable: false);

    var succeededCount = 0;
    var failedCount = 0;
    for (final subscriptionId in subscriptionIds) {
      try {
        await refreshSubscription(subscriptionId);
        succeededCount++;
      } catch (_) {
        failedCount++;
      }
    }

    return RefreshAllSubscriptionsResult(
      succeededCount: succeededCount,
      failedCount: failedCount,
    );
  }

  /// Selects the active profile. If the tunnel is currently connected or
  /// connecting for another profile, disconnects and automatically reconnects
  /// using the newly selected profile.
  Future<void> selectActiveProfile(String? profileId) async {
    if (profileId == _vault.activeProfileId) return;

    final shouldReconnect =
        profileId != null &&
        (_connectionState.status == EngineConnectionStatus.connected ||
            _connectionState.status == EngineConnectionStatus.connecting);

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

    if (shouldReconnect && !_disposed && _vault.activeProfileId == profileId) {
      await connect();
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
      _pruneStaleLatencies();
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
      _pruneStaleLatencies();
      _notifySafe();
    } on EngineException catch (e) {
      _lastEngineError = e.code;
      _notifySafe();
      rethrow;
    } finally {
      _setBusy(false);
    }
  }

  /// Probes a single saved profile via TCP handshake and updates its cached
  /// latency state. UDP-only protocols (such as Hysteria2) report
  /// [ServerLatencyStatus.notApplicable].
  Future<ServerLatencyResult> testProfileLatency(String profileId) async {
    final profile = _findProfileById(profileId);
    if (profile == null) {
      return const ServerLatencyResult.untested();
    }

    if (!ServerLatencyTester.supportsTcpProbe(profile)) {
      const result = ServerLatencyResult.notApplicable();
      _latencies[profileId] = result;
      _notifySafe();
      return result;
    }

    final generation = _latencyTestGeneration;
    _latencies[profileId] = const ServerLatencyResult.testing();
    _notifySafe();

    final result = await _latencyTester.testProfile(profile);
    if (_disposed ||
        generation != _latencyTestGeneration ||
        _findProfileById(profileId) == null) {
      return result;
    }

    _latencies[profileId] = result;
    _notifySafe();
    return result;
  }

  /// Probes all currently saved profiles with bounded concurrency, updating
  /// listeners incrementally as each probe finishes.
  Future<void> testAllProfileLatencies() async {
    final snapshot = List<Profile>.of(_vault.profiles);
    final generation = ++_latencyTestGeneration;

    if (snapshot.isEmpty) {
      _latencies.clear();
      _isTestingLatencies = false;
      _notifySafe();
      return;
    }

    _isTestingLatencies = true;
    for (final profile in snapshot) {
      _latencies[profile.id] = ServerLatencyTester.supportsTcpProbe(profile)
          ? const ServerLatencyResult.testing()
          : const ServerLatencyResult.notApplicable();
    }
    _notifySafe();

    try {
      await _latencyTester.testAll(
        snapshot,
        isCancelled: () => _disposed || generation != _latencyTestGeneration,
        onResult: (String profileId, ServerLatencyResult result) {
          if (_disposed ||
              generation != _latencyTestGeneration ||
              _findProfileById(profileId) == null) {
            return;
          }
          _latencies[profileId] = result;
          _notifySafe();
        },
      );
    } finally {
      if (!_disposed && generation == _latencyTestGeneration) {
        _isTestingLatencies = false;
        _notifySafe();
      }
    }
  }

  /// Cancels any in-flight batch latency test and resets unfinished items to
  /// [ServerLatencyStatus.untested].
  void cancelLatencyTests() {
    if (!_isTestingLatencies) return;
    _latencyTestGeneration++;
    _latencies.removeWhere(
      (_, ServerLatencyResult value) =>
          value.status == ServerLatencyStatus.testing,
    );
    _isTestingLatencies = false;
    _notifySafe();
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

  /// Switches between Windows System Proxy and TUN modes. If currently
  /// connected or connecting, disconnects and reconnects automatically in the
  /// newly selected mode.
  Future<void> setWindowsConnectionMode(WindowsConnectionMode mode) async {
    final windowsRuntime = _windowsRuntime;
    if (windowsRuntime == null || mode == _windowsConnectionMode) return;
    if (mode == WindowsConnectionMode.tun && !_isWindowsAdmin) {
      return;
    }

    final shouldReconnect =
        _connectionState.status == EngineConnectionStatus.connected ||
        _connectionState.status == EngineConnectionStatus.connecting;

    _clearErrorsInternal();
    _setBusy(true);
    try {
      if (isTunnelActive) {
        await _disconnectSafely();
      }
      _windowsConnectionMode = mode;
      windowsRuntime.setMode(mode);
      await _saveWindowsMode(mode);
      _notifySafe();
    } finally {
      _setBusy(false);
    }

    if (shouldReconnect && !_disposed && activeProfile != null) {
      await connect();
    }
  }

  /// Persists TUN as the desired mode, cleanly stops any active tunnel, and
  /// requests a UAC-elevated relaunch on Windows. Returns `true` when the
  /// elevated instance was launched successfully.
  Future<bool> relaunchWindowsAsAdminForTun() async {
    final bridge = _windowsPlatformBridge;
    if (bridge == null) return false;

    await _saveWindowsMode(WindowsConnectionMode.tun);
    if (isTunnelActive) {
      await _disconnectSafely();
    }
    return bridge.relaunchAsAdmin();
  }

  Future<WindowsConnectionMode> _loadSavedWindowsMode() async {
    final store = _windowsModeStore;
    if (store == null) return WindowsConnectionMode.systemProxy;
    try {
      final bytes = await store.readBytes();
      if (bytes == null || bytes.isEmpty) {
        return WindowsConnectionMode.systemProxy;
      }
      final raw = utf8.decode(bytes).trim().toLowerCase();
      return raw == 'tun'
          ? WindowsConnectionMode.tun
          : WindowsConnectionMode.systemProxy;
    } catch (_) {
      return WindowsConnectionMode.systemProxy;
    }
  }

  Future<void> _saveWindowsMode(WindowsConnectionMode mode) async {
    final store = _windowsModeStore;
    if (store == null) return;
    try {
      final raw = mode == WindowsConnectionMode.tun ? 'tun' : 'systemProxy';
      await store.writeBytes(Uint8List.fromList(utf8.encode(raw)));
    } catch (_) {
      // Non-sensitive preference; ignore persistence failure.
    }
  }

  /// Connects using the currently selected active profile.
  ///
  /// Requests the notification permission first so the foreground-service
  /// notification (with its quick Disconnect action) can actually appear;
  /// a denied permission never blocks the connection itself.
  Future<void> connect() async {
    final profile = activeProfile;
    if (profile == null) return;

    _clearErrorsInternal();
    final requester = _notificationPermissionRequester;
    if (requester != null) {
      try {
        await requester();
      } catch (_) {
        // Notification permission is best-effort only.
      }
    }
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

  Future<SubscriptionDeviceMetadata?> _resolveDeviceMetadata() async {
    if (_deviceMetadataLoaded) {
      return _cachedDeviceMetadata;
    }
    _deviceMetadataLoaded = true;
    final loader = _deviceMetadataLoader;
    if (loader == null) {
      return null;
    }
    try {
      _cachedDeviceMetadata = await loader();
    } catch (_) {
      _cachedDeviceMetadata = null;
    }
    return _cachedDeviceMetadata;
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

  Profile? _findProfileById(String profileId) {
    for (final profile in _vault.profiles) {
      if (profile.id == profileId) return profile;
    }
    return null;
  }

  void _pruneStaleLatencies() {
    final validIds = _vault.profiles.map((Profile p) => p.id).toSet();
    _latencies.removeWhere((String id, _) => !validIds.contains(id));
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
    _latencyTestGeneration++;
    _isTestingLatencies = false;
    _disposed = true;
    unawaited(_connectionSubscription?.cancel());
    if (_ownsConnectionController) {
      unawaited(_connectionController.dispose());
    }
    super.dispose();
  }
}

class _DynamicWindowsXrayConfigBuilder implements RuntimeConfigBuilder {
  const _DynamicWindowsXrayConfigBuilder({
    required this.proxyOptions,
    required this.modeProvider,
    required this.outboundInterfaceProvider,
  });

  final WindowsXrayProxyOptions proxyOptions;
  final WindowsConnectionMode Function() modeProvider;
  final String? Function() outboundInterfaceProvider;

  WindowsXrayConfigBuilder _currentBuilder() {
    final mode = modeProvider();
    if (mode == WindowsConnectionMode.tun) {
      return const WindowsXrayConfigBuilder(
        mode: WindowsConnectionMode.tun,
        tunOptions: WindowsXrayTunOptions(),
      );
    }
    return WindowsXrayConfigBuilder(
      mode: WindowsConnectionMode.systemProxy,
      options: proxyOptions,
    );
  }

  @override
  Map<String, dynamic> build(Profile profile) =>
      _currentBuilder().build(profile);

  @override
  String buildJson(Profile profile, {bool pretty = false}) =>
      _currentBuilder().buildJson(profile, pretty: pretty);
}
