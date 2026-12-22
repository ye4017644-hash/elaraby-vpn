import 'package:elaraby_app/l10n/app_localizations.dart';
import 'package:elaraby_app/l10n/error_code_l10n.dart';
import 'package:elaraby_app/theme/elaraby_theme.dart';
import 'package:elaraby_app/widgets/ltr_text.dart';
import 'package:elaraby_engine/models/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget wrapWithLocale(Locale locale, Widget child) {
    return MaterialApp(
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: ElarabyTheme.light(),
      darkTheme: ElarabyTheme.dark(),
      home: Scaffold(body: child),
    );
  }

  group('Localization & RTL / LTR Primitives', () {
    testWidgets(
      'Arabic locale uses RTL directionality while LtrText stays strictly LTR',
      (WidgetTester tester) async {
        TextDirection? ambientDirection;
        String? homeLabel;
        String? deleteSubWarning;

        await tester.pumpWidget(
          wrapWithLocale(
            const Locale('ar'),
            Builder(
              builder: (BuildContext context) {
                final l10n = AppLocalizations.of(context)!;
                ambientDirection = Directionality.of(context);
                homeLabel = l10n.navHome;
                deleteSubWarning =
                    l10n.profilesDeleteSubscriptionMessage('MySub', 3);
                return Column(
                  children: <Widget>[
                    Text(l10n.navHome),
                    const LtrText(
                      'vpn.example.com:443',
                      key: Key('technical_host'),
                    ),
                  ],
                );
              },
            ),
          ),
        );

        expect(ambientDirection, TextDirection.rtl);
        expect(homeLabel, 'الرئيسية');
        expect(deleteSubWarning, contains('MySub'));
        expect(deleteSubWarning, contains('3'));

        final ltrWidgetFinder = find.byKey(const Key('technical_host'));
        expect(ltrWidgetFinder, findsOneWidget);

        final innerTextFinder = find.descendant(
          of: ltrWidgetFinder,
          matching: find.byType(Text),
        );
        final innerText = tester.widget<Text>(innerTextFinder);
        expect(innerText.textDirection, TextDirection.ltr);

        final innerContext = tester.element(innerTextFinder);
        expect(Directionality.of(innerContext), TextDirection.ltr);
      },
    );

    testWidgets(
      'English and Russian locales use LTR directionality and plural rules',
      (WidgetTester tester) async {
        for (final entry in <Locale, ({String navHome, String countOne})>{
          const Locale('en'): (navHome: 'Home', countOne: '1 profile'),
          const Locale('ru'): (navHome: 'Главная', countOne: '1 профиль'),
        }.entries) {
          TextDirection? ambientDirection;
          String? actualHome;
          String? actualCountOne;

          await tester.pumpWidget(
            wrapWithLocale(
              entry.key,
              Builder(
                builder: (BuildContext context) {
                  final l10n = AppLocalizations.of(context)!;
                  ambientDirection = Directionality.of(context);
                  actualHome = l10n.navHome;
                  actualCountOne = l10n.profilesCountLabel(1);
                  return Text(l10n.navHome);
                },
              ),
            ),
          );

          expect(ambientDirection, TextDirection.ltr);
          expect(actualHome, entry.value.navHome);
          expect(actualCountOne, entry.value.countOne);
        }
      },
    );

    testWidgets(
      'All EngineErrorCode values localize cleanly across en, ar, and ru without leakage',
      (WidgetTester tester) async {
        for (final locale in const <Locale>[
          Locale('en'),
          Locale('ar'),
          Locale('ru'),
        ]) {
          late AppLocalizations capturedL10n;

          await tester.pumpWidget(
            wrapWithLocale(
              locale,
              Builder(
                builder: (BuildContext context) {
                  capturedL10n = AppLocalizations.of(context)!;
                  return const SizedBox.shrink();
                },
              ),
            ),
          );

          for (final code in EngineErrorCode.values) {
            final localized = capturedL10n.localizeEngineError(code);
            expect(
              localized.trim(),
              isNotEmpty,
              reason: 'Empty localization for $code in ${locale.languageCode}',
            );

            const exception = EngineException(
              EngineErrorCode.unsupportedProtocol,
              field: 'secret-field-must-not-leak',
            );
            final fromException =
                capturedL10n.localizeEngineException(exception);
            expect(
              fromException,
              capturedL10n
                  .localizeEngineError(EngineErrorCode.unsupportedProtocol),
            );
            expect(fromException, isNot(contains('secret-field-must-not-leak')));
          }
        }
      },
    );
  });

  group('ElarabyTheme (#2563EB Light & Dark)', () {
    test('light theme uses Material 3 and #2563EB primary accent', () {
      final theme = ElarabyTheme.light();
      expect(theme.useMaterial3, isTrue);
      expect(theme.colorScheme.brightness, Brightness.light);
      expect(theme.colorScheme.primary, const Color(0xFF2563EB));
    });

    test('dark theme uses Material 3 and #2563EB primaryContainer accent', () {
      final theme = ElarabyTheme.dark();
      expect(theme.useMaterial3, isTrue);
      expect(theme.colorScheme.brightness, Brightness.dark);
      expect(theme.colorScheme.primaryContainer, const Color(0xFF2563EB));
    });
  });
}