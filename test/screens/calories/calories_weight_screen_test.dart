// S16 "Gewicht" of docs/redesign/b-screens/kalorien.md: latest weight and
// change, range control, chart, entries; "+" opens a number field in place
// (no sheet), the same day is replaced with an undo, swipe deletes.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:shoply/data/models/weight_log_entry.dart';
import 'package:shoply/presentation/screens/calories/weight_tracking_screen.dart';
import 'package:shoply/presentation/state/nutrition_provider.dart';
import 'package:shoply/presentation/widgets/design/glass_icon_button.dart';

import 'calorie_fakes.dart';

WeightLogEntry _w(String day, double kg) => WeightLogEntry(
      id: 'w$day',
      userId: kUser,
      loggedDate: DateTime.parse(day),
      weightKg: kg,
      createdAt: DateTime.parse(day),
    );

List<Override> _with(CalorieTestEnv env, List<WeightLogEntry> entries) => [
      ...env.overrides(goalValue: goal().copyWith(targetWeightKg: 70)),
      weightHistoryProvider.overrideWith((ref) async => entries),
    ];

/// The "+" of the toolbar (the empty state has a text button of the same name).
final _plus = find.byType(GlassIconButton).last;

void main() {
  testWidgets('empty: sentence and the log action, no chart', (tester) async {
    final env = await CalorieTestEnv.create();
    await pumpCalories(tester, const WeightTrackingScreen(), overrides: _with(env, const []));
    await settleFrames(tester);

    expect(find.text('Weight'), findsOneWidget);
    expect(find.text('No weight logged yet.'), findsOneWidget);
    expect(find.text('Log weight'), findsOneWidget);
    expect(find.text('Entries'), findsNothing);
    expect(find.byType(Slider), findsNothing);
  });

  testWidgets('with entries: latest weight, change, target, entries newest first', (tester) async {
    final env = await CalorieTestEnv.create();
    await pumpCalories(
      tester,
      const WeightTrackingScreen(),
      overrides: _with(env, [_w('2026-10-20', 74.0), _w('2026-11-01', 73.0), _w('2026-11-06', 72.4)]),
    );
    await settleFrames(tester);

    expect(find.text('72.4'), findsOneWidget);
    expect(find.textContaining('−1.6 kg since'), findsOneWidget);
    expect(find.textContaining('Target 70.0 kg'), findsOneWidget);
    expect(find.text('Month'), findsOneWidget);
    expect(find.text('3 months'), findsOneWidget);
    expect(find.text('Entries'.toUpperCase()), findsOneWidget);
    expect(find.text('72.4 kg'), findsOneWidget);
    expect(find.text('73.0 kg'), findsOneWidget);
    expect(find.text('74.0 kg'), findsOneWidget);
    expect(tester.getTopLeft(find.text('72.4 kg')).dy, lessThan(tester.getTopLeft(find.text('73.0 kg')).dy));
  });

  testWidgets('one entry: the chart gives way to a sentence', (tester) async {
    final env = await CalorieTestEnv.create();
    await pumpCalories(tester, const WeightTrackingScreen(), overrides: _with(env, [_w('2026-11-06', 72.4)]));
    await settleFrames(tester);

    expect(find.text('Your trend shows up after two entries.'), findsOneWidget);
  });

  testWidgets('logging: "+" opens a field in place, "Log" saves and queues it', (tester) async {
    final env = await CalorieTestEnv.create();
    await pumpCalories(tester, const WeightTrackingScreen(), overrides: _with(env, [_w('2026-11-06', 72.4)]));
    await settleFrames(tester);

    await tester.tap(_plus);
    await settleFrames(tester);
    expect(find.byKey(const ValueKey('cal-weight-field')), findsOneWidget);
    expect(find.byType(Slider), findsNothing);
    final editable = tester.widget<EditableText>(find.descendant(of: find.byKey(const ValueKey('cal-weight-field')), matching: find.byType(EditableText)));
    expect(editable.focusNode.hasFocus, isTrue);

    await tester.enterText(find.byKey(const ValueKey('cal-weight-field')), '71,8');
    await settleFrames(tester);
    await tester.tap(find.text('Log'));
    await settleFrames(tester);

    expect(env.remote.weights.single['weight_kg'], 71.8);
    expect(env.remote.weights.single['logged_date'], kToday);
    expect(find.byKey(const ValueKey('cal-weight-field')), findsNothing);
    expect(find.text('71.8 kg'), findsOneWidget);
  });

  testWidgets('a weight out of range stays open with the message', (tester) async {
    final env = await CalorieTestEnv.create();
    await pumpCalories(tester, const WeightTrackingScreen(), overrides: _with(env, const []));
    await settleFrames(tester);

    await tester.tap(_plus);
    await settleFrames(tester);
    await tester.enterText(find.byKey(const ValueKey('cal-weight-field')), '7');
    await settleFrames(tester);
    await tester.tap(find.text('Log'));
    await settleFrames(tester);

    expect(find.text('Enter a weight between 30 and 300 kg.'), findsOneWidget);
    expect(env.remote.weights, isEmpty);
  });

  testWidgets('a big jump since yesterday asks "Is that right?" but still saves', (tester) async {
    final env = await CalorieTestEnv.create();
    await pumpCalories(tester, const WeightTrackingScreen(), overrides: _with(env, [_w('2026-11-06', 72.4)]));
    await settleFrames(tester);

    await tester.tap(_plus);
    await settleFrames(tester);
    await tester.enterText(find.byKey(const ValueKey('cal-weight-field')), '76');
    await settleFrames(tester);
    expect(find.textContaining('3.6 kg more than on Friday. Is that right?'), findsOneWidget);

    await tester.tap(find.text('Log'));
    await settleFrames(tester);
    expect(env.remote.weights.single['weight_kg'], 76);
  });

  testWidgets('the same day is replaced and says what it was', (tester) async {
    final env = await CalorieTestEnv.create();
    await pumpCalories(tester, const WeightTrackingScreen(), overrides: _with(env, [_w(kToday, 72.6)]));
    await settleFrames(tester);

    await tester.tap(_plus);
    await settleFrames(tester);
    await tester.enterText(find.byKey(const ValueKey('cal-weight-field')), '72.0');
    await settleFrames(tester);
    await tester.tap(find.text('Log'));
    await settleFrames(tester);

    expect(find.text('72.0 kg'), findsOneWidget);
    expect(find.text('72.6 kg'), findsNothing);
    expect(find.text('Today\'s weight replaced (was 72.6 kg)'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await settleFrames(tester);
    expect(find.text('72.6 kg'), findsOneWidget);
    expect(find.text('72.0 kg'), findsNothing);
    expect(env.remote.weights.last['weight_kg'], 72.6);
  });

  testWidgets('swipe deletes with an undo that brings the weight back', (tester) async {
    final env = await CalorieTestEnv.create();
    await pumpCalories(
      tester,
      const WeightTrackingScreen(),
      overrides: _with(env, [_w('2026-11-01', 73.0), _w('2026-11-06', 72.4)]),
    );
    await settleFrames(tester);

    await tester.drag(find.text('72.4 kg'), const Offset(-600, 0));
    await settleFrames(tester);
    expect(find.text('72.4 kg'), findsNothing);
    expect(find.text('72.4 kg deleted'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await settleFrames(tester);
    expect(find.text('72.4 kg'), findsOneWidget);
    expect(env.remote.weights.last['weight_kg'], 72.4);
  });

  testWidgets('a month with one entry but older ones says so', (tester) async {
    final env = await CalorieTestEnv.create();
    await pumpCalories(
      tester,
      const WeightTrackingScreen(),
      overrides: _with(env, [_w('2026-09-20', 74.0), _w('2026-11-06', 72.4)]),
    );
    await settleFrames(tester);

    await tester.tap(find.text('Month'));
    await settleFrames(tester);
    expect(find.text('Too few entries in this period. Pick a longer one.'), findsOneWidget);
  });

  testWidgets('a failed load says so and retries', (tester) async {
    final env = await CalorieTestEnv.create();
    await pumpCalories(
      tester,
      const WeightTrackingScreen(),
      overrides: [
        ...env.overrides(),
        weightHistoryProvider.overrideWith((ref) => Future<List<WeightLogEntry>>.error(StateError('offline'))),
      ],
    );
    await settleFrames(tester);

    expect(find.text('Couldn\'t load your weight.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });
}
