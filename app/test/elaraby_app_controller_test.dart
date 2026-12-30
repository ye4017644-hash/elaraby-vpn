import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:elaraby_app/core/android_storage_paths.dart';
import 'package:elaraby_app/core/app_device_id_store.dart';
import 'package:elaraby_app/core/app_theme_store.dart';
import 'package:elaraby_app/core/elaraby_app_controller.dart';
import 'package:elaraby_app/core/server_latency_tester.dart';
import 'package:elaraby_app/core/subscription_fetcher.dart';
import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/runtime/runtime.dart';
import 'package:elaraby_engine/storage/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const vlessUri =
      'vless://11111111-2222-3333-4444-555555555555@vless.example.com:443'
      '?security=reality&encryption=none&pbk=testpbk123&fp=random&spx=%2F'
      '&type=tcp&flow=xtls-rprx-vision&sni=vless.example.com&sid=01020304#NL-Reality';

  const trojanUri =
      'trojan://secretpass@trojan.example.com:443'
      '?security=tls&sni=trojan.example.com#DE-Trojan';

  const hysteria2Uri =
      'hysteria2://hy2pass@hy2.example.com:443/?sni=hy2.example.com#HY2-Node';

  const dummyZeroUri =
      'vless://11111111-2222-3333-4444-555555555555@0.0.0.0:1'
      '?encryption=none#%D0%9E%D0%B1%D0%BD%D0%BE%D0%B2%D0%B8%D1%82%D0%B5%20%D0%BF%D1%80%D0%B8%D0%BB%D0%BE%D0%B6%D0%B5%D0%BD%D0%B8%D0%B5';

  const dummyLoopbackV4Uri =
      'vless://11111111-2222-3333-4444-555555555555@127.0.0.1:443'
      '?encryption=none#Info-Loopback';

  const dummyIpv6AnyUri =
      'vless://11111111-2222-3333-4444-555555555555@[::]:443'
      '?encryption=none#Info-IPv6Any';

  const dummyIpv6LoopbackUri =
      'vless://11111111-2222-3333-4444-555555555555@[::1]:443'
      '?encryption=none#Info-IPv6Loopback';

  const dummyLocalhostDotUri =
      'vless://11111111-2222-3333-4444-555555555555@LOCALHOST.:443'
      '?encryption=none#Info-Localhost';

  const lanProfileUri =
      'vless://11111111-2222-3333-4444-555555555555@192.168.1.10:1'
      '?encryption=none#%D0%9E%D0%B1%D0%BD%D0%BE%D0%B2%D0%B8%D1%82%D0%B5%20%D0%BF%D1%80%D0%B8%D0%BB%D0%BE%D0%B6%D0%B5%D0%BD%D0%B8%D0%B5';

  Directory createTempDir() {
    final dir = Directory.systemTemp.createTempSync('elaraby_ctrl_test_');
    addTearDown(() {
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    });
    return dir;
  }

  ({
    ElarabyAppController controller,
    _FakeVpnRuntime runtime,
    AppStoragePaths paths,
  })
  buildHarness({
    required Directory dir,
    SubscriptionFetcher? subscriptionFetcher,
    ServerLatencyTester? latencyTester,
    DateTime Function()? clock,
  }) {
    final paths = AppStoragePaths.fromBaseDir(dir.path);
    final keyManager = StorageKeyManager(
      wrappedKeyStore: AtomicFileStore(paths.wrappedKeyFilePath),
      keyWrapper: _FakeKeyWrapper(),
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
    final runtime = _FakeVpnRuntime();
    final connectionController = ConnectionController(
      runtime: runtime,
      configBuilder: const AndroidXrayConfigBuilder(),
    );

    final controller = ElarabyAppController(
      vaultRepository: vaultRepository,
      deviceIdStore: deviceIdStore,
      localeStore: localeStore,
      themeStore: themeStore,
      connectionController: connectionController,
      subscriptionFetcher: subscriptionFetcher ?? _FakeSubscriptionFetcher(),
      latencyTester: latencyTester ?? const ServerLatencyTester(),
      clock: clock ?? () => DateTime.utc(2026, 12, 22, 12, 0, 0),
    );
    addTearDown(controller.dispose);

    return (controller: controller, runtime: runtime, paths: paths);
  }

  group('AppStoragePaths & AppThemeStore', () {
    test('builds expected storage file names including locale.json and device_id.enc', () {
      final dir = createTempDir();
      final paths = AppStoragePaths.fromBaseDir(
        '${dir.path}${Platform.pathSeparator}',
      );

      expect(paths.vaultFilePath, endsWith('vault.enc'));
      expect(paths.wrappedKeyFilePath, endsWith('vault.key'));
      expect(paths.localeFilePath, endsWith('locale.json'));
      expect(paths.themeFilePath, endsWith('theme.txt'));
      expect(paths.deviceIdFilePath, endsWith('device_id.enc'));
    });

    test('AppThemeStore defaults to dark, persists values, and tolerates corrupt bytes', () async {
      final dir = createTempDir();
      final paths = AppStoragePaths.fromBaseDir(dir.path);
      final rawStore = AtomicFileStore(paths.themeFilePath);
      final themeStore = AppThemeStore(store: rawStore);

      expect(await themeStore.loadThemeMode(), ThemeMode.dark);

      await themeStore.saveThemeMode(ThemeMode.system);
      expect(await themeStore.loadThemeMode(), ThemeMode.system);

      await themeStore.saveThemeMode(ThemeMode.light);
      expect(await themeStore.loadThemeMode(), ThemeMode.light);

      await themeStore.saveThemeMode(ThemeMode.dark);
      expect(await themeStore.loadThemeMode(), ThemeMode.dark);

      await rawStore.writeBytes(Uint8List.fromList(<int>[0xFF, 0xFE, 0x00]));
      expect(await themeStore.loadThemeMode(), ThemeMode.dark);
    });
  });

  group('ElarabyAppController - Inspect, Import & Persistence', () {
    test('inspectImportInput classifies single URI, Hysteria2, HTTPS subscription, and rejects HTTP', () async {
      final dir = createTempDir();
      final harness = buildHarness(dir: dir);
      await harness.controller.initialize();

      final vlessPreview = harness.controller.inspectImportInput(vlessUri);
      expect(vlessPreview.kind, ImportInputKind.profile);
      expect(vlessPreview.profile?.protocol, VpnProtocol.vless);
      expect(vlessPreview.isHysteria2, isFalse);

      final hy2Preview = harness.controller.inspectImportInput(hysteria2Uri);
      expect(hy2Preview.kind, ImportInputKind.profile);
      expect(hy2Preview.profile?.protocol, VpnProtocol.hysteria2);
      expect(hy2Preview.isHysteria2, isTrue);

      final subPreview = harness.controller.inspectImportInput(
        'https://sub.example.com/feed',
      );
      expect(subPreview.kind, ImportInputKind.subscription);
      expect(subPreview.subscriptionUri?.host, 'sub.example.com');

      final httpPreview = harness.controller.inspectImportInput(
        'http://insecure.example.com/feed',
      );
      expect(httpPreview.kind, ImportInputKind.unrecognized);
      expect(httpPreview.fetchErrorCode, SubscriptionFetchErrorCode.invalidUrl);

      final badPreview = harness.controller.inspectImportInput('not-a-link');
      expect(badPreview.kind, ImportInputKind.unrecognized);
      expect(badPreview.engineErrorCode, isNotNull);
    });

    test('imports single VLESS URI into encrypted vault and persists across reloads', () async {
      final dir = createTempDir();
      final harness1 = buildHarness(dir: dir);
      await harness1.controller.initialize();

      expect(harness1.controller.themeMode, ThemeMode.dark);

      final saved = await harness1.controller.importSingleProfileUri(vlessUri);
      expect(harness1.controller.profiles, hasLength(1));
      expect(harness1.controller.manualProfiles, hasLength(1));
      expect(harness1.controller.activeProfileId, saved.id);
      expect(harness1.controller.activeProfile?.server, 'vless.example.com');

      await harness1.controller.setLocale(const Locale('ar'));
      await harness1.controller.setThemeMode(ThemeMode.light);

      final harness2 = buildHarness(dir: dir);
      await harness2.controller.initialize();

      expect(harness2.controller.profiles, hasLength(1));
      expect(harness2.controller.activeProfileId, saved.id);
      expect(harness2.controller.locale, const Locale('ar'));
      expect(harness2.controller.themeMode, ThemeMode.light);
    });

    test(
      'saves Hysteria2 profile and connects via Xray hysteria outbound',
      () async {
        final dir = createTempDir();
        final harness = buildHarness(dir: dir);
        await harness.controller.initialize();

        final hy2 = await harness.controller.importSingleProfileUri(
          hysteria2Uri,
        );
        expect(harness.controller.profiles, hasLength(1));
        expect(harness.controller.activeProfileId, hy2.id);

        await harness.controller.connect();

        expect(harness.runtime.startCallCount, 1);
        expect(harness.controller.lastEngineError, isNull);
        expect(
          harness.controller.connectionState.status,
          EngineConnectionStatus.connected,
        );
        expect(harness.controller.connectionState.activeProfileId, hy2.id);

        final decoded =
            jsonDecode(harness.runtime.lastConfigJson!) as Map<String, dynamic>;
        final proxy =
            (decoded['outbounds'] as List<dynamic>).first
                as Map<String, dynamic>;
        expect(proxy['protocol'], 'hysteria');
        expect(
          (proxy['streamSettings'] as Map<String, dynamic>)['network'],
          'hysteria',
        );
      },
    );

    test('inspects and imports pasted Xray JSON, filters dummy hosts, and deduplicates against vault', () async {
      final dir = createTempDir();
      final harness = buildHarness(dir: dir);
      await harness.controller.initialize();

      final xrayJson = jsonEncode(<Map<String, dynamic>>[
        <String, dynamic>{
          'remarks': 'JSON-VLESS',
          'outbounds': <Map<String, dynamic>>[
            <String, dynamic>{
              'protocol': 'vless',
              'settings': <String, dynamic>{
                'vnext': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'address': 'json-node.example.com',
                    'port': 443,
                    'users': <Map<String, dynamic>>[
                      <String, dynamic>{
                        'id': '11111111-2222-3333-4444-555555555555',
                        'encryption': 'none',
                      },
                    ],
                  },
                ],
              },
              'streamSettings': <String, dynamic>{
                'network': 'tcp',
                'security': 'tls',
                'tlsSettings': <String, dynamic>{
                  'serverName': 'json-node.example.com',
                },
              },
            },
          ],
        },
        // Dummy placeholder host -> must be filtered out.
        <String, dynamic>{
          'remarks': 'Dummy-Zero',
          'outbounds': <Map<String, dynamic>>[
            <String, dynamic>{
              'protocol': 'trojan',
              'settings': <String, dynamic>{
                'servers': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'address': '0.0.0.0',
                    'port': 443,
                    'password': 'dummy-password',
                  },
                ],
              },
            },
          ],
        },
        // Unsupported protocol -> must be counted as rejected.
        <String, dynamic>{
          'remarks': 'WG-Unsupported',
          'outbounds': <Map<String, dynamic>>[
            <String, dynamic>{'protocol': 'wireguard'},
          ],
        },
      ]);

      final preview = harness.controller.inspectImportInput(xrayJson);
      expect(preview.kind, ImportInputKind.jsonConfig);
      expect(preview.profiles, hasLength(1));
      expect(preview.profile?.name, 'JSON-VLESS');
      expect(preview.rejectedCount, 1);

      final firstImport = await harness.controller.importXrayJson(xrayJson);
      expect(firstImport.importedCount, 1);
      expect(firstImport.skippedDuplicates, 0);
      expect(firstImport.rejectedCount, 1);
      expect(harness.controller.profiles, hasLength(1));
      expect(harness.controller.activeProfile?.server, 'json-node.example.com');

      // Re-importing the exact same JSON must skip the existing vault profile.
      final secondImport = await harness.controller.importXrayJson(xrayJson);
      expect(secondImport.importedCount, 0);
      expect(secondImport.skippedDuplicates, 1);
      expect(harness.controller.profiles, hasLength(1));
    });
  });

  group('ElarabyAppController - Device ID Consent & Fail-Closed Init', () {
    test('defaults sendDeviceIdWithSubscriptions to false, sends x-hwid only when enabled, persists across reloads, and rotates on reset', () async {
      final dir = createTempDir();
      final fetcher1 = _FakeSubscriptionFetcher(
        onFetch: (String url, String? deviceId) async => '$vlessUri\n',
      );
      final harness1 = buildHarness(dir: dir, subscriptionFetcher: fetcher1);
      await harness1.controller.initialize();

      expect(harness1.controller.isDeviceIdAvailable, isTrue);
      expect(harness1.controller.sendDeviceIdWithSubscriptions, isFalse);

      // Opt-in disabled by default -> no x-hwid sent.
      final imported = await harness1.controller.importSubscriptionUrl(
        'https://sub.example.com/list',
      );
      expect(fetcher1.capturedDeviceIds, <String?>[null]);

      // Enable opt-in -> sends 32-char hex x-hwid.
      await harness1.controller.setSendDeviceIdWithSubscriptions(true);
      expect(harness1.controller.sendDeviceIdWithSubscriptions, isTrue);

      await harness1.controller.refreshSubscription(imported.subscription.id);
      expect(fetcher1.capturedDeviceIds, hasLength(2));
      final firstId = fetcher1.capturedDeviceIds.last;
      expect(firstId, isNotNull);
      expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(firstId!), isTrue);

      // Reload controller -> preserves opt-in flag and exact same device ID.
      final fetcher2 = _FakeSubscriptionFetcher(
        onFetch: (String url, String? deviceId) async => '$vlessUri\n',
      );
      final harness2 = buildHarness(dir: dir, subscriptionFetcher: fetcher2);
      await harness2.controller.initialize();

      expect(harness2.controller.isDeviceIdAvailable, isTrue);
      expect(harness2.controller.sendDeviceIdWithSubscriptions, isTrue);

      await harness2.controller.refreshSubscription(imported.subscription.id);
      expect(fetcher2.capturedDeviceIds, <String?>[firstId]);

      // Reset device ID -> generates new 32-char hex ID and preserves opt-in true.
      await harness2.controller.resetDeviceId();
      expect(harness2.controller.sendDeviceIdWithSubscriptions, isTrue);

      await harness2.controller.refreshSubscription(imported.subscription.id);
      final rotatedId = fetcher2.capturedDeviceIds.last;
      expect(rotatedId, isNotNull);
      expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(rotatedId!), isTrue);
      expect(rotatedId, isNot(firstId));

      // Disable opt-in -> stops sending x-hwid.
      await harness2.controller.setSendDeviceIdWithSubscriptions(false);
      expect(harness2.controller.sendDeviceIdWithSubscriptions, isFalse);

      await harness2.controller.refreshSubscription(imported.subscription.id);
      expect(fetcher2.capturedDeviceIds.last, isNull);
    });

    test('initialize loads vault first and does not create vault.key or device_id.enc when vault.enc exists without wrapped key', () async {
      final dir = createTempDir();
      final paths = AppStoragePaths.fromBaseDir(dir.path);
      final vaultFile = File(paths.vaultFilePath);
      await vaultFile.parent.create(recursive: true);
      await vaultFile.writeAsBytes(utf8.encode('existing-encrypted-vault'));

      final harness = buildHarness(dir: dir);
      await harness.controller.initialize();

      expect(
        harness.controller.lastEngineError,
        EngineErrorCode.invalidStorageKey,
      );
      expect(harness.controller.isDeviceIdAvailable, isFalse);
      expect(harness.controller.sendDeviceIdWithSubscriptions, isFalse);
      expect(await File(paths.wrappedKeyFilePath).exists(), isFalse);
      expect(await File(paths.deviceIdFilePath).exists(), isFalse);
    });
  });

  group('ElarabyAppController - Subscriptions, Cascade Delete & Runtime Wiring', () {
    test('imports, refreshes, and cascade-deletes subscription and all its profiles', () async {
      final dir = createTempDir();
      var payload = '$vlessUri\n$trojanUri\n';
      final fetcher = _FakeSubscriptionFetcher(
        onFetch: (String url, String? deviceId) async => payload,
      );
      var tick = 0;
      final harness = buildHarness(
        dir: dir,
        subscriptionFetcher: fetcher,
        clock: () => DateTime.utc(2026, 12, 22, 12, tick++),
      );
      await harness.controller.initialize();

      // Add one manual profile first so we verify cascade delete only removes subscription profiles.
      final manual = await harness.controller.importSingleProfileUri(trojanUri);

      final importResult = await harness.controller.importSubscriptionUrl(
        'https://sub.example.com/list',
        name: 'Primary Sub',
      );
      expect(importResult.subscription.name, 'Primary Sub');
      expect(importResult.importedCount, 2);
      expect(importResult.hasHysteria2Profiles, isFalse);
      expect(harness.controller.subscriptions, hasLength(1));
      expect(
        harness.controller.countProfilesForSubscription(
          importResult.subscription.id,
        ),
        2,
      );
      expect(harness.controller.manualProfiles, hasLength(1));

      // Refresh subscription with a smaller Base64-encoded list including a Hysteria2 node.
      payload = base64Encode(utf8.encode('$vlessUri\n$hysteria2Uri\n'));
      final refreshResult = await harness.controller.refreshSubscription(
        importResult.subscription.id,
      );
      expect(refreshResult.importedCount, 2);
      expect(refreshResult.hasHysteria2Profiles, isTrue);

      // Select a profile from the subscription and connect.
      final subProfiles = harness.controller.profilesForSubscription(
        importResult.subscription.id,
      );
      final vlessSubProfile = subProfiles.firstWhere(
        (p) => p.protocol == VpnProtocol.vless,
      );
      await harness.controller.selectActiveProfile(vlessSubProfile.id);
      await harness.controller.connect();
      expect(
        harness.controller.connectionState.status,
        EngineConnectionStatus.connected,
      );

      // Cascade delete subscription while active -> must disconnect first and remove its profiles.
      await harness.controller.deleteSubscription(importResult.subscription.id);
      expect(harness.runtime.stopCallCount, greaterThanOrEqualTo(1));
      expect(
        harness.controller.connectionState.status,
        EngineConnectionStatus.disconnected,
      );
      expect(harness.controller.subscriptions, isEmpty);
      expect(harness.controller.profiles, hasLength(1));
      expect(harness.controller.profiles.single.id, manual.id);
    });

    test('rejects dummy-only subscription import with emptySubscription without creating records or changing active profile', () async {
      final dir = createTempDir();
      final fetcher = _FakeSubscriptionFetcher(
        onFetch: (String url, String? deviceId) async =>
            '$dummyZeroUri\n$dummyLoopbackV4Uri\n$dummyIpv6AnyUri\n$dummyIpv6LoopbackUri\n$dummyLocalhostDotUri\n',
      );
      final harness = buildHarness(dir: dir, subscriptionFetcher: fetcher);
      await harness.controller.initialize();

      final existingManual = await harness.controller.importSingleProfileUri(
        vlessUri,
      );
      expect(harness.controller.activeProfileId, existingManual.id);

      await expectLater(
        () => harness.controller.importSubscriptionUrl(
          'https://sub.example.com/dummy-only',
          name: 'Dummy Sub',
        ),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.emptySubscription,
          ),
        ),
      );

      expect(
        harness.controller.lastEngineError,
        EngineErrorCode.emptySubscription,
      );
      expect(harness.controller.subscriptions, isEmpty);
      expect(harness.controller.profiles, hasLength(1));
      expect(harness.controller.profiles.single.id, existingManual.id);
      expect(harness.controller.activeProfileId, existingManual.id);
    });

    test('rejects dummy-only subscription refresh with emptySubscription while preserving existing profiles, activeProfileId, and lastUpdatedAt', () async {
      final dir = createTempDir();
      var payload = '$vlessUri\n$trojanUri\n';
      final fetcher = _FakeSubscriptionFetcher(
        onFetch: (String url, String? deviceId) async => payload,
      );
      var currentTime = DateTime.utc(2026, 12, 22, 12, 0, 0);
      final harness = buildHarness(
        dir: dir,
        subscriptionFetcher: fetcher,
        clock: () => currentTime,
      );
      await harness.controller.initialize();

      final imported = await harness.controller.importSubscriptionUrl(
        'https://sub.example.com/feed',
        name: 'Stable Sub',
      );
      final originalSubId = imported.subscription.id;
      final originalProfileIds = harness.controller
          .profilesForSubscription(originalSubId)
          .map((p) => p.id)
          .toList();
      final originalActiveId = harness.controller.activeProfileId;
      final originalUpdatedAt = imported.subscription.lastUpdatedAt;

      expect(originalProfileIds, hasLength(2));
      expect(originalActiveId, isNotNull);
      expect(originalUpdatedAt, DateTime.utc(2026, 12, 22, 12, 0, 0));

      // Advance clock and make refresh return dummy-only placeholder payload.
      currentTime = DateTime.utc(2026, 12, 22, 13, 30, 0);
      payload = '$dummyZeroUri\n$dummyLocalhostDotUri\n';

      await expectLater(
        () => harness.controller.refreshSubscription(originalSubId),
        throwsA(
          isA<EngineException>().having(
            (e) => e.code,
            'code',
            EngineErrorCode.emptySubscription,
          ),
        ),
      );

      expect(
        harness.controller.lastEngineError,
        EngineErrorCode.emptySubscription,
      );
      expect(harness.controller.subscriptions, hasLength(1));
      expect(
        harness.controller.subscriptions.single.lastUpdatedAt,
        originalUpdatedAt,
      );
      expect(
        harness.controller
            .profilesForSubscription(originalSubId)
            .map((p) => p.id)
            .toList(),
        originalProfileIds,
      );
      expect(harness.controller.activeProfileId, originalActiveId);
    });

    test('filters out dummy placeholder hosts on mixed import and refresh while keeping real and LAN profiles', () async {
      final dir = createTempDir();
      var payload =
          '$dummyZeroUri\n$vlessUri\n$dummyLoopbackV4Uri\n$lanProfileUri\n$dummyIpv6AnyUri\n';
      final fetcher = _FakeSubscriptionFetcher(
        onFetch: (String url, String? deviceId) async => payload,
      );
      var tick = 0;
      final harness = buildHarness(
        dir: dir,
        subscriptionFetcher: fetcher,
        clock: () => DateTime.utc(2026, 12, 22, 12, tick++),
      );
      await harness.controller.initialize();

      final importResult = await harness.controller.importSubscriptionUrl(
        'https://sub.example.com/mixed',
        name: 'Mixed Sub',
      );

      expect(importResult.importedCount, 2);
      final importedHosts = harness.controller
          .profilesForSubscription(importResult.subscription.id)
          .map((p) => p.server)
          .toList();
      expect(
        importedHosts,
        unorderedEquals(<String>['vless.example.com', '192.168.1.10']),
      );

      // Refresh with mixed payload containing trojan + dummy hosts -> keeps only trojan.
      payload = '$dummyIpv6LoopbackUri\n$trojanUri\n$dummyLocalhostDotUri\n';
      final refreshResult = await harness.controller.refreshSubscription(
        importResult.subscription.id,
      );

      expect(refreshResult.importedCount, 1);
      final refreshedHosts = harness.controller
          .profilesForSubscription(importResult.subscription.id)
          .map((p) => p.server)
          .toList();
      expect(refreshedHosts, <String>['trojan.example.com']);
    });

    test(
      'switching active profile while connected reconnects automatically and deleting stops tunnel first',
      () async {
        final dir = createTempDir();
        final harness = buildHarness(dir: dir);
        await harness.controller.initialize();

        final p1 = await harness.controller.importSingleProfileUri(vlessUri);
        final p2 = await harness.controller.importSingleProfileUri(trojanUri);

        await harness.controller.connect();
        expect(harness.runtime.startCallCount, 1);
        expect(
          harness.controller.connectionState.status,
          EngineConnectionStatus.connected,
        );

        // Switch to p2 while connected -> disconnects p1 and auto-reconnects p2.
        await harness.controller.selectActiveProfile(p2.id);
        expect(harness.runtime.stopCallCount, 1);
        expect(harness.runtime.startCallCount, 2);
        expect(harness.controller.activeProfileId, p2.id);
        expect(
          harness.controller.connectionState.status,
          EngineConnectionStatus.connected,
        );
        expect(harness.controller.connectionState.activeProfileId, p2.id);

        // Delete active connected p2 -> disconnects first and removes p2.
        await harness.controller.deleteProfile(p2.id);
        expect(harness.runtime.stopCallCount, 2);
        expect(
          harness.controller.connectionState.status,
          EngineConnectionStatus.disconnected,
        );
        expect(harness.controller.profiles.map((p) => p.id), <String>[p1.id]);
        expect(harness.controller.activeProfileId, isNull);
      },
    );

    test(
      'records typed fetch error when subscription download fails',
      () async {
        final dir = createTempDir();
        final fetcher = _FakeSubscriptionFetcher(
          onFetch: (String url, String? deviceId) async {
            throw const SubscriptionFetchException(
              SubscriptionFetchErrorCode.fetchFailed,
            );
          },
        );
        final harness = buildHarness(dir: dir, subscriptionFetcher: fetcher);
        await harness.controller.initialize();

        await expectLater(
          () => harness.controller.importSubscriptionUrl(
            'https://sub.example.com/fail',
          ),
          throwsA(
            isA<SubscriptionFetchException>().having(
              (e) => e.code,
              'code',
              SubscriptionFetchErrorCode.fetchFailed,
            ),
          ),
        );
        expect(
          harness.controller.lastFetchError,
          SubscriptionFetchErrorCode.fetchFailed,
        );
      },
    );
  });

  group('ElarabyAppController - Server Latency Testing', () {
    test('testProfileLatency measures TCP profile and reports notApplicable for Hysteria2 without opening socket', () async {
      final dir = createTempDir();
      var connectCalls = 0;
      final tester = ServerLatencyTester(
        connector: (String host, int port, Duration timeout) async {
          connectCalls++;
          await Future<void>.delayed(const Duration(milliseconds: 5));
        },
      );
      final harness = buildHarness(dir: dir, latencyTester: tester);
      await harness.controller.initialize();

      final vless = await harness.controller.importSingleProfileUri(vlessUri);
      final hy2 = await harness.controller.importSingleProfileUri(hysteria2Uri);

      expect(
        harness.controller.latencyForProfile(vless.id).status,
        ServerLatencyStatus.untested,
      );

      final vlessResult = await harness.controller.testProfileLatency(vless.id);
      expect(vlessResult.status, ServerLatencyStatus.reachable);
      expect(vlessResult.latencyMs, isNotNull);
      expect(vlessResult.latencyMs!, greaterThanOrEqualTo(1));
      expect(harness.controller.latencyForProfile(vless.id), vlessResult);
      expect(connectCalls, 1);

      final hy2Result = await harness.controller.testProfileLatency(hy2.id);
      expect(hy2Result.status, ServerLatencyStatus.notApplicable);
      expect(hy2Result.latencyMs, isNull);
      expect(harness.controller.latencyForProfile(hy2.id), hy2Result);
      expect(connectCalls, 1);
    });

    test('testAllProfileLatencies probes all profiles and prunes stale entries on deleteProfile', () async {
      final dir = createTempDir();
      final tester = ServerLatencyTester(
        maxConcurrency: 2,
        connector: (String host, int port, Duration timeout) async {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          if (host == 'trojan.example.com') {
            throw const SocketException('unreachable');
          }
        },
      );
      final harness = buildHarness(dir: dir, latencyTester: tester);
      await harness.controller.initialize();

      final vless = await harness.controller.importSingleProfileUri(vlessUri);
      final trojan = await harness.controller.importSingleProfileUri(trojanUri);
      final hy2 = await harness.controller.importSingleProfileUri(hysteria2Uri);

      expect(harness.controller.isTestingLatencies, isFalse);

      final runFuture = harness.controller.testAllProfileLatencies();
      expect(harness.controller.isTestingLatencies, isTrue);
      expect(
        harness.controller.latencyForProfile(hy2.id).status,
        ServerLatencyStatus.notApplicable,
      );

      await runFuture;

      expect(harness.controller.isTestingLatencies, isFalse);
      expect(
        harness.controller.latencyForProfile(vless.id).status,
        ServerLatencyStatus.reachable,
      );
      expect(
        harness.controller.latencyForProfile(trojan.id).status,
        ServerLatencyStatus.unreachable,
      );
      expect(
        harness.controller.latencyForProfile(hy2.id).status,
        ServerLatencyStatus.notApplicable,
      );

      await harness.controller.deleteProfile(trojan.id);
      expect(harness.controller.latencies.containsKey(trojan.id), isFalse);
      expect(
        harness.controller.latencyForProfile(trojan.id).status,
        ServerLatencyStatus.untested,
      );
    });

    test('cancelLatencyTests stops in-flight batch test and resets testing entries to untested', () async {
      final dir = createTempDir();
      final gate = Completer<void>();
      final tester = ServerLatencyTester(
        maxConcurrency: 1,
        connector: (String host, int port, Duration timeout) async {
          await gate.future;
        },
      );
      final harness = buildHarness(dir: dir, latencyTester: tester);
      await harness.controller.initialize();

      final vless = await harness.controller.importSingleProfileUri(vlessUri);
      final trojan = await harness.controller.importSingleProfileUri(trojanUri);

      final runFuture = harness.controller.testAllProfileLatencies();
      expect(harness.controller.isTestingLatencies, isTrue);
      expect(
        harness.controller.latencyForProfile(vless.id).status,
        ServerLatencyStatus.testing,
      );

      harness.controller.cancelLatencyTests();
      expect(harness.controller.isTestingLatencies, isFalse);
      expect(
        harness.controller.latencyForProfile(vless.id).status,
        ServerLatencyStatus.untested,
      );
      expect(
        harness.controller.latencyForProfile(trojan.id).status,
        ServerLatencyStatus.untested,
      );

      gate.complete();
      await runFuture;

      expect(harness.controller.isTestingLatencies, isFalse);
      expect(
        harness.controller.latencyForProfile(vless.id).status,
        ServerLatencyStatus.untested,
      );
    });
  });
}

