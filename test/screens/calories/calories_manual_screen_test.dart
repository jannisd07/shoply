// S8 "Manuell eintragen" of docs/redesign/b-screens/kalorien.md: name and
// kcal, "Kalorien schätzen lassen" (online, with a name, AI on), optional
// macros and amount, the discard question, and the own food it leaves.
// Every way the estimate can fail (G7): a sentence per class, "Try again"
// where it helps, nothing typed is lost and nothing hangs.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:shoply/data/models/food_log_entry.dart';
import 'package:shoply/data/services/claude_service.dart';
import 'package:shoply/presentation/screens/calories/calories_manual_screen.dart';
import 'package:shoply/presentation/state/calorie_entry_provider.dart';
import 'package:shoply/presentation/state/nutrition_provider.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';

import 'calorie_fakes.dart';

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(CaloriesManualScreen)));

/// The field after the label [label] (fields are found in order).
Finder _field(int index) => find.byType(EditableText).at(index);

void main() {
  testWidgets('the name comes along; "Log" waits for a valid kcal number', (tester) async {
    final env = await CalorieTestEnv.create();
    await pumpCalories(tester, const CaloriesManualScreen(name: 'Käsebrötchen'), overrides: env.overrides());
    await settleFrames(tester);

    expect(find.text('Enter manually'), findsOneWidget);
    expect(find.text('Käsebrötchen'), findsOneWidget);
    await tester.enterText(_field(1), '4,5,6');
    await settleFrames(tester);
    expect(find.text('Enter a number, for example 450 or 450.5'), findsOneWidget);
    await tester.tap(find.text('Log'));
    await settleFrames(tester);
    expect(_container(tester).read(calorieDayProvider(kToday)).day?.entries ?? const [], isEmpty);

    await tester.enterText(_field(1), '310');
    await settleFrames(tester);
    expect(find.text('Enter a number, for example 450 or 450.5'), findsNothing);
    final container = _container(tester);
    await tester.tap(find.text('Log'));
    await settleFrames(tester);
    final entry = container.read(calorieDayProvider(kToday)).day!.entries.single;
    expect(entry.foodName, 'Käsebrötchen');
    expect(entry.calories, 310);
    expect(entry.origin, FoodEntryOrigin.manual);
    expect(entry.estimated, isFalse);
    expect(entry.proteinG, isNull, reason: 'empty macros do not count');
  });

  testWidgets('"Estimate calories" fills the fields; the entry stays "geschätzt"', (tester) async {
    final env = await CalorieTestEnv.create();
    await pumpCalories(tester, const CaloriesManualScreen(name: 'Käsebrötchen', meal: MealType.breakfast),
        overrides: env.overrides());
    await settleFrames(tester);
    final container = _container(tester);

    await tester.tap(find.text('Estimate calories'));
    await settleFrames(tester);
    expect(find.text('320'), findsOneWidget);
    expect(find.text('estimated, please check'), findsOneWidget);

    await tester.tap(find.text('Log'));
    await settleFrames(tester);
    final entry = container.read(calorieDayProvider(kToday)).day!.entries.single;
    expect(entry.origin, FoodEntryOrigin.manualEstimated);
    expect(entry.estimated, isTrue);
    expect(entry.confidence, EstimateConfidence.medium);
    expect(entry.proteinG, 14);
    expect(entry.mealType, MealType.breakfast);
  });

  testWidgets('a changed estimate is the person\'s own number', (tester) async {
    final env = await CalorieTestEnv.create();
    await pumpCalories(tester, const CaloriesManualScreen(name: 'Käsebrötchen'), overrides: env.overrides());
    await settleFrames(tester);
    final container = _container(tester);

    await tester.tap(find.text('Estimate calories'));
    await settleFrames(tester);
    await tester.enterText(_field(1), '400');
    await settleFrames(tester);
    expect(find.text('estimated, please check'), findsNothing);
    await tester.tap(find.text('Log'));
    await settleFrames(tester);
    final entry = container.read(calorieDayProvider(kToday)).day!.entries.single;
    expect(entry.origin, FoodEntryOrigin.manual);
    expect(entry.estimated, isFalse);
  });

  testWidgets('no estimate offline, with the AI off or without a name', (tester) async {
    final env = await CalorieTestEnv.create();
    await pumpCalories(tester, const CaloriesManualScreen(name: 'Brot'), overrides: env.overrides(offline: true));
    await settleFrames(tester);
    expect(find.text('Estimate calories'), findsNothing);

    await pumpCalories(tester, const CaloriesManualScreen(name: 'Brot'), overrides: env.overrides(ai: false));
    await settleFrames(tester);
    expect(find.text('Estimate calories'), findsNothing);

    await pumpCalories(tester, const CaloriesManualScreen(), overrides: env.overrides());
    await settleFrames(tester);
    expect(find.text('Estimate calories'), findsNothing);
  });

  group('a failed estimate', () {
    Future<CalorieTestEnv> pumpFailing(
      WidgetTester tester,
      CalorieNutritionEstimator estimator, {
      Locale locale = const Locale('en'),
    }) async {
      final env = await CalorieTestEnv.create();
      await pumpCalories(
        tester,
        const CaloriesManualScreen(name: 'Brot'),
        overrides: env.overrides(estimator: estimator),
        locale: locale,
      );
      await settleFrames(tester);
      return env;
    }

    CalorieNutritionEstimator throwing(String code, {int? retryAfterS}) =>
        (String text, {int? servings}) async => throw ClaudeException(code, retryAfterS: retryAfterS);

    Future<void> tapEstimate(WidgetTester tester) async {
      await tester.tap(find.text('Estimate calories'));
      await settleFrames(tester);
    }

    AppButton estimateButton(WidgetTester tester) =>
        tester.widget<AppButton>(find.widgetWithText(AppButton, 'Estimate calories'));

    String fieldText(WidgetTester tester, int index) => tester.widget<EditableText>(_field(index)).controller.text;

    testWidgets('provider_error: says so, keeps what was typed; "Try again" asks again', (tester) async {
      var calls = 0;
      final sent = <String>[];
      final env = await pumpFailing(tester, (String text, {int? servings}) async {
        calls++;
        sent.add(text);
        if (calls == 1) throw const ClaudeException('provider_error');
        return const CalorieNutritionEstimate(kcal: 320, proteinG: 14, carbsG: 30, fatG: 15, confidence: EstimateConfidence.medium);
      });
      await tester.enterText(_field(1), '180');
      await tester.enterText(_field(2), '9');
      await settleFrames(tester);

      await tapEstimate(tester);
      expect(find.text('The estimate didn\'t work.'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Brot'), findsOneWidget, reason: 'the name stays');
      expect(fieldText(tester, 1), '180', reason: 'typed kcal stay');
      expect(fieldText(tester, 2), '9', reason: 'typed protein stays');
      expect(estimateButton(tester).working, isFalse);

      await tester.tap(find.text('Try again'));
      await settleFrames(tester);
      expect(sent, ['Brot', 'Brot'], reason: 'the retry uses the same input');
      expect(find.text('The estimate didn\'t work.'), findsNothing);
      expect(fieldText(tester, 1), '320');
      expect(find.text('estimated, please check'), findsOneWidget);
      expect(env.prefs.getString('cal_text_estimate_limit_v1_$kUser'), isNull);
    });

    testWidgets('provider_error: the kcal typed by hand still logs', (tester) async {
      await pumpFailing(tester, throwing('provider_error'));
      await tapEstimate(tester);
      final container = _container(tester);

      await tester.enterText(_field(1), '250');
      await settleFrames(tester);
      await tester.tap(find.text('Log'));
      await settleFrames(tester);
      final entry = container.read(calorieDayProvider(kToday)).day!.entries.single;
      expect(entry.calories, 250);
      expect(entry.estimated, isFalse);
      expect(entry.origin, FoodEntryOrigin.manual);
    });

    testWidgets('provider_error in German: German sentence and "Erneut versuchen"', (tester) async {
      await pumpFailing(tester, throwing('provider_error'), locale: const Locale('de'));
      await tester.tap(find.text('Kalorien schätzen lassen'));
      await settleFrames(tester);
      expect(find.text('Die Schätzung hat nicht geklappt.'), findsOneWidget);
      expect(find.text('Erneut versuchen'), findsOneWidget);
      expect(find.textContaining('provider'), findsNothing);
    });

    testWidgets('timeout from the server: "took too long" with "Try again"', (tester) async {
      await pumpFailing(tester, throwing('timeout'));
      await tapEstimate(tester);
      expect(find.text('The estimate took too long.'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('no answer at all: the screen gives up after its deadline; a late answer changes nothing',
        (tester) async {
      final gate = Completer<CalorieNutritionEstimate>();
      await pumpFailing(tester, (String text, {int? servings}) => gate.future);
      await tester.tap(find.text('Estimate calories'));
      await tester.pump();
      expect(estimateButton(tester).working, isTrue);

      await tester.pump(kCalorieTextEstimateDeadline + const Duration(seconds: 1));
      await settleFrames(tester);
      expect(estimateButton(tester).working, isFalse);
      expect(find.text('The estimate took too long.'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);

      gate.complete(const CalorieNutritionEstimate(kcal: 999, confidence: EstimateConfidence.low));
      await settleFrames(tester);
      expect(fieldText(tester, 1), isEmpty);
      expect(find.text('The estimate took too long.'), findsOneWidget);
    });

    testWidgets('network_error while online: check the connection, with "Try again"; never "offline"',
        (tester) async {
      await pumpFailing(tester, throwing('network_error'));
      await tapEstimate(tester);
      expect(find.text('The estimate didn\'t come through. Check your connection.'), findsOneWidget);
      expect(find.textContaining('offline'), findsNothing);
      expect(find.text('Try again'), findsOneWidget);
    });

    testWidgets('network_error in German: "kam nicht durch"', (tester) async {
      await pumpFailing(tester, throwing('network_error'), locale: const Locale('de'));
      await tester.tap(find.text('Kalorien schätzen lassen'));
      await settleFrames(tester);
      expect(find.text('Die Schätzung kam nicht durch. Prüf deine Verbindung.'), findsOneWidget);
      expect(find.text('Erneut versuchen'), findsOneWidget);
    });

    testWidgets('rate_limited: "Try again" only after the wait the server named', (tester) async {
      var calls = 0;
      await pumpFailing(tester, (String text, {int? servings}) async {
        calls++;
        if (calls == 1) throw const ClaudeException('rate_limited', retryAfterS: 20);
        return const CalorieNutritionEstimate(kcal: 320, confidence: EstimateConfidence.medium);
      });
      await tapEstimate(tester);
      expect(find.text('Avo is busy right now. Try again in a moment.'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expect(estimateButton(tester).onPressed, isNull, reason: 'no retry spam during the wait');

      await tester.pump(const Duration(seconds: 21));
      await settleFrames(tester);
      expect(find.text('Try again'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await settleFrames(tester);
      expect(calls, 2);
      expect(fieldText(tester, 1), '320');
    });

    testWidgets('quota_exceeded: back tomorrow, no retry, the calories can be typed', (tester) async {
      final env = await pumpFailing(tester, throwing('quota_exceeded', retryAfterS: 3600));
      await tapEstimate(tester);
      expect(find.text('You\'ve used today\'s estimates. They\'re back tomorrow.'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expect(find.text('Estimate calories'), findsNothing);
      expect(env.prefs.getString('cal_text_estimate_limit_v1_$kUser'), kToday);
      expect(find.text('Brot'), findsOneWidget);
    });

    testWidgets('ai_disabled: no button, no retry; the calories can be typed', (tester) async {
      await pumpFailing(tester, throwing('ai_disabled'));
      await tapEstimate(tester);
      expect(find.text('Estimates aren\'t available right now. Enter the calories yourself.'), findsOneWidget);
      expect(find.text('Estimate calories'), findsNothing);
      expect(find.text('Try again'), findsNothing);
      final container = _container(tester);

      await tester.enterText(_field(1), '210');
      await settleFrames(tester);
      await tester.tap(find.text('Log'));
      await settleFrames(tester);
      expect(container.read(calorieDayProvider(kToday)).day!.entries.single.calories, 210);
    });

    testWidgets('not signed in: asks to sign in again, no retry', (tester) async {
      await pumpFailing(tester, throwing('not_signed_in'));
      await tapEstimate(tester);
      expect(find.text('Your sign-in has expired. Sign in again to use estimates.'), findsOneWidget);
      expect(find.text('Estimate calories'), findsNothing);
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('no food: check the name or type the calories; the button stays', (tester) async {
      await pumpFailing(tester, throwing('no_food_detected'));
      await tapEstimate(tester);
      expect(
        find.text('That doesn\'t sound like food or drink. Check the name or enter the calories yourself.'),
        findsOneWidget,
      );
      expect(find.text('Try again'), findsNothing);
      expect(find.text('Estimate calories'), findsOneWidget);
    });

    testWidgets('refused: cannot be estimated, enter the calories', (tester) async {
      await pumpFailing(tester, throwing('refused'));
      await tapEstimate(tester);
      expect(find.text('This can\'t be estimated. Enter the calories yourself.'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('an unexpected error counts as provider_error and never hangs', (tester) async {
      await pumpFailing(tester, (String text, {int? servings}) async => throw StateError('broken'));
      await tapEstimate(tester);
      expect(find.text('The estimate didn\'t work.'), findsOneWidget);
      expect(find.textContaining('StateError'), findsNothing);
      expect(estimateButton(tester).working, isFalse);
    });

    testWidgets('kcal typed while estimating: the estimate is dropped as a whole, the entry is the person\'s',
        (tester) async {
      final gate = Completer<CalorieNutritionEstimate>();
      await pumpFailing(tester, (String text, {int? servings}) => gate.future);
      final container = _container(tester);
      await tester.tap(find.text('Estimate calories'));
      await tester.pump();
      await tester.enterText(_field(1), '400');
      await tester.pump();

      gate.complete(const CalorieNutritionEstimate(
          kcal: 320, proteinG: 14, carbsG: 30, fatG: 15, confidence: EstimateConfidence.medium));
      await settleFrames(tester);
      expect(fieldText(tester, 1), '400');
      expect(fieldText(tester, 2), isEmpty, reason: 'no AI macros next to kcal typed by hand');
      expect(fieldText(tester, 3), isEmpty);
      expect(fieldText(tester, 4), isEmpty);
      expect(find.text('estimated, please check'), findsNothing);
      expect(estimateButton(tester).working, isFalse);

      await tester.tap(find.text('Log'));
      await settleFrames(tester);
      final entry = container.read(calorieDayProvider(kToday)).day!.entries.single;
      expect(entry.calories, 400);
      expect(entry.proteinG, isNull);
      expect(entry.origin, FoodEntryOrigin.manual);
      expect(entry.estimated, isFalse);
    });

    testWidgets('name changed while estimating: the estimate for the old name fills nothing', (tester) async {
      final gate = Completer<CalorieNutritionEstimate>();
      await pumpFailing(tester, (String text, {int? servings}) => gate.future);
      await tester.tap(find.text('Estimate calories'));
      await tester.pump();
      await tester.enterText(_field(0), 'Apfel');
      await tester.pump();

      gate.complete(const CalorieNutritionEstimate(kcal: 320, proteinG: 14, confidence: EstimateConfidence.medium));
      await settleFrames(tester);
      expect(fieldText(tester, 0), 'Apfel');
      expect(fieldText(tester, 1), isEmpty);
      expect(fieldText(tester, 2), isEmpty);
      expect(find.text('estimated, please check'), findsNothing);
      expect(estimateButton(tester).working, isFalse);
      expect(estimateButton(tester).onPressed, isNotNull, reason: 'the new name can be estimated');
    });

    testWidgets('protein typed while estimating stays; the rest of the estimate is used', (tester) async {
      final gate = Completer<CalorieNutritionEstimate>();
      await pumpFailing(tester, (String text, {int? servings}) => gate.future);
      await tester.tap(find.text('Estimate calories'));
      await tester.pump();
      await tester.enterText(_field(2), '9');
      await tester.pump();

      gate.complete(const CalorieNutritionEstimate(kcal: 320, proteinG: 14, confidence: EstimateConfidence.medium));
      await settleFrames(tester);
      expect(fieldText(tester, 1), '320');
      expect(fieldText(tester, 2), '9');
      expect(find.text('estimated, please check'), findsOneWidget);
    });
  });

  testWidgets('with grams and a barcode the food becomes an own food', (tester) async {
    final env = await CalorieTestEnv.create();
    await pumpCalories(tester, const CaloriesManualScreen(name: 'Hafer-Riegel', barcode: '4000000000099'),
        overrides: env.overrides());
    await settleFrames(tester);
    final container = _container(tester);

    await tester.enterText(_field(1), '180');
    await tester.enterText(_field(5), '45');
    await settleFrames(tester);
    await tester.ensureVisible(find.text('g').last);
    await tester.tap(find.text('g').last);
    await settleFrames(tester);
    await tester.tap(find.text('Log'));
    await settleFrames(tester);

    final entry = container.read(calorieDayProvider(kToday)).day!.entries.single;
    expect(entry.quantity, 45);
    expect(entry.unit, 'g');
    expect(entry.barcode, '4000000000099');
    final own = container.read(userFoodsProvider).single;
    expect(own.name, 'Hafer-Riegel');
    expect(own.barcode, '4000000000099');
    expect(own.kcal100, closeTo(400, 0.01));
  });

  testWidgets('leaving with input asks first; "Keep editing" stays, "Discard" leaves', (tester) async {
    final env = await CalorieTestEnv.create();
    await pumpCalories(tester, const CaloriesManualScreen(), overrides: env.overrides());
    await settleFrames(tester);

    await tester.enterText(_field(0), 'Suppe');
    await settleFrames(tester);
    await tester.tap(find.bySemanticsLabel('Close'));
    await settleFrames(tester);
    expect(find.text('Discard your input?'), findsOneWidget);
    expect(find.text('The food won\'t be logged.'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await settleFrames(tester);
    expect(find.byType(CaloriesManualScreen), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Close'));
    await settleFrames(tester);
    await tester.tap(find.text('Discard'));
    await settleFrames(tester);
    expect(find.byType(CaloriesManualScreen), findsNothing);
  });

  testWidgets('a barcode from the link that is no real code is dropped', (tester) async {
    final env = await CalorieTestEnv.create();
    await pumpCalories(tester, const CaloriesManualScreen(name: 'Riegel', barcode: '12ab'), overrides: env.overrides());
    await settleFrames(tester);
    final container = _container(tester);

    await tester.enterText(_field(1), '200');
    await settleFrames(tester);
    await tester.tap(find.text('Log'));
    await settleFrames(tester);
    expect(container.read(calorieDayProvider(kToday)).day!.entries.single.barcode, isNull);
  });

  testWidgets('values too dense for an own food: the screen says so, logs, and keeps no own food', (tester) async {
    final env = await CalorieTestEnv.create();
    await pumpCalories(tester, const CaloriesManualScreen(name: 'Käsebrötchen'), overrides: env.overrides());
    await settleFrames(tester);
    final container = _container(tester);

    await tester.enterText(_field(1), '500');
    await tester.enterText(_field(5), '50');
    await settleFrames(tester);
    await tester.ensureVisible(find.text('g').last);
    await tester.tap(find.text('g').last);
    await settleFrames(tester);
    expect(find.text('Per 100 g that would be over 900 kcal or over 100 g of a nutrient. It\'s logged, but not saved as your own food.'),
        findsOneWidget);

    await tester.tap(find.text('Log'));
    await settleFrames(tester);
    expect(container.read(calorieDayProvider(kToday)).day!.entries.single.calories, 500);
    expect(container.read(userFoodsProvider), isEmpty);
    expect(env.remote.userFoods, isEmpty);
  });

  testWidgets('the daily estimate limit: the sentence instead of a retry that cannot work', (tester) async {
    final env = await CalorieTestEnv.create();
    await pumpCalories(
      tester,
      const CaloriesManualScreen(name: 'Brot'),
      overrides: env.overrides(estimator: (String text, {int? servings}) async => throw const ClaudeException('quota_exceeded')),
    );
    await settleFrames(tester);

    await tester.tap(find.text('Estimate calories'));
    await settleFrames(tester);
    expect(find.text('You\'ve used today\'s estimates. They\'re back tomorrow.'), findsOneWidget);
    expect(find.text('Estimate calories'), findsNothing);
    expect(find.text('Retry'), findsNothing);
    expect(env.prefs.getString('cal_text_estimate_limit_v1_$kUser'), kToday);
  });

  testWidgets('names stop at 200 characters', (tester) async {
    final env = await CalorieTestEnv.create();
    await pumpCalories(tester, const CaloriesManualScreen(), overrides: env.overrides());
    await settleFrames(tester);
    await tester.enterText(_field(0), 'x' * 260);
    await settleFrames(tester);
    expect(tester.widget<EditableText>(_field(0)).controller.text.length, 200);
  });
}
