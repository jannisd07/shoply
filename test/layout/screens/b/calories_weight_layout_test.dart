// Layout matrix (widths 320–440, text 1.0–3.1, bold, dark, contrast) for the
// weight screen S16: empty, with a curve, and with the entry field open.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:shoply/data/models/weight_log_entry.dart';
import 'package:shoply/presentation/screens/calories/weight_tracking_screen.dart';
import 'package:shoply/presentation/state/nutrition_provider.dart';
import 'package:shoply/presentation/widgets/design/glass_icon_button.dart';

import '../../../screens/calories/calorie_fakes.dart';
import '../../layout_matrix.dart';

late CalorieTestEnv _env;

WeightLogEntry _w(int daysAgo, double kg) {
  final d = DateTime(2026, 11, 7).subtract(Duration(days: daysAgo));
  return WeightLogEntry(id: 'w$daysAgo', userId: kUser, loggedDate: d, weightKg: kg, createdAt: d);
}

final _history = [
  for (var i = 0; i < 40; i++) if (i % 3 != 1) _w(i * 2, 72.4 + i * 0.1),
];

Widget _scope(List<WeightLogEntry> entries, {double? target = 70}) => ProviderScope(
      overrides: [
        ..._env.overrides(goalValue: goal().copyWith(targetWeightKg: target)),
        weightHistoryProvider.overrideWith((ref) async => entries),
      ],
      child: const WeightTrackingScreen(),
    );

void main() {
  setUpAll(() async {
    _env = await CalorieTestEnv.create();
  });

  layoutMatrix(
    'Weight with a curve and many entries (S16)',
    (context) => _scope(_history),
    checkTapTargets: true,
    afterPump: (tester) async {
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Entries'.toUpperCase(), skipOffstage: false), findsOneWidget);
    },
  );

  layoutMatrix(
    'Weight with the entry field open and a jump warning (S16)',
    (context) => _scope(_history),
    checkTapTargets: true,
    afterPump: (tester) async {
      await tester.tap(find.byType(GlassIconButton).last);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(find.byKey(const ValueKey('cal-weight-field')), '90');
      await tester.pump(const Duration(milliseconds: 100));
    },
  );

  layoutMatrix(
    'Weight, empty (S16)',
    (context) => _scope(const []),
    afterPump: (tester) async {
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('No weight logged yet.', skipOffstage: false), findsOneWidget);
    },
  );

  layoutMatrix(
    'Weight, one entry and no target (S16)',
    (context) => _scope([_w(1, 72.4)], target: null),
  );
}
