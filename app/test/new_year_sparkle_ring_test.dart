import 'package:elaraby_app/theme/elaraby_theme.dart';
import 'package:elaraby_app/widgets/new_year_sparkle_ring.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('isNewYearCelebrationWindow', () {
    test('matches Dec 30 through Jan 3 inclusive and excludes all other dates', () {
      expect(isNewYearCelebrationWindow(DateTime(2026, 12, 29, 23, 59)), isFalse);
      expect(isNewYearCelebrationWindow(DateTime(2026, 12, 30, 0, 0)), isTrue);
      expect(isNewYearCelebrationWindow(DateTime(2026, 12, 31, 23, 59)), isTrue);
      expect(isNewYearCelebrationWindow(DateTime(2027, 1, 1, 0, 0)), isTrue);
      expect(isNewYearCelebrationWindow(DateTime(2027, 1, 3, 23, 59)), isTrue);
      expect(isNewYearCelebrationWindow(DateTime(2027, 1, 4, 0, 0)), isFalse);
      expect(isNewYearCelebrationWindow(DateTime(2026, 7, 15, 12, 0)), isFalse);
    });
  });

  group('NewYearSparkleRing', () {
    Widget wrap({
      required bool active,
      required DateTime now,
      bool disableAnimations = false,
      Duration duration = const Duration(milliseconds: 600),
    }) {
      return MaterialApp(
        theme: ElarabyTheme.dark(),
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: disableAnimations),
          child: Scaffold(
            body: Center(
              child: NewYearSparkleRing(
                active: active,
                clock: () => now,
                duration: duration,
                child: const SizedBox(
                  key: Key('target_button'),
                  width: 196,
                  height: 196,
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('plays calm text-free burst on connect during New Year window and fades out cleanly', (WidgetTester tester) async {
      final newYearEve = DateTime(2026, 12, 31, 23, 55);

      await tester.pumpWidget(wrap(active: false, now: newYearEve));
      expect(find.byKey(NewYearSparkleRing.painterKey), findsNothing);
      expect(find.byKey(const Key('target_button')), findsOneWidget);

      // Transition to connected -> burst activates with zero text.
      await tester.pumpWidget(wrap(active: true, now: newYearEve));
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byKey(NewYearSparkleRing.painterKey), findsOneWidget);
      expect(find.byType(Text), findsNothing);

      // Completes and disappears cleanly without hanging pumpAndSettle.
      await tester.pumpAndSettle();
      expect(find.byKey(NewYearSparkleRing.painterKey), findsNothing);
    });

    testWidgets('renders year-round on any date when connecting', (WidgetTester tester) async {
      final midYear = DateTime(2027, 7, 15, 12, 0);

      await tester.pumpWidget(wrap(active: false, now: midYear));
      await tester.pumpWidget(wrap(active: true, now: midYear));
      await tester.pump(const Duration(milliseconds: 120));

      expect(find.byKey(NewYearSparkleRing.painterKey), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byKey(NewYearSparkleRing.painterKey), findsNothing);
    });

    testWidgets('respects MediaQuery.disableAnimations and clears immediately on disconnect', (WidgetTester tester) async {
      final newYearDay = DateTime(2027, 1, 1, 0, 5);

      // Reduced motion -> never animates.
      await tester.pumpWidget(
        wrap(active: true, now: newYearDay, disableAnimations: true),
      );
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byKey(NewYearSparkleRing.painterKey), findsNothing);

      // Normal motion -> disconnect mid-burst clears immediately.
      await tester.pumpWidget(wrap(active: false, now: newYearDay));
      await tester.pumpWidget(wrap(active: true, now: newYearDay));
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byKey(NewYearSparkleRing.painterKey), findsOneWidget);

      await tester.pumpWidget(wrap(active: false, now: newYearDay));
      await tester.pump();
      expect(find.byKey(NewYearSparkleRing.painterKey), findsNothing);
    });
  });
}
