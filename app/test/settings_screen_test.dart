import 'dart:async';
import 'dart:typed_data';

import 'package:elaraby_app/core/app_info.dart';
import 'package:elaraby_app/core/app_theme_store.dart';
import 'package:elaraby_app/core/elaraby_app_controller.dart';
import 'package:elaraby_app/l10n/app_localizations.dart';
import 'package:elaraby_app/l10n/error_code_l10n.dart';
import 'package:elaraby_app/main.dart';
import 'package:elaraby_app/screens/settings_screen.dart';
import 'package:elaraby_app/theme/elaraby_theme.dart';
import 'package:elaraby_app/widgets/ltr_text.dart';
import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/runtime/runtime.dart';
import 'package:elaraby_engine/storage/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  _InMemorySettingsController buildController({
    Locale? initialLocale = const Locale('en'),
    ThemeMode initialThemeMode = ThemeMode.dark,
    bool deviceIdAvailable = true,
    bool initialSendDeviceId = false,
    bool isBusy = false,
    EngineException? throwOnLocale,
    EngineException? throwOnTheme,
    EngineException? throwOnToggle,
    EngineException? throwOnReset,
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

    final controller = _InMemorySettingsController(
      vaultRepository: vaultRepository,
      localeStore: localeStore,
      themeStore: themeStore,
      connectionController: connectionController,
      initialLocale: initialLocale,
      initialThemeMode: initialThemeMode,
      deviceIdAvailable: deviceIdAvailable,
      initialSendDeviceId: initialSendDeviceId,
      busy: isBusy,
      throwOnLocale: throwOnLocale,
      throwOnTheme: throwOnTheme,
      throwOnToggle: throwOnToggle,
      throwOnReset: throwOnReset,
    );
    addTearDown(controller.dispose);
    return controller;
  }

  Widget wrapScreen({
    required _InMemorySettingsController controller,
    Key? appKey,
  }) {
    return ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, _) {
        return MaterialApp(
          key: appKey,
          locale: controller.locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: ElarabyTheme.light(),
          darkTheme: ElarabyTheme.dark(),
          themeMode: controller.themeMode,
          home: SettingsScreen(controller: controller),
        );
      },
    );
  }

  Future<void> scrollTo(
    WidgetTester tester,
    Finder finder, {
    double delta = 250,
  }) async {
    await tester.scrollUntilVisible(
      finder,
      delta,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  group('SettingsScreen', () {
    testWidgets(
      'switches language across en/ar/ru with live RTL/LTR directionality and switches dark/light/system theme',
      (WidgetTester tester) async {
        final controller = buildController(
          initialLocale: const Locale('en'),
          initialThemeMode: ThemeMode.dark,
        );

        await tester.pumpWidget(wrapScreen(controller: controller));

        expect(
          Directionality.of(tester.element(find.byType(SettingsScreen))),
          TextDirection.ltr,
        );
        expect(
          Theme.of(tester.element(find.byType(SettingsScreen))).brightness,
          Brightness.dark,
        );

        // Switch language to Arabic -> immediate RTL.
        await tester.tap(find.text('العربية'));
        await tester.pumpAndSettle();

        expect(controller.localeCalls, <Locale>[const Locale('ar')]);
        expect(controller.locale, const Locale('ar'));
        expect(
          Directionality.of(tester.element(find.byType(SettingsScreen))),
          TextDirection.rtl,
        );

        final arL10n = AppLocalizations.of(
          tester.element(find.byType(SettingsScreen)),
        )!;
        expect(find.text(arL10n.settingsTitle), findsOneWidget);

        // Switch language to Russian -> back to LTR.
        await tester.tap(find.text('Русский'));
        await tester.pumpAndSettle();

        expect(controller.locale, const Locale('ru'));
        expect(
          Directionality.of(tester.element(find.byType(SettingsScreen))),
          TextDirection.ltr,
        );

        final ruL10n = AppLocalizations.of(
          tester.element(find.byType(SettingsScreen)),
        )!;

        // Switch appearance to Light, then System.
        await tester.tap(find.text(ruL10n.settingsThemeLight));
        await tester.pumpAndSettle();
        expect(controller.themeMode, ThemeMode.light);
        expect(
          Theme.of(tester.element(find.byType(SettingsScreen))).brightness,
          Brightness.light,
        );

        await tester.tap(find.text(ruL10n.settingsThemeSystem));
        await tester.pumpAndSettle();
        expect(controller.themeMode, ThemeMode.system);
        expect(controller.themeCalls, <ThemeMode>[
          ThemeMode.light,
          ThemeMode.system,
        ]);
      },
    );

    testWidgets(
      'device ID section starts disabled by default, toggles opt-in consent, and warns before reset',
      (WidgetTester tester) async {
        final controller = buildController(initialLocale: const Locale('en'));

        await tester.pumpWidget(wrapScreen(controller: controller));

        final l10n = AppLocalizations.of(
          tester.element(find.byType(SettingsScreen)),
        )!;

        final switchFinder = find.byKey(SettingsScreen.deviceIdSwitchKey);
        await scrollTo(tester, switchFinder);
        expect(tester.widget<SwitchListTile>(switchFinder).value, isFalse);

        await tester.tap(switchFinder);
        await tester.pumpAndSettle();
        expect(controller.toggleCalls, <bool>[true]);
        expect(controller.sendDeviceIdWithSubscriptions, isTrue);
        expect(tester.widget<SwitchListTile>(switchFinder).value, isTrue);

        final resetButtonFinder = find.byKey(
          SettingsScreen.resetDeviceIdButtonKey,
        );
        await scrollTo(tester, resetButtonFinder);

        // Cancel reset dialog -> must not call resetDeviceId.
        await tester.tap(resetButtonFinder);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.text(l10n.settingsDeviceIdResetTitle), findsOneWidget);
        expect(find.text(l10n.settingsDeviceIdResetMessage), findsOneWidget);

        await tester.tap(find.byKey(SettingsScreen.resetCancelButtonKey));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(controller.resetCallCount, 0);

        // Confirm reset dialog -> resets device ID and shows localized confirmation SnackBar.
        await tester.tap(resetButtonFinder);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(SettingsScreen.resetConfirmButtonKey));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        expect(controller.resetCallCount, 1);
        expect(controller.sendDeviceIdWithSubscriptions, isTrue);
        expect(find.text(l10n.settingsDeviceIdResetSuccess), findsOneWidget);
      },
    );

    testWidgets(
      'renders Privacy, Open-source licenses (opening LicensePage with libXray & Xray-core), and About with strictly LTR version in Arabic RTL',
      (WidgetTester tester) async {
        registerThirdPartyLicenses();
        final controller = buildController(initialLocale: const Locale('ar'));

        await tester.pumpWidget(wrapScreen(controller: controller));

        final l10n = AppLocalizations.of(
          tester.element(find.byType(SettingsScreen)),
        )!;

        // Privacy section.
        final privacySummaryFinder = find.text(l10n.settingsPrivacySummary);
        await scrollTo(tester, privacySummaryFinder);
        expect(find.text(l10n.settingsPrivacyTitle), findsOneWidget);
        expect(privacySummaryFinder, findsOneWidget);
        expect(find.text(l10n.settingsPrivacyDetails), findsOneWidget);

        // About section with strictly LTR version badge in Arabic RTL.
        final versionFinder = find.byKey(SettingsScreen.aboutVersionKey);
        await scrollTo(tester, versionFinder);
        expect(find.text(l10n.settingsAboutTitle), findsOneWidget);
        expect(find.text(l10n.settingsAboutDescription), findsOneWidget);
        expect(
          tester.widget<LtrText>(versionFinder).data,
          'v${AppInfo.version}',
        );
        final versionInnerText = tester.widget<Text>(
          find.descendant(of: versionFinder, matching: find.byType(Text)),
        );
        expect(versionInnerText.textDirection, TextDirection.ltr);

        // Open-source licenses section -> opens LicensePage.
        final licensesButtonFinder = find.byKey(
          SettingsScreen.licensesButtonKey,
        );
        await scrollTo(tester, licensesButtonFinder, delta: -250);
        expect(find.text(l10n.settingsLicensesTitle), findsOneWidget);
        expect(find.text(l10n.settingsLicensesSummary), findsOneWidget);

        await tester.tap(licensesButtonFinder);
        await tester.pumpAndSettle();

        expect(find.byType(LicensePage), findsOneWidget);
        expect(find.text(AppInfo.appName), findsOneWidget);
        expect(find.text(AppInfo.version), findsOneWidget);
        expect(find.text('libXray'), findsOneWidget);
        expect(find.text('Xray-core'), findsOneWidget);
      },
    );

    testWidgets(
      'disables only device ID controls when device ID storage is unavailable, and disables all preference controls when busy',
      (WidgetTester tester) async {
        final unavailableController = buildController(
          initialLocale: const Locale('ru'),
          deviceIdAvailable: false,
        );

        await tester.pumpWidget(
          wrapScreen(
            controller: unavailableController,
            appKey: const ValueKey<String>('unavailable_app'),
          ),
        );

        final langFinder = find.byKey(SettingsScreen.languageSelectorKey);
        final themeFinder = find.byKey(SettingsScreen.themeSelectorKey);
        final switchFinder = find.byKey(SettingsScreen.deviceIdSwitchKey);
        final resetFinder = find.byKey(SettingsScreen.resetDeviceIdButtonKey);

        expect(
          tester.widget<SegmentedButton<String>>(langFinder).onSelectionChanged,
          isNotNull,
        );
        expect(
          tester
              .widget<SegmentedButton<ThemeMode>>(themeFinder)
              .onSelectionChanged,
          isNotNull,
        );

        await scrollTo(tester, resetFinder);
        expect(tester.widget<SwitchListTile>(switchFinder).onChanged, isNull);
        expect(tester.widget<OutlinedButton>(resetFinder).onPressed, isNull);

        final busyController = buildController(
          initialLocale: const Locale('ru'),
          deviceIdAvailable: true,
          isBusy: true,
        );

        await tester.pumpWidget(
          wrapScreen(
            controller: busyController,
            appKey: const ValueKey<String>('busy_app'),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester.widget<SegmentedButton<String>>(langFinder).onSelectionChanged,
          isNull,
        );
        expect(
          tester
              .widget<SegmentedButton<ThemeMode>>(themeFinder)
              .onSelectionChanged,
          isNull,
        );

        await scrollTo(tester, resetFinder);
        expect(tester.widget<SwitchListTile>(switchFinder).onChanged, isNull);
        expect(tester.widget<OutlinedButton>(resetFinder).onPressed, isNull);
      },
    );

    testWidgets(
      'displays localized error banner when preference or device ID update fails without leaking raw exception text',
      (WidgetTester tester) async {
        final controller = buildController(
          initialLocale: const Locale('en'),
          throwOnTheme: const EngineException(
            EngineErrorCode.storageWriteFailed,
            field: 'theme',
          ),
          throwOnReset: const EngineException(
            EngineErrorCode.invalidStorageKey,
            field: 'key',
          ),
        );

        await tester.pumpWidget(wrapScreen(controller: controller));

        final l10n = AppLocalizations.of(
          tester.element(find.byType(SettingsScreen)),
        )!;

        await tester.tap(find.text(l10n.settingsThemeLight));
        await tester.pumpAndSettle();

        final errorBannerFinder = find.byKey(SettingsScreen.errorBannerKey);
        expect(errorBannerFinder, findsOneWidget);
        final themeErrorText = tester.widget<Text>(
          find.descendant(of: errorBannerFinder, matching: find.byType(Text)),
        );
        expect(
          themeErrorText.data,
          l10n.localizeEngineError(EngineErrorCode.storageWriteFailed),
        );
        expect(themeErrorText.data, isNot(contains('EngineException')));

        // Confirming reset surfaces the new localized error without showing success SnackBar.
        final resetButtonFinder = find.byKey(
          SettingsScreen.resetDeviceIdButtonKey,
        );
        await scrollTo(tester, resetButtonFinder);
        await tester.tap(resetButtonFinder);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(SettingsScreen.resetConfirmButtonKey));
        await tester.pumpAndSettle();

        await scrollTo(tester, errorBannerFinder, delta: -250);

        final resetErrorText = tester.widget<Text>(
          find.descendant(of: errorBannerFinder, matching: find.byType(Text)),
        );
        expect(
          resetErrorText.data,
          l10n.localizeEngineError(EngineErrorCode.invalidStorageKey),
        );
        expect(find.text(l10n.settingsDeviceIdResetSuccess), findsNothing);
      },
    );
  });
}

