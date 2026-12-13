// G7 "KI fertig": a photo for Avo (shopping note or meal) when Avo cannot
// read it. Tonight the server has no key, so every read ends in
// provider_error; the contract: a plain message per kind of failure, never
// a hang, "Erneut versuchen" sends the same photo (and note) again without
// picking it again, today's limit and a switched-off Avo offer no retry,
// and a meal can always be entered by hand.
//
// Texts are looked up by key: this file checks which message comes, the
// wording belongs to the translation files.
import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/core/localization/app_translations.dart';
import 'package:shoply/core/modules/app_modules.dart';
import 'package:shoply/data/services/list_import_service.dart';
import 'package:shoply/data/services/meal_photo_analysis_service.dart';
import 'package:shoply/presentation/providers/avo_screen_context_provider.dart';
import 'package:shoply/presentation/screens/avo/avo_chat.dart';
import 'package:shoply/presentation/screens/avo/avo_tab_screen.dart';

import 'avo_fakes.dart';

String _en(String key) => AppTranslations.get(key, 'en');

const _meal = MealPhotoEstimate(
  foodName: 'Spaghetti Bolognese',
  calories: 650,
  proteinG: 28,
  carbsG: 72,
  fatG: 24,
  confidence: 'medium',
  components: [MealPhotoComponent(name: 'Spaghetti', grams: 400, kcal: 650)],
);

ListImportResult _note() => ListImportResult(
  items: [ExtractedListItem(name: 'Milch', quantity: 2)],
  unparsedLines: const [],
);

const _onList = AvoScreenContext(screen: 'list', listId: 'l1');
const _onCalories = AvoScreenContext(screen: 'calories');

/// Keeps every photo it is asked to read, to prove a retry sends the same
/// one again.
class _ReadingBackend extends FakeAvoBackend {
  final listReads = <Uint8List>[];
  final mealReads = <Uint8List>[];

  @override
  Future<ListImportResult> readListPhoto(Uint8List photo, CancelToken cancel) {
    listReads.add(photo);
    return super.readListPhoto(photo, cancel);
  }

  @override
  Future<MealPhotoEstimate> readMealPhoto(Uint8List photo, {String? note}) {
    mealReads.add(photo);
    return super.readMealPhoto(photo, note: note);
  }
}

Future<void> _pumpTab(
  WidgetTester tester,
  FakeAvoBackend backend,
  FakePhotoSource photos, {
  required AvoScreenContext screen,
}) async {
  await tester.pumpWidget(
    avoHarness(const AvoTabScreen(), [
      ...avoCardOverrides(
        backend: backend,
        photos: photos,
        screen: screen,
        modules: const {AppModule.calories, AppModule.offers},
      ),
      avoProTaskLimitProvider.overrideWith((ref, task) => 15),
    ]),
  );
  await settle(tester);
}

Future<void> _tapInChat(WidgetTester tester, Finder finder) async {
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
  await settle(tester);
  await tester.tap(finder);
  await settle(tester);
}

