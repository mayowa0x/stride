// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter_test/flutter_test.dart';

import 'package:stride/main.dart';
import 'package:stride/screens/insights_screen.dart';

void main() {
  testWidgets('Stride app starts', (WidgetTester tester) async {
    await tester.pumpWidget(const StrideApp());
    await tester.pump();

    expect(find.byType(StrideApp), findsOneWidget);
  });

  test('daily streak counts completed consecutive dates', () {
    final today = DateTime(2026, 12, 24);
    final history = <String, int>{
      '2026-12-24': 8000,
      '2026-12-23': 9000,
      '2026-12-22': 8200,
      '2026-12-21': 1000,
    };

    expect(calculateDailyStreak(history: history, goal: 8000, today: today), 4);
  });

  test('an incomplete today does not start a streak', () {
    final today = DateTime(2026, 12, 24);
    final history = <String, int>{
      '2026-12-24': 3000,
      '2026-12-23': 9000,
      '2026-12-22': 8200,
    };

    expect(calculateDailyStreak(history: history, goal: 8000, today: today), 3);
  });

  test('today activity starts a streak at day one', () {
    final today = DateTime(2026, 12, 24);
    final history = <String, int>{'2026-12-24': 1};

    expect(calculateDailyStreak(history: history, goal: 8000, today: today), 1);
  });

  test('no activity today keeps yesterday streak', () {
    final today = DateTime(2026, 12, 24);
    final history = <String, int>{
      '2026-12-23': 9000,
      '2026-12-22': 8200,
      '2026-12-21': 8000,
    };

    expect(calculateDailyStreak(history: history, goal: 8000, today: today), 3);
  });
}