class _InMemorySettingsController extends ElarabyAppController {
  _InMemorySettingsController({
    required super.vaultRepository,
    required super.localeStore,
    required super.themeStore,
    required super.connectionController,
    required Locale? initialLocale,
    required ThemeMode initialThemeMode,
    required bool deviceIdAvailable,
    required bool initialSendDeviceId,
    required bool busy,
    this.throwOnLocale,
    this.throwOnTheme,
    this.throwOnToggle,
    this.throwOnReset,
  }) : _locale = initialLocale,
       _themeMode = initialThemeMode,
       _deviceIdAvailable = deviceIdAvailable,
       _sendDeviceId = initialSendDeviceId,
       _busy = busy;

  Locale? _locale;
  ThemeMode _themeMode;
  final bool _deviceIdAvailable;
  bool _sendDeviceId;
  final bool _busy;
  final EngineException? throwOnLocale;
  final EngineException? throwOnTheme;
  final EngineException? throwOnToggle;
  final EngineException? throwOnReset;

  final List<Locale> localeCalls = <Locale>[];
  final List<ThemeMode> themeCalls = <ThemeMode>[];
  final List<bool> toggleCalls = <bool>[];
  int resetCallCount = 0;

  @override
  Locale? get locale => _locale;

  @override
  ThemeMode get themeMode => _themeMode;