class _FakeSubscriptionFetcher extends SubscriptionFetcher {
  _FakeSubscriptionFetcher({this.onFetch});

  final Future<String> Function(String rawUrl, String? deviceId)? onFetch;
  final List<String?> capturedDeviceIds = <String?>[];

  @override
  Future<String> fetch(
    String rawUrl, {
    String? deviceId,
    SubscriptionDeviceMetadata? deviceMetadata,
  }) async {
    final result = await fetchWithUsage(
      rawUrl,
      deviceId: deviceId,
      deviceMetadata: deviceMetadata,
    );
    return result.body;
  }

  @override
  Future<SubscriptionFetchResult> fetchWithUsage(
    String rawUrl, {
    String? deviceId,
    SubscriptionDeviceMetadata? deviceMetadata,
  }) async {
    SubscriptionFetcher.validateUrl(rawUrl);
    capturedDeviceIds.add(deviceId);
    final handler = onFetch;
    if (handler == null) {
      return const SubscriptionFetchResult(body: '');
    }
    return SubscriptionFetchResult(body: await handler(rawUrl, deviceId));
  }
}

class _FakeKeyWrapper implements StorageKeyWrapper {
  @override
  Future<Uint8List> wrapKey(Uint8List rawKey) async {
    validateStorageKeyLength(rawKey);
    return Uint8List.fromList(
      rawKey.map((b) => b ^ 0x5A).toList(growable: false),
    );
  }

