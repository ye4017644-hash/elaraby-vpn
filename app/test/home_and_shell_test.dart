import 'dart:async';
import 'dart:typed_data';

import 'package:elaraby_app/core/app_theme_store.dart';
import 'package:elaraby_app/core/elaraby_app_controller.dart';
import 'package:elaraby_app/core/server_latency_tester.dart';
import 'package:elaraby_app/core/subscription_fetcher.dart';
import 'package:elaraby_app/l10n/app_localizations.dart';
import 'package:elaraby_app/screens/elaraby_shell.dart';
import 'package:elaraby_app/screens/home_screen.dart';
import 'package:elaraby_app/screens/settings_screen.dart';
import 'package:elaraby_app/theme/elaraby_theme.dart';
import 'package:elaraby_app/widgets/ltr_text.dart';
import 'package:elaraby_app/widgets/protocol_summary.dart';
import 'package:elaraby_app/widgets/smart_import_sheet.dart';
import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/runtime/runtime.dart';
import 'package:elaraby_engine/storage/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final fixedTime = DateTime.utc(2026, 12, 22, 12, 30);

  Profile makeProfile({
    required String id,
    required String name,
    required VpnProtocol protocol,
    required String server,
    required int port,
  }) {
    return Profile(
      id: id,
      name: name,
      protocol: protocol,
      server: server,
      port: port,
      source: ProfileSource.uri,
      createdAt: fixedTime,
      updatedAt: fixedTime,
    );
  }

  _InMemoryHomeController buildController({
    List<Profile> profiles = const <Profile>[],
    String? activeProfileId,
    EngineConnectionState? initialConnectionState,
    EngineErrorCode? initialEngineError,
    Map<String, ServerLatencyResult> initialLatencies =
        const <String, ServerLatencyResult>{},
  }) {
    final keyManager = StorageKeyManager(
      wrappedKeyStore: AtomicFileStore('in_memory_unused.key'),
      keyWrapper: _FakeKeyWrapper(),
    );
    final vaultRepository = EncryptedVaultRepository(
      vaultStore: AtomicFileStore('in_memory_unused.enc'),
      keyManager: keyManager,
    );
    final localeStore = AppLocaleStore(
      store: AtomicFileStore('in_memory_unused_locale.json'),
    );
    final themeStore = AppThemeStore(
      store: AtomicFileStore('in_memory_unused_theme.txt'),
    );
    final connectionController = ConnectionController(
      runtime: _FakeVpnRuntime(),
      configBuilder: const AndroidXrayConfigBuilder(),
    );

    final controller = _InMemoryHomeController(
      vaultRepository: vaultRepository,
      localeStore: localeStore,
      themeStore: themeStore,
      connectionController: connectionController,
      initialProfiles: profiles,
      initialActiveProfileId: activeProfileId,
      initialConnectionState:
          initialConnectionState ?? EngineConnectionState.disconnected(),
      initialEngineError: initialEngineError,
      initialLatencies: initialLatencies,
    );
    addTearDown(controller.dispose);
    return controller;
  }

  Widget wrapWidget({required Locale locale, required Widget child}) {
    return MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: ElarabyTheme.light(),
      home: child,
    );
  }

  group('HomeScreen', () {
    testWidgets(
      'renders all 5 real connection states and disables primary button during connecting and disconnecting',
      (WidgetTester tester) async {
        final profile = makeProfile(
          id: 'p1',
          name: 'NL-Reality',
          protocol: VpnProtocol.vless,
          server: 'nl.example.com',
          port: 443,
        );
        final controller = buildController(
          profiles: <Profile>[profile],
          activeProfileId: profile.id,
        );

        await tester.pumpWidget(
          wrapWidget(
            locale: const Locale('en'),
            child: HomeScreen(controller: controller),
          ),
        );

        final l10n = AppLocalizations.of(
          tester.element(find.byType(HomeScreen)),
        )!;
        final statusFinder = find.byKey(HomeScreen.statusLabelKey);
        final buttonFinder = find.byKey(HomeScreen.connectButtonKey);

        // 1. Disconnected
        expect(
          tester.widget<Text>(statusFinder).data,
          l10n.homeStatusDisconnected,
        );
        expect(tester.widget<FilledButton>(buttonFinder).onPressed, isNotNull);
        expect(find.text(l10n.homeConnect), findsOneWidget);

        // 2. Connecting (button disabled, spinner shown)
        controller.setConnectionState(
          EngineConnectionState.connecting(profile.id),
        );
        await tester.pump();
        expect(
          tester.widget<Text>(statusFinder).data,
          l10n.homeStatusConnecting,
        );
        expect(tester.widget<FilledButton>(buttonFinder).onPressed, isNull);
        expect(
          find.descendant(
            of: buttonFinder,
            matching: find.byType(CircularProgressIndicator),
          ),
          findsOneWidget,
        );

        // 3. Connected (button enabled for disconnect, no spinner)
        controller.setConnectionState(
          EngineConnectionState.connected(profile.id),
        );
        await tester.pump();
        expect(
          tester.widget<Text>(statusFinder).data,
          l10n.homeStatusConnected,
        );
        expect(tester.widget<FilledButton>(buttonFinder).onPressed, isNotNull);
        expect(find.text(l10n.homeDisconnect), findsOneWidget);

        // 4. Disconnecting (button disabled, spinner shown)
        controller.setConnectionState(
          EngineConnectionState.disconnecting(profile.id),
        );
        await tester.pump();
        expect(
          tester.widget<Text>(statusFinder).data,
          l10n.homeStatusDisconnecting,
        );
        expect(tester.widget<FilledButton>(buttonFinder).onPressed, isNull);
        expect(
          find.descendant(
            of: buttonFinder,
            matching: find.byType(CircularProgressIndicator),
          ),
          findsOneWidget,
        );

        // 5. Error (button re-enabled to retry, error banner shown)
        controller.setConnectionState(
          EngineConnectionState.error(
            EngineErrorCode.runtimeStartFailed,
            activeProfileId: profile.id,
          ),
          lastEngineError: EngineErrorCode.runtimeStartFailed,
        );
        await tester.pump();
        expect(tester.widget<Text>(statusFinder).data, l10n.homeStatusError);
        expect(tester.widget<FilledButton>(buttonFinder).onPressed, isNotNull);
        expect(find.byKey(HomeScreen.errorBannerKey), findsOneWidget);
        expect(find.text(l10n.errorRuntimeStartFailed), findsOneWidget);
      },
    );

    testWidgets('connect and disconnect taps invoke controller methods', (
      WidgetTester tester,
    ) async {
      final profile = makeProfile(
        id: 'p1',
        name: 'DE-Node',
        protocol: VpnProtocol.trojan,
        server: 'de.example.com',
        port: 443,
      );
      final controller = buildController(
        profiles: <Profile>[profile],
        activeProfileId: profile.id,
      );

      await tester.pumpWidget(
        wrapWidget(
          locale: const Locale('en'),
          child: HomeScreen(controller: controller),
        ),
      );

      final buttonFinder = find.byKey(HomeScreen.connectButtonKey);

      await tester.tap(buttonFinder);
      await tester.pump();
      expect(controller.connectCallCount, 1);
      expect(
        controller.connectionState.status,
        EngineConnectionStatus.connected,
      );

      await tester.tap(buttonFinder);
      await tester.pump();
      expect(controller.disconnectCallCount, 1);
      expect(
        controller.connectionState.status,
        EngineConnectionStatus.disconnected,
      );
    });

    testWidgets(
      'Hysteria2 connect displays localized unsupportedProtocol error and never renders stale error when connected',
      (WidgetTester tester) async {
        final hy2Profile = makeProfile(
          id: 'p_hy2',
          name: 'HY2-Node',
          protocol: VpnProtocol.hysteria2,
          server: 'hy2.example.com',
          port: 443,
        );
        final controller = buildController(
          profiles: <Profile>[hy2Profile],
          activeProfileId: hy2Profile.id,
        );

        await tester.pumpWidget(
          wrapWidget(
            locale: const Locale('en'),
            child: HomeScreen(controller: controller),
          ),
        );

        final l10n = AppLocalizations.of(
          tester.element(find.byType(HomeScreen)),
        )!;

        await tester.tap(find.byKey(HomeScreen.connectButtonKey));
        await tester.pump();

        expect(controller.connectCallCount, 1);
        final bannerFinder = find.byKey(HomeScreen.errorBannerKey);
        expect(bannerFinder, findsOneWidget);

        final bannerText = tester.widget<Text>(
          find.descendant(of: bannerFinder, matching: find.byType(Text)),
        );
        expect(bannerText.data, l10n.errorUnsupportedProtocol);
        expect(bannerText.data, isNot(contains('Exception')));
        expect(bannerText.data, isNot(contains('hy2.example.com')));

        // Even if lastEngineError remains set while connected, banner must not render.
        controller.setConnectionState(
          EngineConnectionState.connected(hy2Profile.id),
          lastEngineError: EngineErrorCode.unsupportedProtocol,
        );
        await tester.pump();

        expect(find.byKey(HomeScreen.errorBannerKey), findsNothing);
      },
    );

    testWidgets(
      'no active profile disables connect button and opens SmartImportSheet or Profiles callback',
      (WidgetTester tester) async {
        final controller = buildController();
        var openProfilesTapped = 0;

        await tester.pumpWidget(
          wrapWidget(
            locale: const Locale('en'),
            child: HomeScreen(
              controller: controller,
              onOpenProfiles: () => openProfilesTapped++,
            ),
          ),
        );

        final l10n = AppLocalizations.of(
          tester.element(find.byType(HomeScreen)),
        )!;

        expect(find.byKey(HomeScreen.noProfileCardKey), findsOneWidget);
        expect(find.byKey(HomeScreen.serversSectionKey), findsNothing);
        expect(find.text(l10n.homeNoProfileSelected), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(find.byKey(HomeScreen.connectButtonKey))
              .onPressed,
          isNull,
        );

        final openProfilesFinder = find.byKey(HomeScreen.openProfilesButtonKey);
        await tester.ensureVisible(openProfilesFinder);
        await tester.pump();
        await tester.tap(openProfilesFinder);
        await tester.pump();
        expect(openProfilesTapped, 1);

        final importFinder = find.byKey(HomeScreen.importButtonKey);
        await tester.ensureVisible(importFinder);
        await tester.pump();
        await tester.tap(importFinder);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(SmartImportSheet), findsOneWidget);
      },
    );

    testWidgets(
      'Arabic RTL renders active profile protocol summary and host:port strictly LTR',
      (WidgetTester tester) async {
        final profile = makeProfile(
          id: 'p_rtl',
          name: 'خادم سريع',
          protocol: VpnProtocol.vless,
          server: 'rtl.example.com',
          port: 443,
        );
        final controller = buildController(
          profiles: <Profile>[profile],
          activeProfileId: profile.id,
        );

        await tester.pumpWidget(
          wrapWidget(
            locale: const Locale('ar'),
            child: HomeScreen(controller: controller),
          ),
        );

        expect(
          Directionality.of(tester.element(find.byType(HomeScreen))),
          TextDirection.rtl,
        );

        final activeCardFinder = find.byKey(HomeScreen.activeProfileCardKey);
        expect(
          find.descendant(
            of: activeCardFinder,
            matching: find.text('خادم سريع'),
          ),
          findsOneWidget,
        );

        final protoFinder = find.descendant(
          of: activeCardFinder,
          matching: find.byType(ProtocolSummaryBadge),
        );
        expect(protoFinder, findsOneWidget);

        final protoLtrText = find.descendant(
          of: protoFinder,
          matching: find.byType(LtrText),
        );
        expect(protoLtrText, findsOneWidget);

        final protoTextFinder = find.descendant(
          of: protoLtrText,
          matching: find.byType(Text),
        );
        expect(protoTextFinder, findsOneWidget);
        expect(
          Directionality.of(tester.element(protoTextFinder)),
          TextDirection.ltr,
        );
        expect(
          tester.widget<Text>(protoTextFinder).textDirection,
          TextDirection.ltr,
        );

        final hostFinder = find.descendant(
          of: activeCardFinder,
          matching: find.text('rtl.example.com:443'),
        );
        expect(hostFinder, findsOneWidget);
        expect(
          find.ancestor(of: hostFinder, matching: find.byType(LtrText)),
          findsOneWidget,
        );
        expect(
          Directionality.of(tester.element(hostFinder)),
          TextDirection.ltr,
        );
        expect(
          tester.widget<Text>(hostFinder).textDirection,
          TextDirection.ltr,
        );
      },
    );

    testWidgets(
      'quick servers list switches active profile on tap and toggles Test all / Stop with LTR latency badges',
      (WidgetTester tester) async {
        final p1 = makeProfile(
          id: 'p1',
          name: 'NL-Reality',
          protocol: VpnProtocol.vless,
          server: 'nl.example.com',
          port: 443,
        );
        final p2 = makeProfile(
          id: 'p2',
          name: 'DE-Trojan',
          protocol: VpnProtocol.trojan,
          server: 'de.example.com',
          port: 443,
        );
        final p3 = makeProfile(
          id: 'p3',
          name: 'HY2-Node',
          protocol: VpnProtocol.hysteria2,
          server: 'hy2.example.com',
          port: 443,
        );

        final controller = buildController(
          profiles: <Profile>[p1, p2, p3],
          activeProfileId: p1.id,
          initialLatencies: <String, ServerLatencyResult>{
            p1.id: const ServerLatencyResult.reachable(64),
            p2.id: const ServerLatencyResult.unreachable(),
            p3.id: const ServerLatencyResult.notApplicable(),
          },
        );

        await tester.pumpWidget(
          wrapWidget(
            locale: const Locale('ar'),
            child: HomeScreen(controller: controller),
          ),
        );

        final l10n = AppLocalizations.of(
          tester.element(find.byType(HomeScreen)),
        )!;

        expect(find.byKey(HomeScreen.serversSectionKey), findsOneWidget);

        // Verify latency badges render accurately and strictly LTR under Arabic RTL.
        final p1LatencyFinder = find.descendant(
          of: find.byKey(HomeScreen.quickServerLatencyKey(p1.id)),
          matching: find.text('64 ms'),
        );
        expect(p1LatencyFinder, findsOneWidget);
        expect(
          Directionality.of(tester.element(p1LatencyFinder)),
          TextDirection.ltr,
        );

        expect(
          find.descendant(
            of: find.byKey(HomeScreen.quickServerLatencyKey(p2.id)),
            matching: find.text('--'),
          ),
          findsOneWidget,
        );

        expect(
          find.descendant(
            of: find.byKey(HomeScreen.quickServerLatencyKey(p3.id)),
            matching: find.text('N/A'),
          ),
          findsOneWidget,
        );

        // Quick switch to p2 by tapping its row.
        final p2RowFinder = find.byKey(HomeScreen.quickServerRowKey(p2.id));
        await tester.ensureVisible(p2RowFinder);
        await tester.pump();
        await tester.tap(p2RowFinder);
        await tester.pump();

        expect(controller.activeProfileId, p2.id);
        expect(
          find.descendant(
            of: find.byKey(HomeScreen.activeProfileCardKey),
            matching: find.text('DE-Trojan'),
          ),
          findsOneWidget,
        );

        // Tap Test all -> switches button to Stop; tap again -> cancels.
        final testAllButtonFinder = find.byKey(
          HomeScreen.testAllLatenciesButtonKey,
        );
        expect(find.text(l10n.homeTestAllButton), findsOneWidget);

        await tester.ensureVisible(testAllButtonFinder);
        await tester.pump();
        await tester.tap(testAllButtonFinder);
        await tester.pump();

        expect(controller.testAllCallCount, 1);
        expect(controller.isTestingLatencies, isTrue);
        expect(find.text(l10n.homeStopTestButton), findsOneWidget);

        await tester.tap(testAllButtonFinder);
        await tester.pump();

        expect(controller.cancelTestCallCount, 1);
        expect(controller.isTestingLatencies, isFalse);
        expect(find.text(l10n.homeTestAllButton), findsOneWidget);
      },
    );
  });

  group('ElarabyShell', () {
    testWidgets(
      'switches between Home, Profiles, and Settings tabs and tapping active profile card jumps to Profiles',
      (WidgetTester tester) async {
        final profile = makeProfile(
          id: 'p1',
          name: 'NL-Reality',
          protocol: VpnProtocol.vless,
          server: 'nl.example.com',
          port: 443,
        );
        final controller = buildController(
          profiles: <Profile>[profile],
          activeProfileId: profile.id,
        );

        await tester.pumpWidget(
          wrapWidget(
            locale: const Locale('en'),
            child: ElarabyShell(controller: controller),
          ),
        );

        NavigationBar navBar() => tester.widget<NavigationBar>(
          find.byKey(ElarabyShell.navigationBarKey),
        );
        IndexedStack stack() =>
            tester.widget<IndexedStack>(find.byType(IndexedStack));

        expect(navBar().selectedIndex, ElarabyShell.homeTabIndex);
        expect(stack().index, ElarabyShell.homeTabIndex);
        expect(find.byType(SettingsScreen), findsNothing);

        // Tapping active profile card on Home switches to Profiles tab.
        final activeCardFinder = find.byKey(HomeScreen.activeProfileCardKey);
        await tester.ensureVisible(activeCardFinder);
        await tester.pump();
        await tester.tap(activeCardFinder);
        await tester.pump();

        expect(navBar().selectedIndex, ElarabyShell.profilesTabIndex);
        expect(stack().index, ElarabyShell.profilesTabIndex);

        // Switch to Settings tab.
        await tester.tap(find.byKey(ElarabyShell.settingsNavDestinationKey));
        await tester.pump();
        expect(navBar().selectedIndex, ElarabyShell.settingsTabIndex);
        expect(stack().index, ElarabyShell.settingsTabIndex);
        expect(find.byType(SettingsScreen), findsOneWidget);
        expect(find.byKey(SettingsScreen.deviceIdSwitchKey), findsOneWidget);

        // Switch back to Home tab.
        await tester.tap(find.byKey(ElarabyShell.homeNavDestinationKey));
        await tester.pump();
        expect(navBar().selectedIndex, ElarabyShell.homeTabIndex);
        expect(stack().index, ElarabyShell.homeTabIndex);
      },
    );
  });
}

