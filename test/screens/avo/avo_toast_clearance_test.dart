// F1: on the Avo tab the undo toast rests 8 pt above the composer, so it
// never covers the field and its tap guard never swallows a tap into it;
// also at large text and with a question over several lines (I2).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/presentation/screens/avo/avo_tab_screen.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_composer.dart';
import 'package:shoply/presentation/widgets/design/undo_toast.dart';

import '../../layout/layout_matrix.dart';
import 'avo_fakes.dart';

const _question =
    'Was kann ich heute Abend mit Zucchini, Feta, Tomaten, Reis und einem '
    'Rest Hähnchen kochen, das in höchstens dreißig Minuten fertig ist?';

Future<void> _pump(WidgetTester tester, double scale) async {
  await loadLayoutFonts();
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    avoHarness(const AvoTabScreen(), avoOverrides(backend: FakeAvoBackend())),
  );
  await settle(tester);
}

Future<Rect> _showToast(WidgetTester tester) async {
  AvoToast.show(
    tester.element(find.byType(AvoTabScreen)),
    message: 'Milch gelöscht',
    actionLabel: 'Widerrufen',
    onAction: () {},
  );
  await settle(tester);
  await settle(tester);
  return tester.getRect(
    find
        .ancestor(
          of: find.text('Milch gelöscht'),
          matching: find.byType(DecoratedBox),
        )
        .first,
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the toast rests 8 pt above the composer', (tester) async {
    await _pump(tester, 1);
    final toast = await _showToast(tester);
    final composer = tester.getRect(find.byType(AvoComposer));
    expect(toast.bottom, closeTo(composer.top - 8, 0.5));

    // Let the toast run out; the guard sits above the field, so a tap into
    // the field still focuses it.
    await tester.pump(const Duration(seconds: 4));
    await settle(tester);
    await tester.tap(find.byType(EditableText));
    await tester.pump();
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );
    await tester.pump(const Duration(seconds: 1));
  });

  for (final scale in const [1.0, 2.0, 3.1]) {
    testWidgets('x$scale with a long question: still 8 pt above the field', (
      tester,
    ) async {
      await _pump(tester, scale);
      await tester.enterText(find.byType(EditableText), _question);
      await settle(tester);
      final toast = await _showToast(tester);
      final composer = tester.getRect(find.byType(AvoComposer));
      // The question wraps, so the field is taller than one line.
      if (scale == 1.0) expect(composer.height, greaterThan(60));
      expect(toast.bottom, closeTo(composer.top - 8, 0.5));
      await tester.pump(const Duration(seconds: 5));
      await settle(tester);
    });
  }

  testWidgets('x2.0 empty: above the grown one-line field', (tester) async {
    await _pump(tester, 2);
    final toast = await _showToast(tester);
    final composer = tester.getRect(find.byType(AvoComposer));
    expect(toast.bottom, closeTo(composer.top - 8, 0.5));
    await tester.pump(const Duration(seconds: 5));
    await settle(tester);
  });
}