  @override
  Future<Uint8List> unwrapKey(Uint8List wrappedKey) async {
    validateStorageKeyLength(wrappedKey);
    return Uint8List.fromList(
      wrappedKey.map((b) => b ^ 0x5A).toList(growable: false),
    );
  }
}

class _FakeVpnRuntime implements VpnRuntime {
  final StreamController<EngineConnectionState> _controller =
      StreamController<EngineConnectionState>.broadcast();

  EngineConnectionState _state = EngineConnectionState.disconnected();
  int startCallCount = 0;
  int stopCallCount = 0;
  String? lastConfigJson;

  @override
  EngineConnectionState get currentState => _state;

  @override
  Stream<EngineConnectionState> get stateStream => _controller.stream;

  @override
  Future<void> start({
    required String profileId,
    required String configJson,
  }) async {
    startCallCount++;
    lastConfigJson = configJson;
    _emit(EngineConnectionState.connecting(profileId));
    _emit(EngineConnectionState.connected(profileId));
  }

  @override
  Future<void> stop() async {
    stopCallCount++;
    _emit(EngineConnectionState.disconnecting(_state.activeProfileId));
    _emit(EngineConnectionState.disconnected());
  }

  @override
  Future<void> dispose() async {
    await _controller.close();
  }

  void _emit(EngineConnectionState next) {
    _state = next;
    if (!_controller.isClosed) {
      _controller.add(next);
    }
  }
}