class _InMemoryHomeController extends ElarabyAppController {
  _InMemoryHomeController({
    required super.vaultRepository,
    required super.localeStore,
    required super.themeStore,
    required super.connectionController,
    List<Profile> initialProfiles = const <Profile>[],
    String? initialActiveProfileId,
    required EngineConnectionState initialConnectionState,
    EngineErrorCode? initialEngineError,
    Map<String, ServerLatencyResult> initialLatencies =
        const <String, ServerLatencyResult>{},
  }) : _profiles = List<Profile>.of(initialProfiles),
       _activeProfileId = initialActiveProfileId,
       _state = initialConnectionState,
       _engineError = initialEngineError,
       _latencies = Map<String, ServerLatencyResult>.of(initialLatencies);

  final List<Profile> _profiles;
  final Map<String, ServerLatencyResult> _latencies;
  String? _activeProfileId;
  EngineConnectionState _state;
  EngineErrorCode? _engineError;
  SubscriptionFetchErrorCode? _fetchError;
  bool _isTestingLatencies = false;

  int connectCallCount = 0;
  int disconnectCallCount = 0;
  int testAllCallCount = 0;
  int cancelTestCallCount = 0;

  @override
  List<Profile> get profiles => List<Profile>.unmodifiable(_profiles);

  @override
  List<Subscription> get subscriptions => const <Subscription>[];

