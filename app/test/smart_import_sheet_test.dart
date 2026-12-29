import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:elaraby_app/core/app_theme_store.dart';
import 'package:elaraby_app/core/elaraby_app_controller.dart';
import 'package:elaraby_app/core/subscription_fetcher.dart';
import 'package:elaraby_app/l10n/app_localizations.dart';
import 'package:elaraby_app/theme/elaraby_theme.dart';
import 'package:elaraby_app/widgets/ltr_text.dart';
import 'package:elaraby_app/widgets/smart_import_sheet.dart';
import 'package:elaraby_engine/models/models.dart';
import 'package:elaraby_engine/parser/parser.dart';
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

  _InMemoryTestAppController buildController({
    String? subscriptionPayload,
    SubscriptionFetchException? throwOnSubscriptionImport,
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

    final controller = _InMemoryTestAppController(
      vaultRepository: vaultRepository,
      localeStore: localeStore,
      themeStore: themeStore,
      connectionController: connectionController,
      subscriptionPayload: subscriptionPayload,
      throwOnSubscriptionImport: throwOnSubscriptionImport,
    );
    addTearDown(controller.dispose);
    return controller;
  }

  Widget wrapSheet({required Locale locale, required Widget child}) {
    return MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: ElarabyTheme.light(),
      home: Scaffold(body: child),
    );
  }

  group('SmartImportSheet', () {
    testWidgets(
      'Arabic RTL previews single VLESS profile with protocol summary and host:port strictly LTR and fires onImported',
      (WidgetTester tester) async {
        final controller = buildController();
        SmartImportOutcome? capturedOutcome;

        await tester.pumpWidget(
          wrapSheet(
            locale: const Locale('ar'),
            child: SmartImportSheet(
              controller: controller,
              onImported: (SmartImportOutcome outcome) {
                capturedOutcome = outcome;
              },
            ),
          ),
        );

        final sheetElement = tester.element(find.byType(SmartImportSheet));
        expect(Directionality.of(sheetElement), TextDirection.rtl);

        final submitFinder = find.byKey(SmartImportSheet.submitButtonKey);
        expect(tester.widget<FilledButton>(submitFinder).onPressed, isNull);

        await tester.enterText(
          find.byKey(SmartImportSheet.inputFieldKey),
          vlessUri,
        );
        await tester.pump();

        expect(find.text('NL-Reality'), findsOneWidget);
        expect(find.text('VLESS \u00B7 TCP \u00B7 REALITY'), findsOneWidget);
        expect(find.text('vless.example.com:443'), findsOneWidget);
        expect(
          find.byKey(SmartImportSheet.subscriptionNameFieldKey),
          findsNothing,
        );

        final hostTextFinder = find.text('vless.example.com:443');
        expect(
          find.ancestor(of: hostTextFinder, matching: find.byType(LtrText)),
          findsOneWidget,
        );
        expect(
          Directionality.of(tester.element(hostTextFinder)),
          TextDirection.ltr,
        );
        expect(
          tester.widget<Text>(hostTextFinder).textDirection,
          TextDirection.ltr,
        );

        final protocolTextFinder = find.text('VLESS \u00B7 TCP \u00B7 REALITY');
        expect(
          find.ancestor(of: protocolTextFinder, matching: find.byType(LtrText)),
          findsOneWidget,
        );
        expect(
          Directionality.of(tester.element(protocolTextFinder)),
          TextDirection.ltr,
        );

        await tester.ensureVisible(submitFinder);
        await tester.pump();
        await tester.tap(submitFinder);
        await tester.pump();
        await tester.pump();

        expect(capturedOutcome, isA<ProfileImportOutcome>());
        final profileOutcome = capturedOutcome! as ProfileImportOutcome;
        expect(profileOutcome.profile.protocol, VpnProtocol.vless);
        expect(profileOutcome.profile.server, 'vless.example.com');
        expect(controller.profiles, hasLength(1));
      },
    );

    testWidgets(
      'Hysteria2 profile previews QUIC/TLS summary without unsupported warning and fires onImported',
      (WidgetTester tester) async {
        final controller = buildController();
        SmartImportOutcome? capturedOutcome;

        await tester.pumpWidget(
          wrapSheet(
            locale: const Locale('en'),
            child: SmartImportSheet(
              controller: controller,
              onImported: (SmartImportOutcome outcome) {
                capturedOutcome = outcome;
              },
            ),
          ),
        );

        await tester.enterText(
          find.byKey(SmartImportSheet.inputFieldKey),
          hysteria2Uri,
        );
        await tester.pump();

        final l10n = AppLocalizations.of(
          tester.element(find.byType(SmartImportSheet)),
        )!;

        expect(find.text(l10n.importHysteria2Warning), findsNothing);
        expect(find.text('HYSTERIA2 \u00B7 QUIC \u00B7 TLS'), findsOneWidget);
        expect(find.text('hy2.example.com:443'), findsOneWidget);

        final submitFinder = find.byKey(SmartImportSheet.submitButtonKey);
        expect(tester.widget<FilledButton>(submitFinder).onPressed, isNotNull);

        await tester.ensureVisible(submitFinder);
        await tester.pump();
        await tester.tap(submitFinder);
        await tester.pump();
        await tester.pump();

        expect(capturedOutcome, isA<ProfileImportOutcome>());
        final saved = (capturedOutcome! as ProfileImportOutcome).profile;
        expect(saved.protocol, VpnProtocol.hysteria2);
        expect(controller.profiles, hasLength(1));
      },
    );

    testWidgets(
      'HTTPS subscription shows host in LTR, reveals optional name field, imports, and fires onImported',
      (WidgetTester tester) async {
        final controller = buildController(
          subscriptionPayload: '$vlessUri\n$trojanUri\n',
        );
        SmartImportOutcome? capturedOutcome;

        await tester.pumpWidget(
          wrapSheet(
            locale: const Locale('ar'),
            child: SmartImportSheet(
              controller: controller,
              onImported: (SmartImportOutcome outcome) {
                capturedOutcome = outcome;
              },
            ),
          ),
        );

        await tester.enterText(
          find.byKey(SmartImportSheet.inputFieldKey),
          'https://sub.example.com/feed/list',
        );
        await tester.pump();

        final hostFinder = find.text('sub.example.com');
        expect(hostFinder, findsOneWidget);
        expect(
          find.ancestor(of: hostFinder, matching: find.byType(LtrText)),
          findsOneWidget,
        );
        expect(
          Directionality.of(tester.element(hostFinder)),
          TextDirection.ltr,
        );

        final nameFieldFinder = find.byKey(
          SmartImportSheet.subscriptionNameFieldKey,
        );
        expect(nameFieldFinder, findsOneWidget);
        await tester.enterText(nameFieldFinder, 'Work Sub');
        await tester.pump();

        final submitFinder = find.byKey(SmartImportSheet.submitButtonKey);
        await tester.ensureVisible(submitFinder);
        await tester.pump();
        await tester.tap(submitFinder);
        await tester.pump();
        await tester.pump();

        expect(capturedOutcome, isA<SubscriptionImportOutcome>());
        final subOutcome = capturedOutcome! as SubscriptionImportOutcome;
        expect(subOutcome.result.subscription.name, 'Work Sub');
        expect(subOutcome.result.importedCount, 2);
        expect(controller.subscriptions, hasLength(1));
        expect(controller.profiles, hasLength(2));
      },
    );

    testWidgets(
      'HTTP subscription is rejected with localized error, disabled submit, and zero URL leakage',
      (WidgetTester tester) async {
        final controller = buildController();

        await tester.pumpWidget(
          wrapSheet(
            locale: const Locale('en'),
            child: SmartImportSheet(controller: controller),
          ),
        );

        await tester.enterText(
          find.byKey(SmartImportSheet.inputFieldKey),
          'http://insecure-secret-host.example.com/private-token',
        );
        await tester.pump();

        final l10n = AppLocalizations.of(
          tester.element(find.byType(SmartImportSheet)),
        )!;

        final errorBannerFinder = find.byKey(SmartImportSheet.errorBannerKey);
        expect(errorBannerFinder, findsOneWidget);

        final errorTextWidget = tester.widget<Text>(
          find.descendant(of: errorBannerFinder, matching: find.byType(Text)),
        );
        expect(errorTextWidget.data, l10n.errorSubscriptionInvalidUrl);
        expect(errorTextWidget.data, isNot(contains('insecure-secret-host')));
        expect(errorTextWidget.data, isNot(contains('private-token')));

        expect(
          find.byKey(SmartImportSheet.subscriptionNameFieldKey),
          findsNothing,
        );
        final submitFinder = find.byKey(SmartImportSheet.submitButtonKey);
        expect(tester.widget<FilledButton>(submitFinder).onPressed, isNull);
      },
    );

    testWidgets(
      'Paste button handles empty and populated clipboard read-only',
      (WidgetTester tester) async {
        final controller = buildController();

        String? clipboardValue = '   ';
        var readCount = 0;

        await tester.pumpWidget(
          wrapSheet(
            locale: const Locale('en'),
            child: SmartImportSheet(
              controller: controller,
              readClipboard: () async {
                readCount++;
                return clipboardValue;
              },
            ),
          ),
        );

        final l10n = AppLocalizations.of(
          tester.element(find.byType(SmartImportSheet)),
        )!;

        await tester.tap(find.byKey(SmartImportSheet.pasteButtonKey));
        await tester.pump();

        expect(readCount, 1);
        expect(find.text(l10n.importClipboardEmpty), findsOneWidget);

        clipboardValue = vlessUri;
        await tester.tap(find.byKey(SmartImportSheet.pasteButtonKey));
        await tester.pump();

        expect(readCount, 2);
        expect(find.text(l10n.importClipboardEmpty), findsNothing);
        expect(find.text('NL-Reality'), findsOneWidget);
        expect(find.text('vless.example.com:443'), findsOneWidget);
      },
    );

    testWidgets(
      'Failed subscription fetch renders localized error without leaking URL or exception details',
      (WidgetTester tester) async {
        final controller = buildController(
          throwOnSubscriptionImport: const SubscriptionFetchException(
            SubscriptionFetchErrorCode.fetchFailed,
          ),
        );

        var callbackCalled = false;

        await tester.pumpWidget(
          wrapSheet(
            locale: const Locale('ru'),
            child: SmartImportSheet(
              controller: controller,
              onImported: (_) => callbackCalled = true,
            ),
          ),
        );

        await tester.enterText(
          find.byKey(SmartImportSheet.inputFieldKey),
          'https://private-sub.example.com/secret-token',
        );
        await tester.pump();

        final submitFinder = find.byKey(SmartImportSheet.submitButtonKey);
        await tester.ensureVisible(submitFinder);
        await tester.pump();
        await tester.tap(submitFinder);
        await tester.pump();
        await tester.pump();

        final l10n = AppLocalizations.of(
          tester.element(find.byType(SmartImportSheet)),
        )!;

        expect(callbackCalled, isFalse);

        final errorBannerFinder = find.byKey(SmartImportSheet.errorBannerKey);
        expect(errorBannerFinder, findsOneWidget);

        final errorTextWidget = tester.widget<Text>(
          find.descendant(of: errorBannerFinder, matching: find.byType(Text)),
        );
        expect(errorTextWidget.data, l10n.errorSubscriptionFetchFailed);
        expect(errorTextWidget.data, isNot(contains('private-sub')));
        expect(errorTextWidget.data, isNot(contains('secret-token')));
      },
    );

    testWidgets(
      'Failed subscription fetch with HTTP status code renders LTR status without leaking URL or exception details',
      (WidgetTester tester) async {
        final controller = buildController(
          throwOnSubscriptionImport: const SubscriptionFetchException(
            SubscriptionFetchErrorCode.fetchFailed,
            statusCode: 403,
            stage: SubscriptionFetchStage.http,
          ),
        );

        var callbackCalled = false;

        await tester.pumpWidget(
          wrapSheet(
            locale: const Locale('ar'),
            child: SmartImportSheet(
              controller: controller,
              onImported: (_) => callbackCalled = true,
            ),
          ),
        );

        final sheetElement = tester.element(find.byType(SmartImportSheet));
        expect(Directionality.of(sheetElement), TextDirection.rtl);

        await tester.enterText(
          find.byKey(SmartImportSheet.inputFieldKey),
          'https://private-sub.example.com/secret-token',
        );
        await tester.pump();

        final submitFinder = find.byKey(SmartImportSheet.submitButtonKey);
        await tester.ensureVisible(submitFinder);
        await tester.pump();
        await tester.tap(submitFinder);
        await tester.pump();
        await tester.pump();

        final l10n = AppLocalizations.of(sheetElement)!;

        expect(callbackCalled, isFalse);

        final errorBannerFinder = find.byKey(SmartImportSheet.errorBannerKey);
        expect(errorBannerFinder, findsOneWidget);

        final errorTextWidget = tester.widget<Text>(
          find.descendant(of: errorBannerFinder, matching: find.byType(Text)),
        );
        expect(
          errorTextWidget.data,
          '${l10n.errorSubscriptionFetchFailed} \u2066(HTTP 403)\u2069',
        );
        expect(errorTextWidget.data, isNot(contains('private-sub')));
        expect(errorTextWidget.data, isNot(contains('secret-token')));
        expect(
          errorTextWidget.data,
          isNot(contains('SubscriptionFetchException')),
        );
      },
    );

    for (final entry
        in const <({SubscriptionFetchStage stage, String expectedTag})>[
          (stage: SubscriptionFetchStage.dns, expectedTag: 'DNS'),
          (stage: SubscriptionFetchStage.tcp, expectedTag: 'TCP'),
          (stage: SubscriptionFetchStage.tls, expectedTag: 'TLS'),
          (stage: SubscriptionFetchStage.http, expectedTag: 'HTTP'),
        ]) {
      testWidgets(
        'Failed subscription fetch at ${entry.expectedTag} stage renders LTR diagnostic tag without leaking URL or exception details',
        (WidgetTester tester) async {
          final controller = buildController(
            throwOnSubscriptionImport: SubscriptionFetchException(
              SubscriptionFetchErrorCode.fetchFailed,
              stage: entry.stage,
            ),
          );

          var callbackCalled = false;

          await tester.pumpWidget(
            wrapSheet(
              locale: const Locale('ar'),
              child: SmartImportSheet(
                controller: controller,
                onImported: (_) => callbackCalled = true,
              ),
            ),
          );

          final sheetElement = tester.element(find.byType(SmartImportSheet));
          expect(Directionality.of(sheetElement), TextDirection.rtl);

          await tester.enterText(
            find.byKey(SmartImportSheet.inputFieldKey),
            'https://private-sub.example.com/secret-token',
          );
          await tester.pump();

          final submitFinder = find.byKey(SmartImportSheet.submitButtonKey);
          await tester.ensureVisible(submitFinder);
          await tester.pump();
          await tester.tap(submitFinder);
          await tester.pump();
          await tester.pump();

          final l10n = AppLocalizations.of(sheetElement)!;

          expect(callbackCalled, isFalse);

          final errorBannerFinder = find.byKey(SmartImportSheet.errorBannerKey);
          expect(errorBannerFinder, findsOneWidget);

          final errorTextWidget = tester.widget<Text>(
            find.descendant(of: errorBannerFinder, matching: find.byType(Text)),
          );
          expect(
            errorTextWidget.data,
            '${l10n.errorSubscriptionFetchFailed} \u2066(${entry.expectedTag})\u2069',
          );
          expect(errorTextWidget.data, isNot(contains('private-sub')));
          expect(errorTextWidget.data, isNot(contains('secret-token')));
          expect(
            errorTextWidget.data,
            isNot(contains('SubscriptionFetchException')),
          );
        },
      );
    }

    testWidgets(
      'pasted Xray JSON previews and imports via JsonConfigImportOutcome',
      (WidgetTester tester) async {
        final controller = buildController();
        SmartImportOutcome? capturedOutcome;

        final xrayJson = jsonEncode(<String, dynamic>{
          'remarks': 'Direct-JSON-Node',
          'outbounds': <Map<String, dynamic>>[
            <String, dynamic>{
              'protocol': 'trojan',
              'settings': <String, dynamic>{
                'servers': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'address': 'json-trojan.example.com',
                    'port': 443,
                    'password': 'secret-trojan-password',
                  },
                ],
              },
              'streamSettings': <String, dynamic>{
                'network': 'tcp',
                'security': 'tls',
                'tlsSettings': <String, dynamic>{
                  'serverName': 'json-trojan.example.com',
                },
              },
            },
          ],
        });

        await tester.pumpWidget(
          wrapSheet(
            locale: const Locale('en'),
            child: SmartImportSheet(
              controller: controller,
              onImported: (SmartImportOutcome outcome) {
                capturedOutcome = outcome;
              },
            ),
          ),
        );

        await tester.enterText(
          find.byKey(SmartImportSheet.inputFieldKey),
          xrayJson,
        );
        await tester.pump();

        expect(find.text('Direct-JSON-Node'), findsOneWidget);
        expect(find.text('json-trojan.example.com:443'), findsOneWidget);

        final submitFinder = find.byKey(SmartImportSheet.submitButtonKey);
        expect(tester.widget<FilledButton>(submitFinder).onPressed, isNotNull);

        await tester.ensureVisible(submitFinder);
        await tester.pump();
        await tester.tap(submitFinder);
        await tester.pump();
        await tester.pump();

        expect(capturedOutcome, isA<JsonConfigImportOutcome>());
        final jsonOutcome = capturedOutcome! as JsonConfigImportOutcome;
        expect(jsonOutcome.result.importedCount, 1);
        expect(controller.profiles, hasLength(1));
        expect(controller.profiles.single.server, 'json-trojan.example.com');
      },
    );
  });
}

