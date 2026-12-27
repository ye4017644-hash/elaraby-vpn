import 'dart:async';
import 'dart:typed_data';

import 'package:elaraby_app/core/app_theme_store.dart';
import 'package:elaraby_app/core/elaraby_app_controller.dart';
import 'package:elaraby_app/core/subscription_fetcher.dart';
import 'package:elaraby_app/l10n/app_localizations.dart';
import 'package:elaraby_app/screens/profiles_screen.dart';
import 'package:elaraby_app/theme/elaraby_theme.dart';
import 'package:elaraby_app/widgets/ltr_text.dart';
import 'package:elaraby_app/widgets/smart_import_sheet.dart';
import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/runtime/runtime.dart';
import 'package:elaraby_engine/storage/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final fixedTime = DateTime.utc(2026, 12, 22, 12, 30);

  String formatExpectedLocal(DateTime dateTime) {
    final local = dateTime.toLocal();
    final year = local.year.toString().padLeft(4, '0');
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$year-$month-$day $hour:$minute';
  }

  Profile makeProfile({
    required String id,
    required String name,
    required VpnProtocol protocol,
    required String server,
    required int port,
    TransportType transport = TransportType.tcp,
    SecurityType security = SecurityType.none,
    String? subscriptionId,
  }) {
    return Profile(
      id: id,
      name: name,
      protocol: protocol,
      server: server,
      port: port,
      transport: transport,
      security: security,
      source: subscriptionId == null
          ? ProfileSource.uri
          : ProfileSource.subscription,
      subscriptionId: subscriptionId,
      createdAt: fixedTime,
      updatedAt: fixedTime,
    );
  }

  Subscription makeSubscription({
    required String id,
    required String name,
    required String url,
    required List<String> profileIds,
    DateTime? lastUpdatedAt,
  }) {
    return Subscription(
      id: id,
      name: name,
      url: url,
      profileIds: profileIds,
      createdAt: fixedTime,
      lastUpdatedAt: lastUpdatedAt,
    );
  }

  _InMemoryProfilesController buildController({
    List<Profile> profiles = const <Profile>[],
    List<Subscription> subscriptions = const <Subscription>[],
    String? activeProfileId,
    Future<SubscriptionImportResult> Function(String subscriptionId)? onRefresh,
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

    final controller = _InMemoryProfilesController(
      vaultRepository: vaultRepository,
      localeStore: localeStore,
      themeStore: themeStore,
      connectionController: connectionController,
      initialProfiles: profiles,
      initialSubscriptions: subscriptions,
      initialActiveProfileId: activeProfileId,
      onRefresh: onRefresh,
    );
    addTearDown(controller.dispose);
    return controller;
  }

  Widget wrapScreen({required Locale locale, required Widget child}) {
    return MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: ElarabyTheme.light(),
      home: child,
    );
  }

  group('ProfilesScreen', () {
    testWidgets(
      'empty state renders localized CTA and opens SmartImportSheet',
      (WidgetTester tester) async {
        final controller = buildController();

        await tester.pumpWidget(
          wrapScreen(
            locale: const Locale('en'),
            child: ProfilesScreen(controller: controller),
          ),
        );

        final l10n = AppLocalizations.of(
          tester.element(find.byType(ProfilesScreen)),
        )!;

        expect(find.byKey(ProfilesScreen.emptyStateKey), findsOneWidget);
        expect(find.text(l10n.profilesEmptyTitle), findsOneWidget);
        expect(find.text(l10n.profilesEmptySubtitle), findsOneWidget);

        await tester.tap(find.byKey(ProfilesScreen.emptyImportButtonKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(SmartImportSheet), findsOneWidget);
      },
    );

    testWidgets(
      'AppBar import button opens SmartImportSheet when profiles exist',
      (WidgetTester tester) async {
        final manual = makeProfile(
          id: 'p_manual_1',
          name: 'Manual Node',
          protocol: VpnProtocol.vless,
          server: 'manual.example.com',
          port: 443,
        );
        final controller = buildController(
          profiles: <Profile>[manual],
          activeProfileId: manual.id,
        );

        await tester.pumpWidget(
          wrapScreen(
            locale: const Locale('en'),
            child: ProfilesScreen(controller: controller),
          ),
        );

        await tester.tap(find.byKey(ProfilesScreen.importAppBarButtonKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(SmartImportSheet), findsOneWidget);
      },
    );

    testWidgets(
      'Arabic RTL groups subscriptions and manual profiles with protocol summary and host:port strictly LTR',
      (WidgetTester tester) async {
        final subProfile1 = makeProfile(
          id: 'p_sub_1',
          name: 'NL-Reality',
          protocol: VpnProtocol.vless,
          server: 'nl.example.com',
          port: 443,
          transport: TransportType.tcp,
          security: SecurityType.reality,
          subscriptionId: 'sub_1',
        );
        final subProfile2 = makeProfile(
          id: 'p_sub_2',
          name: 'DE-Trojan',
          protocol: VpnProtocol.trojan,
          server: 'de.example.com',
          port: 8443,
          transport: TransportType.tcp,
          security: SecurityType.tls,
          subscriptionId: 'sub_1',
        );
        final manualProfile = makeProfile(
          id: 'p_manual_1',
          name: 'Direct SS',
          protocol: VpnProtocol.shadowsocks,
          server: 'ss.example.com',
          port: 1080,
        );
        final sub = makeSubscription(
          id: 'sub_1',
          name: 'Work Feed',
          url: 'https://sub.example.com/feed',
          profileIds: <String>[subProfile1.id, subProfile2.id],
          lastUpdatedAt: fixedTime,
        );

        final controller = buildController(
          profiles: <Profile>[subProfile1, subProfile2, manualProfile],
          subscriptions: <Subscription>[sub],
          activeProfileId: subProfile1.id,
        );

        await tester.pumpWidget(
          wrapScreen(
            locale: const Locale('ar'),
            child: ProfilesScreen(controller: controller),
          ),
        );

        final screenElement = tester.element(find.byType(ProfilesScreen));
        expect(Directionality.of(screenElement), TextDirection.rtl);

        final l10n = AppLocalizations.of(screenElement)!;
        final expectedTime = formatExpectedLocal(fixedTime);

        expect(find.text(l10n.profilesSectionSubscriptions), findsOneWidget);
        expect(find.text(l10n.profilesSectionManual), findsOneWidget);
        expect(find.text('Work Feed'), findsOneWidget);
        expect(find.text(l10n.profilesCountLabel(2)), findsOneWidget);
        expect(
          find.text(l10n.profilesLastUpdated('\u2066$expectedTime\u2069')),
          findsOneWidget,
        );

        expect(
          find.byKey(ProfilesScreen.profileActiveBadgeKey(subProfile1.id)),
          findsOneWidget,
        );
        expect(
          find.byKey(ProfilesScreen.profileActiveBadgeKey(manualProfile.id)),
          findsNothing,
        );

        // Verify technical protocol summary badge and host:port are strictly LTR via LtrText.
        final hostFinder = find.text('nl.example.com:443');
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

        final protoFinder = find.text('VLESS \u00B7 TCP \u00B7 REALITY');
        expect(protoFinder, findsOneWidget);
        expect(
          find.ancestor(of: protoFinder, matching: find.byType(LtrText)),
          findsOneWidget,
        );
        expect(
          Directionality.of(tester.element(protoFinder)),
          TextDirection.ltr,
        );

        final ssProtoFinder = find.text('SHADOWSOCKS \u00B7 TCP');
        expect(ssProtoFinder, findsOneWidget);
        expect(
          find.ancestor(of: ssProtoFinder, matching: find.byType(LtrText)),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'tapping a profile selects it as active and updates active badge',
      (WidgetTester tester) async {
        final p1 = makeProfile(
          id: 'p1',
          name: 'Node One',
          protocol: VpnProtocol.vless,
          server: 'one.example.com',
          port: 443,
        );
        final p2 = makeProfile(
          id: 'p2',
          name: 'Node Two',
          protocol: VpnProtocol.trojan,
          server: 'two.example.com',
          port: 443,
        );

        final controller = buildController(
          profiles: <Profile>[p1, p2],
          activeProfileId: p1.id,
        );

        await tester.pumpWidget(
          wrapScreen(
            locale: const Locale('en'),
            child: ProfilesScreen(controller: controller),
          ),
        );

        expect(
          find.byKey(ProfilesScreen.profileActiveBadgeKey(p1.id)),
          findsOneWidget,
        );
        expect(
          find.byKey(ProfilesScreen.profileActiveBadgeKey(p2.id)),
          findsNothing,
        );

        await tester.tap(find.byKey(ProfilesScreen.profileRowKey(p2.id)));
        await tester.pump();

        expect(controller.activeProfileId, p2.id);
        expect(
          find.byKey(ProfilesScreen.profileActiveBadgeKey(p2.id)),
          findsOneWidget,
        );
        expect(
          find.byKey(ProfilesScreen.profileActiveBadgeKey(p1.id)),
          findsNothing,
        );
      },
    );

    testWidgets(
      'single profile delete asks for confirmation and respects cancel vs confirm',
      (WidgetTester tester) async {
        final p1 = makeProfile(
          id: 'p1',
          name: 'Solo Node',
          protocol: VpnProtocol.vless,
          server: 'solo.example.com',
          port: 443,
        );
        final controller = buildController(
          profiles: <Profile>[p1],
          activeProfileId: p1.id,
        );

        await tester.pumpWidget(
          wrapScreen(
            locale: const Locale('en'),
            child: ProfilesScreen(controller: controller),
          ),
        );

        final l10n = AppLocalizations.of(
          tester.element(find.byType(ProfilesScreen)),
        )!;

        // Open dialog and cancel -> profile remains.
        await tester.tap(
          find.byKey(ProfilesScreen.profileDeleteButtonKey(p1.id)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text(l10n.profilesDeleteProfileTitle), findsOneWidget);
        expect(
          find.text(l10n.profilesDeleteProfileMessage('Solo Node')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(ProfilesScreen.cancelDeleteButtonKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(controller.profiles, hasLength(1));

        // Open dialog and confirm -> profile deleted, empty state shown.
        await tester.tap(
          find.byKey(ProfilesScreen.profileDeleteButtonKey(p1.id)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        await tester.tap(find.byKey(ProfilesScreen.confirmDeleteButtonKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(controller.profiles, isEmpty);
        expect(find.byKey(ProfilesScreen.emptyStateKey), findsOneWidget);
      },
    );

    testWidgets(
      'subscription delete warns with exact profile count and cascade-deletes only its profiles',
      (WidgetTester tester) async {
        final subProfile1 = makeProfile(
          id: 'p_sub_1',
          name: 'Sub Node 1',
          protocol: VpnProtocol.vless,
          server: 'sub1.example.com',
          port: 443,
          subscriptionId: 'sub_1',
        );
        final subProfile2 = makeProfile(
          id: 'p_sub_2',
          name: 'Sub Node 2',
          protocol: VpnProtocol.trojan,
          server: 'sub2.example.com',
          port: 443,
          subscriptionId: 'sub_1',
        );
        final manualProfile = makeProfile(
          id: 'p_manual_1',
          name: 'Keep Me',
          protocol: VpnProtocol.vless,
          server: 'keep.example.com',
          port: 443,
        );
        final sub = makeSubscription(
          id: 'sub_1',
          name: 'Primary Sub',
          url: 'https://sub.example.com/list',
          profileIds: <String>[subProfile1.id, subProfile2.id],
          lastUpdatedAt: fixedTime,
        );

        final controller = buildController(
          profiles: <Profile>[subProfile1, subProfile2, manualProfile],
          subscriptions: <Subscription>[sub],
          activeProfileId: subProfile1.id,
        );

        await tester.pumpWidget(
          wrapScreen(
            locale: const Locale('en'),
            child: ProfilesScreen(controller: controller),
          ),
        );

        final l10n = AppLocalizations.of(
          tester.element(find.byType(ProfilesScreen)),
        )!;

        await tester.tap(
          find.byKey(ProfilesScreen.subscriptionDeleteButtonKey(sub.id)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.text(l10n.profilesDeleteSubscriptionTitle), findsOneWidget);
        expect(
          find.text(l10n.profilesDeleteSubscriptionMessage('Primary Sub', 2)),
          findsOneWidget,
        );

        await tester.tap(find.byKey(ProfilesScreen.confirmDeleteButtonKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(controller.subscriptions, isEmpty);
        expect(controller.profiles.map((p) => p.id), <String>[
          manualProfile.id,
        ]);
        expect(find.text('Primary Sub'), findsNothing);
        expect(find.text('Keep Me'), findsOneWidget);
      },
    );

    testWidgets(
      'in-flight subscription refresh disables delete buttons and failed refresh shows localized error with zero URL leakage',
      (WidgetTester tester) async {
        final subProfile = makeProfile(
          id: 'p_sub_1',
          name: 'Sub Node',
          protocol: VpnProtocol.vless,
          server: 'node.example.com',
          port: 443,
          subscriptionId: 'sub_1',
        );
        final sub = makeSubscription(
          id: 'sub_1',
          name: 'Private Sub',
          url: 'https://secret-sub-host.example.com/private-token',
          profileIds: <String>[subProfile.id],
        );

        final refreshCompleter = Completer<SubscriptionImportResult>();
        final controller = buildController(
          profiles: <Profile>[subProfile],
          subscriptions: <Subscription>[sub],
          activeProfileId: subProfile.id,
          onRefresh: (String id) => refreshCompleter.future,
        );

        await tester.pumpWidget(
          wrapScreen(
            locale: const Locale('ru'),
            child: ProfilesScreen(controller: controller),
          ),
        );

        final l10n = AppLocalizations.of(
          tester.element(find.byType(ProfilesScreen)),
        )!;

        // Start refresh and verify both refresh & delete buttons are disabled while in flight.
        await tester.tap(
          find.byKey(ProfilesScreen.subscriptionRefreshButtonKey(sub.id)),
        );
        await tester.pump();

        expect(find.text(l10n.profilesRefreshing), findsOneWidget);
        expect(
          tester
              .widget<IconButton>(
                find.byKey(ProfilesScreen.subscriptionRefreshButtonKey(sub.id)),
              )
              .onPressed,
          isNull,
        );
        expect(
          tester
              .widget<IconButton>(
                find.byKey(ProfilesScreen.subscriptionDeleteButtonKey(sub.id)),
              )
              .onPressed,
          isNull,
        );
        expect(
          tester
              .widget<IconButton>(
                find.byKey(
                  ProfilesScreen.profileDeleteButtonKey(subProfile.id),
                ),
              )
              .onPressed,
          isNull,
        );

        // Complete refresh with typed fetch error.
        refreshCompleter.completeError(
          const SubscriptionFetchException(
            SubscriptionFetchErrorCode.fetchFailed,
          ),
        );
        await tester.pump();
        await tester.pump();

        final errorBannerFinder = find.byKey(ProfilesScreen.errorBannerKey);
        expect(errorBannerFinder, findsOneWidget);

        final errorTextWidget = tester.widget<Text>(
          find.descendant(of: errorBannerFinder, matching: find.byType(Text)),
        );
        expect(errorTextWidget.data, l10n.errorSubscriptionFetchFailed);
        expect(errorTextWidget.data, isNot(contains('secret-sub-host')));
        expect(errorTextWidget.data, isNot(contains('private-token')));

        // Buttons re-enable after refresh settles.
        expect(
          tester
              .widget<IconButton>(
                find.byKey(ProfilesScreen.subscriptionDeleteButtonKey(sub.id)),
              )
              .onPressed,
          isNotNull,
        );
      },
    );
  });
}

class _InMemoryProfilesController extends ElarabyAppController {
  _InMemoryProfilesController({
    required super.vaultRepository,
    required super.localeStore,
    required super.themeStore,
    required super.connectionController,
    List<Profile> initialProfiles = const <Profile>[],
    List<Subscription> initialSubscriptions = const <Subscription>[],
    String? initialActiveProfileId,
    Future<SubscriptionImportResult> Function(String subscriptionId)? onRefresh,
  }) : _profiles = List<Profile>.of(initialProfiles),
       _subscriptions = List<Subscription>.of(initialSubscriptions),
       _activeProfileId = initialActiveProfileId,
       _onRefresh = onRefresh;

  final List<Profile> _profiles;
  final List<Subscription> _subscriptions;
  String? _activeProfileId;
  final Future<SubscriptionImportResult> Function(String subscriptionId)?
  _onRefresh;

  @override
  List<Profile> get profiles => List<Profile>.unmodifiable(_profiles);

  @override
  List<Subscription> get subscriptions =>
      List<Subscription>.unmodifiable(_subscriptions);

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
  List<Profile> get manualProfiles {
    return List<Profile>.unmodifiable(
      _profiles.where((p) => p.subscriptionId == null),
    );
  }

  @override
  List<Profile> profilesForSubscription(String subscriptionId) {
    return List<Profile>.unmodifiable(
      _profiles.where((p) => p.subscriptionId == subscriptionId),
    );
  }

  @override
  int countProfilesForSubscription(String subscriptionId) {
    return _profiles.where((p) => p.subscriptionId == subscriptionId).length;
  }

  @override
  Future<void> selectActiveProfile(String? profileId) async {
    _activeProfileId = profileId;
    notifyListeners();
  }

  @override
  Future<void> deleteProfile(String profileId) async {
    _profiles.removeWhere((p) => p.id == profileId);
    if (_activeProfileId == profileId) {
      _activeProfileId = null;
    }
    notifyListeners();
  }

  @override
  Future<void> deleteSubscription(String subscriptionId) async {
    _subscriptions.removeWhere((s) => s.id == subscriptionId);
    final active = activeProfile;
    if (active != null && active.subscriptionId == subscriptionId) {
      _activeProfileId = null;
    }
    _profiles.removeWhere((p) => p.subscriptionId == subscriptionId);
    notifyListeners();
  }

  @override
  Future<SubscriptionImportResult> refreshSubscription(
    String subscriptionId,
  ) async {
    final handler = _onRefresh;
    if (handler != null) {
      return handler(subscriptionId);
    }
    final sub = _subscriptions.firstWhere((s) => s.id == subscriptionId);
    final count = countProfilesForSubscription(subscriptionId);
    return SubscriptionImportResult(
      subscription: sub,
      importedCount: count,
      skippedDuplicates: 0,
      hasHysteria2Profiles: false,
    );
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