  @override
  String? get activeProfileId => _activeProfileId;

  @override
  Profile? get activeProfile {
    final id = _activeProfileId;
    if (id == null) return null;
    for (final profile in _profiles) {
      if (profile.id == id) return profile;
    }
    return null;
  }

  @override
  List<Profile> get manualProfiles => List<Profile>.unmodifiable(_profiles);

  @override
  EngineConnectionState get connectionState => _state;

  @override
  EngineErrorCode? get lastEngineError => _engineError;

  @override
  SubscriptionFetchErrorCode? get lastFetchError => _fetchError;

  @override
  bool get isTestingLatencies => _isTestingLatencies;

  @override
  ServerLatencyResult latencyForProfile(String profileId) {
    return _latencies[profileId] ?? const ServerLatencyResult.untested();
  }

  void setConnectionState(
    EngineConnectionState nextState, {
    EngineErrorCode? lastEngineError,
    SubscriptionFetchErrorCode? lastFetchError,
  }) {
    _state = nextState;
    _engineError = lastEngineError;
    _fetchError = lastFetchError;
    notifyListeners();
  }

  @override
  Future<void> selectActiveProfile(String? profileId) async {
    _activeProfileId = profileId;
    notifyListeners();
  }

  @override
  Future<void> testAllProfileLatencies() async {
    testAllCallCount++;
    _isTestingLatencies = true;
    notifyListeners();
  }