  @override
  bool get isDeviceIdAvailable => _deviceIdAvailable;

  @override
  bool get sendDeviceIdWithSubscriptions => _sendDeviceId;

  @override
  bool get isBusy => _busy;

  @override
  Future<void> setLocale(Locale locale) async {
    localeCalls.add(locale);
    if (throwOnLocale != null) {
      throw throwOnLocale!;
    }
    _locale = locale;
    notifyListeners();
  }

  @override
  Future<void> setThemeMode(ThemeMode mode) async {
    themeCalls.add(mode);
    if (throwOnTheme != null) {
      throw throwOnTheme!;
    }
    _themeMode = mode;
    notifyListeners();
  }

  @override
  Future<void> setSendDeviceIdWithSubscriptions(bool enabled) async {
    toggleCalls.add(enabled);
    if (throwOnToggle != null) {
      throw throwOnToggle!;
    }
    _sendDeviceId = enabled;
    notifyListeners();
  }

  @override
  Future<void> resetDeviceId() async {
    resetCallCount++;
    if (throwOnReset != null) {
      throw throwOnReset!;
    }
    notifyListeners();
  }
}

class _FakeKeyWrapper implements StorageKeyWrapper {
  @override
  Future<Uint8List> wrapKey(Uint8List rawKey) async {
    validateStorageKeyLength(rawKey);
    return Uint8List.fromList(
      rawKey.map((int b) => b ^ 0x5A).toList(growable: false),
    );
  }

  @override
  Future<Uint8List> unwrapKey(Uint8List wrappedKey) async {
    validateStorageKeyLength(wrappedKey);
    return Uint8List.fromList(
      wrappedKey.map((int b) => b ^ 0x5A).toList(growable: false),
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