class _InMemoryTestAppController extends ElarabyAppController {
  _InMemoryTestAppController({
    required super.vaultRepository,
    required super.localeStore,
    required super.themeStore,
    required super.connectionController,
    this.subscriptionPayload,
    this.throwOnSubscriptionImport,
  });

  final String? subscriptionPayload;
  final SubscriptionFetchException? throwOnSubscriptionImport;

  final UriParser _testUriParser = UriParser();
  final SubscriptionParser _testSubscriptionParser = SubscriptionParser();
  final XrayJsonParser _testXrayJsonParser = XrayJsonParser();
  final List<Profile> _savedProfiles = <Profile>[];
  final List<Subscription> _savedSubscriptions = <Subscription>[];

  @override
  List<Profile> get profiles => List<Profile>.unmodifiable(_savedProfiles);

  @override
  List<Subscription> get subscriptions =>
      List<Subscription>.unmodifiable(_savedSubscriptions);

  @override
  Future<Profile> importSingleProfileUri(String rawUri) async {
    final profile = _testUriParser.parse(
      rawUri.trim(),
      source: ProfileSource.uri,
    );
    _savedProfiles.add(profile);
    notifyListeners();
    return profile;
  }

  @override
  Future<JsonImportResult> importXrayJson(String rawJson) async {
    final parseResult = _testXrayJsonParser.parse(
      rawJson.trim(),
      source: ProfileSource.manual,
    );
    if (parseResult.profiles.isEmpty) {
      final code = parseResult.errors.isNotEmpty
          ? parseResult.errors.first.code
          : EngineErrorCode.invalidJson;
      throw EngineException(code);
    }
    _savedProfiles.addAll(parseResult.profiles);
    notifyListeners();
    return JsonImportResult(
      profiles: parseResult.profiles,
      importedCount: parseResult.profiles.length,
      skippedDuplicates: parseResult.skippedDuplicates,
      rejectedCount: parseResult.errors.length,
    );
  }