  @override
  void cancelLatencyTests() {
    cancelTestCallCount++;
    _isTestingLatencies = false;
    notifyListeners();
  }

  @override
  Future<void> connect() async {
    final profile = activeProfile;
    if (profile == null) return;
    connectCallCount++;

    if (profile.protocol == VpnProtocol.hysteria2) {
      _engineError = EngineErrorCode.unsupportedProtocol;
      _fetchError = null;
      _state = EngineConnectionState.error(
        EngineErrorCode.unsupportedProtocol,
        activeProfileId: profile.id,
      );
      notifyListeners();
      return;
    }

    _engineError = null;
    _fetchError = null;
    _state = EngineConnectionState.connected(profile.id);
    notifyListeners();
  }

  @override
  Future<void> disconnect() async {
    disconnectCallCount++;
    _engineError = null;
    _fetchError = null;
    _state = EngineConnectionState.disconnected();
    notifyListeners();
  }

  @override
  void clearErrors() {
    _engineError = null;
    _fetchError = null;
    notifyListeners();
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

  @override
  EngineConnectionState get currentState => _state;

  @override
  Stream<EngineConnectionState> get stateStream => _controller.stream;

  @override
  Future<void> start({
    required String profileId,
    required String configJson,
  }) async {
    _emit(EngineConnectionState.connecting(profileId));
    _emit(EngineConnectionState.connected(profileId));
  }

  @override
  Future<void> stop() async {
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