Future<void> _choosePhoto(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel(_en('avo_photo_add')));
  await settle(tester);
  await tester.tap(find.text(_en('avo_photo_choose')));
  await settle(tester);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final meal in [false, true]) {
    final kind = meal ? 'meal photo' : 'shopping note';
    for (final (code, titleKey, retry) in [
      ('provider_error', 'avo_err_title', true),
      ('network_error', 'avo_err_unreachable', true),
      ('timeout', 'avo_err_timeout', true),
      (
        'quota_exceeded',
        meal ? 'avo_photo_limit_meal' : 'avo_photo_limit_list',
        false,
      ),
      ('ai_disabled', 'avo_unavailable', false),
    ]) {
      final outcome = retry ? 'retry reads the same photo' : 'no retry';
      testWidgets('$kind, $code: $outcome', (tester) async {
        final backend = _ReadingBackend();
        if (meal) {
          backend.mealPhoto = MealPhotoException(code);
        } else {
          backend.listPhoto = ListImportException(code);
        }
        final photos = FakePhotoSource(photo: kTinyPng);
        await _pumpTab(
          tester,
          backend,
          photos,
          screen: meal ? _onCalories : _onList,
        );
        await _choosePhoto(tester);

        // Nothing keeps working: the status line is gone.
        expect(
          find.text(_en(meal ? 'avo_status_estimate' : 'avo_status_photo')),
          findsNothing,
        );
        expect(find.text(_en(titleKey)), findsOneWidget);
        expect(
          find.text(_en('avo_retry')),
          retry ? findsOneWidget : findsNothing,
        );
        // A meal can always be entered by hand.
        expect(
          find.text(_en('avo_photo_manual')),
          meal ? findsOneWidget : findsNothing,
        );
        if (!retry) return;

        if (meal) {
          backend.mealPhoto = _meal;
        } else {
          backend.listPhoto = _note();
        }
        await _tapInChat(tester, find.text(_en('avo_retry')));

        final reads = meal ? backend.mealReads : backend.listReads;
        expect(reads, hasLength(2));
        expect(reads.last, same(reads.first));
        expect(reads.first, kTinyPng);
        expect(photos.chooses, 1, reason: 'no new photo picked');
        expect(
          find.text(meal ? 'Spaghetti Bolognese' : _en('avo_import_found_one')),
          findsOneWidget,
        );
        expect(find.text(_en(titleKey)), findsNothing);
      });
    }
  }

  testWidgets('meal photo: "Try again" sends the same note again', (
    tester,
  ) async {
    final backend = _ReadingBackend()
      ..mealPhoto = const MealPhotoException('provider_error');
    await _pumpTab(
      tester,
      backend,
      FakePhotoSource(photo: kTinyPng),
      screen: _onCalories,
    );
    await tester.enterText(find.byType(EditableText), 'halbe Portion');
    await tester.pump();
    await _choosePhoto(tester);
    expect(backend.photoNotes, ['halbe Portion']);

    backend.mealPhoto = _meal;
    await _tapInChat(tester, find.text(_en('avo_retry')));
    expect(backend.photoNotes, ['halbe Portion', 'halbe Portion']);
    expect(find.text('Spaghetti Bolognese'), findsOneWidget);
  });

  testWidgets('shopping note, quota_exceeded as its own code: the daily '
      'limit, no retry', (tester) async {
    final backend = _ReadingBackend()
      ..listPhoto = const ListImportException(
        'quota_exceeded',
        serverCode: 'quota_exceeded',
        retryAfterS: 5400,
      );
    await _pumpTab(
      tester,
      backend,
      FakePhotoSource(photo: kTinyPng),
      screen: _onList,
    );
    await _choosePhoto(tester);
    expect(find.text(_en('avo_photo_limit_list')), findsOneWidget);
    expect(find.text(_en('avo_err_busy')), findsNothing);
    expect(find.text(_en('avo_retry')), findsNothing);
  });

  testWidgets('shopping note, rate_limited: busy, "Try again" only after '
      'the wait', (tester) async {
    final backend = _ReadingBackend()
      ..listPhoto = const ListImportException('rate_limited', retryAfterS: 20);
    await _pumpTab(
      tester,
      backend,
      FakePhotoSource(photo: kTinyPng),
      screen: _onList,
    );
    await _choosePhoto(tester);
    expect(find.text(_en('avo_err_busy')), findsOneWidget);
    expect(find.text(_en('avo_photo_limit_list')), findsNothing);

    backend.listPhoto = _note();
    await _tapInChat(tester, find.text(_en('avo_retry')));
    expect(backend.listReads, hasLength(1), reason: 'not before the wait');

    await tester.pump(const Duration(seconds: 21));
    await settle(tester);
    await _tapInChat(tester, find.text(_en('avo_retry')));
    expect(backend.listReads, hasLength(2));
    expect(find.text(_en('avo_import_found_one')), findsOneWidget);
  });

  testWidgets('meal photo, rate_limited: busy, not "no more today", with '
      'retry and the manual way', (tester) async {
    final backend = _ReadingBackend()
      ..mealPhoto = const MealPhotoException('rate_limited');
    await _pumpTab(
      tester,
      backend,
      FakePhotoSource(photo: kTinyPng),
      screen: _onCalories,
    );
    await _choosePhoto(tester);
    expect(find.text(_en('avo_err_busy')), findsOneWidget);
    expect(find.text(_en('avo_photo_limit_meal')), findsNothing);
    expect(find.text(_en('avo_retry')), findsOneWidget);
    expect(find.text(_en('avo_photo_manual')), findsOneWidget);
  });

  testWidgets('meal photo, rate_limited with a wait: "Try again" only after '
      'it', (tester) async {
    final backend = _ReadingBackend()
      ..mealPhoto = const MealPhotoException('rate_limited', retryAfterS: 20);
    await _pumpTab(
      tester,
      backend,
      FakePhotoSource(photo: kTinyPng),
      screen: _onCalories,
    );
    await _choosePhoto(tester);
    backend.mealPhoto = _meal;
    await _tapInChat(tester, find.text(_en('avo_retry')));
    expect(backend.mealReads, hasLength(1), reason: 'not before the wait');

    await tester.pump(const Duration(seconds: 21));
    await settle(tester);
    await _tapInChat(tester, find.text(_en('avo_retry')));
    expect(backend.mealReads, hasLength(2));
    expect(find.text('Spaghetti Bolognese'), findsOneWidget);
  });

  testWidgets('signed out: sign in again, no retry', (tester) async {
    final backend = _ReadingBackend()
      ..listPhoto = const ListImportException('not_signed_in');
    await _pumpTab(
      tester,
      backend,
      FakePhotoSource(photo: kTinyPng),
      screen: _onList,
    );
    await _choosePhoto(tester);
    expect(find.text(_en('avo_err_session')), findsOneWidget);
    expect(find.text(_en('avo_sign_in_again')), findsOneWidget);
    expect(find.text(_en('avo_retry')), findsNothing);
  });

  testWidgets('a meal Avo will not estimate: says the photo is the problem, '
      'the manual way', (tester) async {
    final backend = _ReadingBackend()
      ..mealPhoto = const MealPhotoException('refused');
    await _pumpTab(
      tester,
      backend,
      FakePhotoSource(photo: kTinyPng),
      screen: _onCalories,
    );
    await _choosePhoto(tester);
    expect(find.text("I can't estimate this photo."), findsOneWidget);
    expect(find.text(_en('avo_err_refused')), findsNothing);
    expect(find.text(_en('avo_photo_manual')), findsOneWidget);
    expect(find.text(_en('avo_retry')), findsNothing);
  });
}