  @override
  Future<SubscriptionImportResult> importSubscriptionUrl(
    String rawUrl, {
    String? name,
  }) async {
    final uri = SubscriptionFetcher.validateUrl(rawUrl);
    if (throwOnSubscriptionImport != null) {
      throw throwOnSubscriptionImport!;
    }

    final subId = 'sub_${_savedSubscriptions.length + 1}';
    final parseResult = _testSubscriptionParser.parse(
      subscriptionPayload ?? '',
      subscriptionId: subId,
    );
    if (parseResult.profiles.isEmpty) {
      throw const EngineException(EngineErrorCode.emptySubscription);
    }

    final now = DateTime.utc(2026, 12, 22, 12, 0, 0);
    final trimmedName = name?.trim();
    final resolvedName = (trimmedName != null && trimmedName.isNotEmpty)
        ? trimmedName
        : uri.host;

    final subscription = Subscription(
      id: subId,
      name: resolvedName,
      url: uri.toString(),
      profileIds: parseResult.profiles.map((p) => p.id).toList(growable: false),
      createdAt: now,
      lastUpdatedAt: now,
    );

    _savedSubscriptions.add(subscription);
    _savedProfiles.addAll(parseResult.profiles);
    notifyListeners();

    return SubscriptionImportResult(
      subscription: subscription,
      importedCount: parseResult.profiles.length,
      skippedDuplicates: parseResult.skippedDuplicates,
      hasHysteria2Profiles: parseResult.profiles.any(
        (p) => p.protocol == VpnProtocol.hysteria2,
      ),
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
