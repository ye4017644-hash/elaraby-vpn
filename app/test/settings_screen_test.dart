import 'dart:async';
import 'dart:typed_data';

import 'package:elaraby_app/core/app_theme_store.dart';
import 'package:elaraby_app/core/elaraby_app_controller.dart';
import 'package:elaraby_app/l10n/app_localizations.dart';
import 'package:elaraby_app/l10n/error_code_l10n.dart';
import 'package:elaraby_app/screens/settings_screen.dart';
import 'package:elaraby_app/theme/elaraby_theme.dart';
import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/runtime/runtime.dart';
import 'package:elaraby_engine/storage/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  _InMemorySettingsController buildController({
    bool deviceIdAvailable = true,
    bool initialSendDeviceId = false,
    bool isBusy = false,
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
      deviceIdAvailable: deviceIdAvailable,
      initialSendDeviceId: initialSendDeviceId,
      busy: isBusy,
      throwOnToggle: throwOnToggle,
      throwOnReset: throwOnReset,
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

  group('SettingsScreen', () {
    testWidgets(
      'renders only the device ID section, starts disabled by default, and toggles opt-in consent',
      (WidgetTester tester) async {
        final controller = buildController();

        await tester.pumpWidget(
          wrapScreen(
            locale: const Locale('ar'),
            child: SettingsScreen(controller: controller),
          ),
        );

        final screenElement = tester.element(find.byType(SettingsScreen));
        expect(Directionality.of(screenElement), TextDirection.rtl);
        final l10n = AppLocalizations.of(screenElement)!;

        expect(find.text(l10n.settingsTitle), findsOneWidget);
        expect(find.text(l10n.settingsDeviceIdTitle), findsOneWidget);
        expect(find.text(l10n.settingsDeviceIdToggleTitle), findsOneWidget);
        expect(find.text(l10n.settingsDeviceIdToggleSubtitle), findsOneWidget);
        expect(find.text(l10n.settingsDeviceIdResetButton), findsOneWidget);

        // Phase A scope: no language, theme, or licenses sections yet.
        expect(find.text(l10n.settingsLanguageTitle), findsNothing);
        expect(find.text(l10n.settingsThemeTitle), findsNothing);
        expect(find.text(l10n.settingsLicensesTitle), findsNothing);

        final switchFinder = find.byKey(SettingsScreen.deviceIdSwitchKey);
        expect(tester.widget<SwitchListTile>(switchFinder).value, isFalse);

        await tester.tap(switchFinder);
        await tester.pump();
        await tester.pump();

        expect(controller.toggleCalls, <bool>[true]);
        expect(controller.sendDeviceIdWithSubscriptions, isTrue);
        expect(tester.widget<SwitchListTile>(switchFinder).value, isTrue);

        await tester.tap(switchFinder);
        await tester.pump();
        await tester.pump();

        expect(controller.toggleCalls, <bool>[true, false]);
        expect(controller.sendDeviceIdWithSubscriptions, isFalse);
        expect(tester.widget<SwitchListTile>(switchFinder).value, isFalse);
      },
    );

    testWidgets(
      'reset button shows provider device-limit warning dialog and respects cancel vs confirm',
      (WidgetTester tester) async {
        final controller = buildController(initialSendDeviceId: true);

        await tester.pumpWidget(
          wrapScreen(
            locale: const Locale('en'),
            child: SettingsScreen(controller: controller),
          ),
        );

        final l10n = AppLocalizations.of(
          tester.element(find.byType(SettingsScreen)),
        )!;

        final resetButtonFinder = find.byKey(
          SettingsScreen.resetDeviceIdButtonKey,
        );

        // Open dialog and cancel -> must not call resetDeviceId.
        await tester.tap(resetButtonFinder);
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.text(l10n.settingsDeviceIdResetTitle), findsOneWidget);
        expect(find.text(l10n.settingsDeviceIdResetMessage), findsOneWidget);

        await tester.tap(find.byKey(SettingsScreen.resetCancelButtonKey));
        await tester.pumpAndSettle();

        expect(find.byType(AlertDialog), findsNothing);
        expect(controller.resetCallCount, 0);
        expect(find.text(l10n.settingsDeviceIdResetSuccess), findsNothing);

        // Open dialog and confirm -> resets device ID and shows localized confirmation SnackBar.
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
      'disables controls when device ID storage is unavailable or controller is busy',
      (WidgetTester tester) async {
        final unavailableController = buildController(deviceIdAvailable: false);

        await tester.pumpWidget(
          wrapScreen(
            locale: const Locale('ru'),
            child: SettingsScreen(controller: unavailableController),
          ),
        );

        final switchFinder = find.byKey(SettingsScreen.deviceIdSwitchKey);
        final resetFinder = find.byKey(SettingsScreen.resetDeviceIdButtonKey);

        expect(tester.widget<SwitchListTile>(switchFinder).onChanged, isNull);
        expect(tester.widget<OutlinedButton>(resetFinder).onPressed, isNull);

        final busyController = buildController(
          deviceIdAvailable: true,
          isBusy: true,
        );

        await tester.pumpWidget(
          wrapScreen(
            locale: const Locale('ru'),
            child: SettingsScreen(controller: busyController),
          ),
        );

        expect(tester.widget<SwitchListTile>(switchFinder).onChanged, isNull);
        expect(tester.widget<OutlinedButton>(resetFinder).onPressed, isNull);
      },
    );

    testWidgets(
      'displays localized error banner when toggle or reset fails without leaking raw exception text',
      (WidgetTester tester) async {
        final controller = buildController(
          throwOnToggle: const EngineException(
            EngineErrorCode.storageWriteFailed,
            field: 'deviceId',
          ),
          throwOnReset: const EngineException(
            EngineErrorCode.invalidStorageKey,
            field: 'key',
          ),
        );

        await tester.pumpWidget(
          wrapScreen(
            locale: const Locale('en'),
            child: SettingsScreen(controller: controller),
          ),
        );

        final l10n = AppLocalizations.of(
          tester.element(find.byType(SettingsScreen)),
        )!;

        await tester.tap(find.byKey(SettingsScreen.deviceIdSwitchKey));
        await tester.pump();
        await tester.pump();

        final errorBannerFinder = find.byKey(SettingsScreen.errorBannerKey);
        expect(errorBannerFinder, findsOneWidget);

        final toggleErrorText = tester.widget<Text>(
          find.descendant(of: errorBannerFinder, matching: find.byType(Text)),
        );
        expect(
          toggleErrorText.data,
          l10n.localizeEngineError(EngineErrorCode.storageWriteFailed),
        );
        expect(toggleErrorText.data, isNot(contains('EngineException')));

        // Confirming reset surfaces the new localized error and does not show success SnackBar.
        await tester.tap(find.byKey(SettingsScreen.resetDeviceIdButtonKey));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(SettingsScreen.resetConfirmButtonKey));
        await tester.pumpAndSettle();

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
    required bool deviceIdAvailable,
    required bool initialSendDeviceId,
    required bool busy,
    this.throwOnToggle,
    this.throwOnReset,
  }) : _deviceIdAvailable = deviceIdAvailable,
       _sendDeviceId = initialSendDeviceId,
       _busy = busy;

  final bool _deviceIdAvailable;
  bool _sendDeviceId;
  final bool _busy;
  final EngineException? throwOnToggle;
  final EngineException? throwOnReset;

  final List<bool> toggleCalls = <bool>[];
  int resetCallCount = 0;

  @override
  bool get isDeviceIdAvailable => _deviceIdAvailable;

  @override
  bool get sendDeviceIdWithSubscriptions => _sendDeviceId;

  @override
  bool get isBusy => _busy;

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
