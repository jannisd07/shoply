// G7 "KI fertig", Teil A: what the Avo tab shows when an answer fails,
// for every code of the contract, and Avo's cards for list changes that
// still wait in the offline queue (F1/F5); the postcode setting's name.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/app_translations.dart';
import 'package:shoply/data/models/shopping_item_model.dart';
import 'package:shoply/data/services/avo_assistant_service.dart';
import 'package:shoply/data/services/connectivity_service.dart';
import 'package:shoply/data/services/item_write_queue.dart';
import 'package:shoply/data/services/meal_photo_analysis_service.dart';
import 'package:shoply/presentation/providers/avo_screen_context_provider.dart';
import 'package:shoply/presentation/screens/avo/avo_chat.dart';
import 'package:shoply/presentation/screens/avo/avo_tab_screen.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_card_scope.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_photo_sections.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_record_sections.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_setting_sections.dart';
import 'package:shoply/presentation/state/items_provider.dart';
import 'package:shoply/presentation/widgets/design/check_circle.dart';

import 'avo_fakes.dart';

/// Whether the device is offline, changeable while the tab shows.
final _offline = StateProvider<bool>((ref) => false);

Future<void> _pump(
  WidgetTester tester,
  FakeAvoBackend backend, {
  bool offline = false,
  List<Override> extra = const [],
  ItemWriteQueue? itemQueue,
}) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    avoHarness(const AvoTabScreen(), [
      ...avoOverrides(
        backend: backend,
        offlineOverride: isOfflineProvider.overrideWith(
          (ref) => ref.watch(_offline),
        ),
        itemQueue: itemQueue,
      ),
      _offline.overrideWith((ref) => offline),
      ...extra,
    ]),
  );
  await settle(tester);
}

Future<void> _ask(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(EditableText), text);
  await tester.pump();
  await tester.testTextInput.receiveAction(TextInputAction.send);
  await settle(tester);
}

void _goOnline(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(AvoTabScreen)),
).read(_offline.notifier).state = false;

AvoWidgetPayload _added({List<String> writes = const []}) =>
    AvoWidgetPayload.listChange(
      AvoListChange(
        kind: AvoListChangeKind.added,
        listId: 'w',
        listName: 'Wocheneinkauf',
        count: 1,
        items: [sampleItem('local-1', 'Milch')],
        pendingOffline: writes.isNotEmpty,
        queuedWriteIds: writes,
        undo: writes.isEmpty ? () async => AvoUndoResult.undone : null,
        undoOnceSent: writes.isEmpty ? null : () async => AvoUndoResult.undone,
      ),
    );

/// A timer the queue may ask for; never fires (nothing waits in tests).
class _NoTimer implements Timer {
  @override
  void cancel() {}

  @override
  bool get isActive => false;

  @override
  int get tick => 0;
}

/// Keeps the card callback of its first answer, as a tool does that runs
/// on after its answer gave up on it (I1).
class _LateToolBackend extends FakeAvoBackend {
  _LateToolBackend(super.scripts);

  void Function(AvoWidgetPayload payload)? firstOnPayload;

  @override
  Future<AvoResponse> ask(
    String question,
    WidgetRef ref, {
    required void Function(String delta) onText,
    required void Function(String name, Map<String, Object?> input) onTool,
    required void Function(AvoWidgetPayload payload) onPayload,
  }) {
    firstOnPayload ??= onPayload;
    return super.ask(
      question,
      ref,
      onText: onText,
      onTool: onTool,
      onPayload: onPayload,
    );
  }
}

const _pending = 'Still sending';
const _partly = 'Part of it is already done.';
const _saved = 'The changes above are saved.';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('a failed answer (G7)', () {
    testWidgets('provider_error twice: the question stays, "Try again" '
        'works every time, the composer stays usable', (tester) async {
      final backend = FakeAvoBackend([
        const AvoScript.error('provider_error'),
        const AvoScript.error('provider_error'),
        const AvoScript.text('Jetzt geht es.'),
      ]);
      await _pump(tester, backend);
      await _ask(tester, 'Was steht auf meiner Liste?');

      for (var i = 0; i < 2; i++) {
        expect(find.text('Was steht auf meiner Liste?'), findsOneWidget);
        expect(find.text("That didn't work."), findsOneWidget);
        expect(find.text("Avo can't be reached right now."), findsOneWidget);
        expect(find.byType(EditableText), findsOneWidget);
        await tester.tap(find.text('Try again'));
        await settle(tester);
      }
      expect(backend.asked, List.filled(3, 'Was steht auf meiner Liste?'));
      expect(find.text('Jetzt geht es.'), findsOneWidget);
      expect(find.text("That didn't work."), findsNothing);
      expect(find.text('Was steht auf meiner Liste?'), findsOneWidget);
    });

    testWidgets('after a failure a new question goes out at once', (
      tester,
    ) async {
      final backend = FakeAvoBackend([
        const AvoScript.error('provider_error'),
        const AvoScript.text('Okay.'),
      ]);
      await _pump(tester, backend);
      await _ask(tester, 'Erste Frage');
      await _ask(tester, 'Zweite Frage');
      expect(backend.asked, ['Erste Frage', 'Zweite Frage']);
      expect(find.text('Okay.'), findsOneWidget);
      expect(find.text('Sends after this answer'), findsNothing);
    });

    testWidgets('ai_disabled: not available, the manual way, no retry', (
      tester,
    ) async {
      final backend = FakeAvoBackend([const AvoScript.error('ai_disabled')]);
      await _pump(tester, backend);
      await _ask(tester, 'Hallo');
      expect(find.text('Hallo'), findsOneWidget);
      expect(
        find.text(
          "Avo isn't available right now. Your lists and recipes work as "
          'usual.',
        ),
        findsOneWidget,
      );
      expect(find.text('Try again'), findsNothing);
      expect(find.byType(EditableText), findsOneWidget);
    });

    testWidgets('quota_exceeded after a done change: the limit, the change '
        'stays, no retry', (tester) async {
      final backend = FakeAvoBackend([
        AvoScript(payloads: [_added()], errorCode: 'quota_exceeded'),
      ]);
      await _pump(tester, backend);
      await _ask(tester, 'Milch und Eier drauf');
      expect(
        find.text(
          "That's all the questions for today. You can ask again tomorrow.",
        ),
        findsOneWidget,
      );
      expect(find.text(_saved), findsOneWidget);
      expect(find.text('1 added'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('timeout: "not responding", retry and the weak connection '
        'row', (tester) async {
      final backend = FakeAvoBackend([
        const AvoScript.error('timeout'),
        const AvoScript.text('Da bin ich.'),
      ]);
      await _pump(tester, backend);
      await _ask(tester, 'Hallo');
      expect(find.text("Avo isn't responding right now."), findsOneWidget);
      expect(
        find.text('Weak connection. Avo may answer more slowly.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(find.text('Da bin ich.'), findsOneWidget);
      expect(
        find.text('Weak connection. Avo may answer more slowly.'),
        findsNothing,
      );
    });

    testWidgets('network_error mid-answer after a done change, online: '
        'unreachable (not "offline"), the change stays, retry', (tester) async {
      final backend = FakeAvoBackend([
        AvoScript(payloads: [_added()], errorCode: 'network_error'),
        const AvoScript.text('Eier stehen jetzt auch drauf.'),
      ]);
      await _pump(tester, backend);
      await _ask(tester, 'Milch und Eier drauf');
      expect(find.text("Avo can't be reached right now."), findsOneWidget);
      expect(find.text(_saved), findsOneWidget);
      expect(find.text('1 added'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await settle(tester);
      // A new round with the note, so the milk is not added twice.
      expect(backend.asked, hasLength(2));
      expect(backend.asked.last, startsWith('Milch und Eier drauf\n\n'));
      expect(find.text('Eier stehen jetzt auch drauf.'), findsOneWidget);
    });

    testWidgets('network_error after text came, online: unreachable with '
        '"Try again", not "Not sent" (M8)', (tester) async {
      final backend = FakeAvoBackend([
        const AvoScript(deltas: ['Auf deiner'], errorCode: 'network_error'),
        const AvoScript.text('Auf deiner Liste stehen Milch und Eier.'),
      ]);
      await _pump(tester, backend);
      await _ask(tester, 'Was steht auf meiner Liste?');
      expect(find.text('Not sent'), findsNothing);
      expect(find.text("Avo can't be reached right now."), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(backend.asked, hasLength(2));
      expect(
        find.text('Auf deiner Liste stehen Milch und Eier.'),
        findsOneWidget,
      );
    });

    testWidgets('a writing tool ran out of time: part is done, "Try again" '
        'asks with the done note, its late card stays with the first try '
        '(I1)', (tester) async {
      final backend = _LateToolBackend([
        AvoScript(
          tools: const [('add_item_to_list', <String, Object?>{})],
          payloads: [AvoWidgetPayload.wrote('add_item_to_list')],
          errorCode: 'timeout',
        ),
        const AvoScript.text('Milch steht schon drauf.'),
      ]);
      await _pump(tester, backend);
      await _ask(tester, 'Milch drauf');
      expect(find.text(_partly), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);

      // Retried before the tool is through.
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(backend.asked, [
        'Milch drauf',
        "Milch drauf\n\nAlready done, don't do it again: add_item_to_list",
      ]);
      expect(find.text('Milch steht schon drauf.'), findsOneWidget);

      // The tool ends now: its card shows once, with the first try.
      backend.firstOnPayload!(_added());
      await settle(tester);
      expect(find.text('1 added'), findsOneWidget);
      expect(find.text('Milch steht schon drauf.'), findsOneWidget);
    });

    testWidgets('a read ran out of time: "Try again" starts over in place, '
        'and what the old try still delivers never lands in it (I1)', (
      tester,
    ) async {
      final backend = _LateToolBackend([
        const AvoScript(
          tools: [('search_recipes', <String, Object?>{})],
          errorCode: 'timeout',
        ),
        const AvoScript(hold: true, message: 'Hier sind drei Rezepte.'),
      ]);
      await _pump(tester, backend);
      await _ask(tester, 'Was koche ich heute?');
      expect(find.text(_partly), findsNothing);
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(backend.asked, List.filled(2, 'Was koche ich heute?'));

      // The first try's tool ends while the second one runs.
      backend.firstOnPayload!(_added());
      await settle(tester);
      expect(find.text('1 added'), findsNothing);
      expect(find.text('Stop'), findsOneWidget, reason: 'still working');

      backend.release();
      await settle(tester);
      expect(find.text('Hier sind drei Rezepte.'), findsOneWidget);
      expect(find.text('1 added'), findsNothing);
    });

    testWidgets('not_signed_in: sign in again (like unauthorized)', (
      tester,
    ) async {
      final backend = FakeAvoBackend([const AvoScript.error('not_signed_in')]);
      await _pump(tester, backend);
      await _ask(tester, 'Hallo');
      expect(
        find.text('Your sign-in has expired. Sign in again to continue.'),
        findsOneWidget,
      );
      expect(find.text('Sign in again'), findsOneWidget);
      expect(find.text("That didn't work."), findsNothing);
    });

    testWidgets('offline before sending: "Not sent", nothing goes out by '
        'itself, "Send again" sends once online', (tester) async {
      final backend = FakeAvoBackend([const AvoScript.text('Hallo zurück.')]);
      await _pump(tester, backend, offline: true);
      await _ask(tester, 'Hallo');
      expect(find.text('Not sent'), findsOneWidget);
      expect(find.text('Send again'), findsOneWidget);

      // Still offline: the tap does not send.
      await tester.tap(find.text('Send again'));
      await settle(tester);
      expect(backend.asked, isEmpty);
      expect(find.text('Not sent'), findsOneWidget);

      _goOnline(tester);
      await settle(tester);
      expect(backend.asked, isEmpty, reason: 'never sent behind their back');
      await tester.tap(find.text('Send again'));
      await settle(tester);
      expect(backend.asked, ['Hallo']);
      expect(find.text('Hallo zurück.'), findsOneWidget);
      expect(find.text('Not sent'), findsNothing);
    });
  });

  group('a change that waits in the offline queue (F1/F5)', () {
    late bool online;
    late List<String> sent;
    Object? refuse;
    String? refuseOnly;

    ItemWriteQueue queue() {
      final q = ItemWriteQueue(
        send: (write) async {
          final error = refuse;
          if (error != null) throw error;
          if (write.itemId == refuseOnly) {
            throw const PostgrestException(
              message: 'new row violates row-level security policy',
              code: '42501',
            );
          }
          sent.add(write.itemId);
          return sampleItem(write.itemId, 'Milch');
        },
        isOnline: () => online,
        timerFactory: (delay, callback) => _NoTimer(),
      );
      addTearDown(q.dispose);
      return q;
    }

    setUp(() {
      online = false;
      sent = [];
      refuse = null;
      refuseOnly = null;
    });

    Future<(ItemWriteQueue, ItemWrite)> waiting(WidgetTester tester) async {
      final q = queue();
      final write = ItemWrite.add(
        placeholder: sampleItem('local-1', 'Milch'),
        request: const {'name': 'Milch', 'quantity': 1.0},
      );
      unawaited(q.enqueue(write));
      await tester.pump();
      expect(q.writes.map((w) => w.id), [write.id]);
      return (q, write);
    }

    testWidgets('shows "will be sent" without undo, then done with undo '
        'once sent', (tester) async {
      final (q, write) = await waiting(tester);
      final backend = FakeAvoBackend([
        AvoScript(
          payloads: [
            _added(writes: [write.id]),
          ],
          message: 'Milch steht drauf.',
        ),
      ]);
      await _pump(
        tester,
        backend,
        extra: [itemWriteQueueProvider.overrideWithValue(q)],
      );
      await _ask(tester, 'Milch auf die Liste');
      expect(find.text('1 added'), findsOneWidget);
      expect(find.text(_pending), findsOneWidget);
      expect(find.text('Undo'), findsNothing);

      online = true;
      unawaited(q.retryAll());
      await settle(tester);
      expect(sent, ['local-1']);
      expect(find.text(_pending), findsNothing);
      expect(find.text('Undo'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(find.text('Undone'), findsOneWidget);
    });

    testWidgets('refused by the server: "Not saved", no undo', (tester) async {
      final (q, write) = await waiting(tester);
      final backend = FakeAvoBackend([
        AvoScript(
          payloads: [
            _added(writes: [write.id]),
          ],
        ),
      ]);
      await _pump(
        tester,
        backend,
        extra: [itemWriteQueueProvider.overrideWithValue(q)],
      );
      await _ask(tester, 'Milch auf die Liste');
      expect(find.text(_pending), findsOneWidget);

      online = true;
      refuse = const PostgrestException(
        message: 'new row violates row-level security policy',
        code: '42501',
      );
      unawaited(q.retryAll());
      await settle(tester);
      expect(q.writes, isEmpty);
      expect(find.text('Not saved'), findsOneWidget);
      expect(find.text(_pending), findsNothing);
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('a move with one item refused: "1 item not moved", the '
        'rest done, not "Not saved" for all (G12-B)', (tester) async {
      final q = queue();
      final writes = [
        for (final id in ['a', 'b'])
          ItemWrite.update(
            listId: 'w',
            itemId: id,
            columns: const {'list_id': 'd'},
          ),
      ];
      for (final w in writes) {
        unawaited(q.enqueue(w));
      }
      await tester.pump();
      final backend = FakeAvoBackend([
        AvoScript(
          payloads: [
            AvoWidgetPayload.listChange(
              AvoListChange(
                kind: AvoListChangeKind.moved,
                listId: 'd',
                listName: 'Drogerie',
                fromListName: 'Wocheneinkauf',
                count: 2,
                items: [sampleItem('a', 'Seife'), sampleItem('b', 'Zahnpasta')],
                pendingOffline: true,
                queuedWriteIds: [for (final w in writes) w.id],
                undoOnceSent: () async => AvoUndoResult.undone,
              ),
            ),
          ],
        ),
      ]);
      await _pump(
        tester,
        backend,
        extra: [itemWriteQueueProvider.overrideWithValue(q)],
      );
      await _ask(tester, 'Seife und Zahnpasta in die Drogerie');
      expect(find.text(_pending), findsOneWidget);

      // Only "b" is refused by the server.
      online = true;
      refuseOnly = 'b';
      unawaited(q.retryAll());
      await settle(tester);
      expect(q.writes, isEmpty);
      expect(sent, ['a']);
      expect(find.text('Not saved'), findsNothing);
      expect(find.text(_pending), findsNothing);
      expect(find.text('1 item not moved'), findsOneWidget);
      expect(find.text('Undo'), findsNothing);
      expect(find.text('Zahnpasta'), findsNothing);
      expect(find.text('Seife'), findsOneWidget);
    });

    testWidgets('a check-off with one item refused: "1 item not checked '
        'off", the rest done (G12-B)', (tester) async {
      final q = queue();
      final writes = [
        for (final id in ['a', 'b'])
          ItemWrite.update(
            listId: 'w',
            itemId: id,
            columns: const {'is_checked': true},
          ),
      ];
      for (final w in writes) {
        unawaited(q.enqueue(w));
      }
      await tester.pump();
      final backend = FakeAvoBackend([
        AvoScript(
          payloads: [
            AvoWidgetPayload.listChange(
              AvoListChange(
                kind: AvoListChangeKind.checked,
                listId: 'w',
                listName: 'Wocheneinkauf',
                count: 2,
                items: [sampleItem('a', 'Seife'), sampleItem('b', 'Zahnpasta')],
                pendingOffline: true,
                queuedWriteIds: [for (final w in writes) w.id],
                undoOnceSent: () async => AvoUndoResult.undone,
              ),
            ),
          ],
        ),
      ]);
      await _pump(
        tester,
        backend,
        extra: [itemWriteQueueProvider.overrideWithValue(q)],
      );
      await _ask(tester, 'Seife und Zahnpasta abhaken');
      expect(find.text(_pending), findsOneWidget);

      // Only "b" is refused by the server.
      online = true;
      refuseOnly = 'b';
      unawaited(q.retryAll());
      await settle(tester);
      expect(q.writes, isEmpty);
      expect(sent, ['a']);
      expect(find.text('Not saved'), findsNothing);
      expect(find.text(_pending), findsNothing);
      expect(find.text('1 item not checked off'), findsOneWidget);
      expect(find.text('Undo'), findsNothing);
      expect(find.text('Zahnpasta'), findsNothing);
      expect(find.text('Seife'), findsOneWidget);
    });

    testWidgets('the check circle of a card writes through the queue: '
        'offline it waits there, a refusal at once springs back (G12-B)', (
      tester,
    ) async {
      final q = queue();
      final backend = FakeAvoBackend([
        AvoScript(
          payloads: [
            AvoWidgetPayload.listItems(
              listId: 'w',
              listName: 'Wocheneinkauf',
              items: [sampleItem('a', 'Milch'), sampleItem('b', 'Brot')],
            ),
          ],
        ),
      ]);
      await _pump(tester, backend, itemQueue: q);
      await _ask(tester, 'Was steht drauf?');
      expect(find.text('2 open'), findsOneWidget);

      // Offline: the tap waits in the queue, the card shows it checked.
      await tester.tap(find.byType(CheckCircle).first);
      await settle(tester);
      expect(q.writes.map((w) => w.itemId), ['a']);
      expect(find.text('1 open'), findsOneWidget);

      // Online, the server refuses Brot at once: the circle springs back.
      online = true;
      refuseOnly = 'b';
      await tester.tap(find.byType(CheckCircle).at(1));
      await settle(tester);
      expect(find.text('1 open'), findsOneWidget);
    });

    testWidgets('a move with one item dropped without an event (deleted '
        'before it was sent): "1 item not moved", the rest done (G12-B)', (
      tester,
    ) async {
      final q = queue();
      // "b" never left the device (its add waits), so deleting it takes
      // its queue entry back without an event.
      final writes = [
        ItemWrite.update(
          listId: 'w',
          itemId: 'a',
          columns: const {'list_id': 'd'},
        ),
        ItemWrite.add(
          placeholder: sampleItem('b', 'Zahnpasta'),
          request: const {'name': 'Zahnpasta', 'quantity': 1.0},
        ),
      ];
      for (final w in writes) {
        unawaited(q.enqueue(w));
      }
      await tester.pump();
      final backend = FakeAvoBackend([
        AvoScript(
          payloads: [
            AvoWidgetPayload.listChange(
              AvoListChange(
                kind: AvoListChangeKind.moved,
                listId: 'd',
                listName: 'Drogerie',
                fromListName: 'Wocheneinkauf',
                count: 2,
                items: [sampleItem('a', 'Seife'), sampleItem('b', 'Zahnpasta')],
                pendingOffline: true,
                queuedWriteIds: [for (final w in writes) w.id],
                undoOnceSent: () async => AvoUndoResult.undone,
              ),
            ),
          ],
        ),
      ]);
      await _pump(
        tester,
        backend,
        extra: [itemWriteQueueProvider.overrideWithValue(q)],
      );
      await _ask(tester, 'Seife und Zahnpasta in die Drogerie');
      expect(find.text(_pending), findsOneWidget);

      // "b" is deleted before it was sent: its move leaves the queue
      // without an event; "a" still goes out.
      unawaited(q.enqueue(ItemWrite.delete(listId: 'w', itemId: 'b')));
      await tester.pump();
      expect(q.writes.map((w) => w.id), isNot(contains(writes[1].id)));
      online = true;
      unawaited(q.retryAll());
      await settle(tester);
      ProviderScope.containerOf(
        tester.element(find.byType(AvoTabScreen)),
      ).read(avoChatProvider).expireIfStale();
      await settle(tester);
      expect(q.writes, isEmpty);
      expect(find.text('Not saved'), findsNothing);
      expect(find.text(_pending), findsNothing);
      expect(find.text('1 item not moved'), findsOneWidget);
      expect(find.text('Seife'), findsOneWidget);
    });

    testWidgets('gone from the queue before its card came: done, without '
        'undo (sent or refused is unknown, M3)', (tester) async {
      final q = queue();
      final backend = FakeAvoBackend([
        AvoScript(
          payloads: [
            _added(writes: ['already-gone']),
          ],
        ),
      ]);
      await _pump(
        tester,
        backend,
        extra: [itemWriteQueueProvider.overrideWithValue(q)],
      );
      await _ask(tester, 'Milch auf die Liste');
      expect(find.text('1 added'), findsOneWidget);
      expect(find.text(_pending), findsNothing);
      expect(find.text('Not saved'), findsNothing);
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('two cards on one queue entry: both turn done once it is '
        'sent (M1)', (tester) async {
      final (q, write) = await waiting(tester);
      final backend = FakeAvoBackend([
        AvoScript(
          payloads: [
            _added(writes: [write.id]),
            _added(writes: [write.id]),
          ],
        ),
      ]);
      await _pump(
        tester,
        backend,
        extra: [itemWriteQueueProvider.overrideWithValue(q)],
      );
      await _ask(tester, 'Milch auf die Liste');
      expect(find.text(_pending), findsNWidgets(2));

      online = true;
      unawaited(q.retryAll());
      await settle(tester);
      expect(find.text(_pending), findsNothing);
      expect(find.text('Undo'), findsNWidgets(2));
    });

    testWidgets('dropped by the queue without a word (the item was deleted '
        'before it was sent): "Not saved" once the tab shows again (M2)', (
      tester,
    ) async {
      final (q, write) = await waiting(tester);
      final backend = FakeAvoBackend([
        AvoScript(
          payloads: [
            _added(writes: [write.id]),
          ],
        ),
      ]);
      await _pump(
        tester,
        backend,
        extra: [itemWriteQueueProvider.overrideWithValue(q)],
      );
      await _ask(tester, 'Milch auf die Liste');
      expect(find.text(_pending), findsOneWidget);

      // Deleting an add that never left the device takes both back.
      unawaited(q.enqueue(ItemWrite.delete(listId: 'w', itemId: write.itemId)));
      await tester.pump();
      expect(q.writes, isEmpty);

      ProviderScope.containerOf(
        tester.element(find.byType(AvoTabScreen)),
      ).read(avoChatProvider).expireIfStale();
      await settle(tester);
      expect(find.text(_pending), findsNothing);
      expect(find.text('Not saved'), findsOneWidget);
      expect(find.text('Undo'), findsNothing);
    });

    testWidgets('a failed answer while its change still waits: "part is '
        'done", not "saved" (M4)', (tester) async {
      final (q, write) = await waiting(tester);
      final backend = FakeAvoBackend([
        AvoScript(
          payloads: [
            _added(writes: [write.id]),
          ],
          errorCode: 'provider_error',
        ),
      ]);
      await _pump(
        tester,
        backend,
        extra: [itemWriteQueueProvider.overrideWithValue(q)],
      );
      await _ask(tester, 'Milch und Eier drauf');
      expect(find.text(_partly), findsOneWidget);
      expect(find.text(_saved), findsNothing);

      online = true;
      unawaited(q.retryAll());
      await settle(tester);
      expect(find.text(_saved), findsOneWidget);
      expect(find.text(_partly), findsNothing);
    });

    testWidgets('a failed answer whose change was refused: neither "saved" '
        'nor "part is done" (M4)', (tester) async {
      final (q, write) = await waiting(tester);
      final backend = FakeAvoBackend([
        AvoScript(
          payloads: [
            _added(writes: [write.id]),
          ],
          errorCode: 'provider_error',
        ),
      ]);
      await _pump(
        tester,
        backend,
        extra: [itemWriteQueueProvider.overrideWithValue(q)],
      );
      await _ask(tester, 'Milch drauf');

      online = true;
      refuse = const PostgrestException(
        message: 'new row violates row-level security policy',
        code: '42501',
      );
      unawaited(q.retryAll());
      await settle(tester);
      expect(find.text('Not saved'), findsOneWidget);
      expect(find.text(_saved), findsNothing);
      expect(find.text(_partly), findsNothing);
      expect(find.text("Avo can't be reached right now."), findsOneWidget);
    });
  });

  group('a photo Avo could not use (G7, VoiceOver)', () {
    // Every code of the photo error card, meal photo and shopping note.
    const cases = [
      ('no_food_detected', true),
      ('no_items_found', false),
      ('unreadable_image', true),
      ('refused', true),
      ('quota_exceeded', true),
      ('quota_exceeded', false),
      ('ai_disabled', false),
      ('not_signed_in', true),
      ('unauthorized', false),
      ('rate_limited', true),
      ('timeout', false),
      ('network_error', true),
    ];

    Future<String> show(
      WidgetTester tester,
      AvoChat chat,
      AvoPhotoErrorCard card,
    ) async {
      late String spoken;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: AvoDesignScope(
              child: SingleChildScrollView(
                child: Builder(
                  builder: (context) {
                    spoken = avoPhotoErrorAnnouncement(context, card);
                    return avoPhotoErrorSection(
                      context,
                      AvoCardScope(
                        chat: chat,
                        turn: AvoTurn(0, '', DateTime(2026)),
                      ),
                      card,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      return spoken;
    }

    testWidgets('every code: VoiceOver says the text the card shows', (
      tester,
    ) async {
      final chat = AvoChat(FakeAvoBackend());
      addTearDown(chat.dispose);
      for (final (code, meal) in cases) {
        final spoken = await show(
          tester,
          chat,
          AvoPhotoErrorCard(code: code, meal: meal),
        );
        expect(find.text(spoken), findsOneWidget, reason: '$code, $meal');
        expect(spoken, isNot("That didn't work."), reason: code);
      }
      // The general error: its title and the line under it.
      final spoken = await show(
        tester,
        chat,
        const AvoPhotoErrorCard(code: 'provider_error', meal: true),
      );
      expect(find.text("That didn't work."), findsOneWidget);
      expect(find.text("Avo can't be reached right now."), findsOneWidget);
      expect(spoken, "That didn't work. Avo can't be reached right now.");
    });

    testWidgets(
      'the tab announces why a meal photo failed',
      (tester) async {
        final backend = FakeAvoBackend()
          ..mealPhoto = const MealPhotoException('no_food_detected');
        await tester.pumpWidget(
          avoHarness(
            const AvoTabScreen(),
            avoCardOverrides(
              backend: backend,
              photos: FakePhotoSource(photo: kTinyPng),
              screen: const AvoScreenContext(screen: 'calories'),
            ),
          ),
        );
        await settle(tester);
        tester.takeAnnouncements();
        await tester.tap(find.bySemanticsLabel('Add photo'));
        await settle(tester);
        await tester.tap(find.text('Choose photo'));
        await settle(tester);
        expect(
          find.text("I can't see any food in this photo."),
          findsOneWidget,
        );
        final spoken = tester.takeAnnouncements().map((a) => a.message);
        expect(spoken, contains("Avo: I can't see any food in this photo."));
        expect(spoken, isNot(contains("Avo: That didn't work.")));
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  });

  group('postcode (G7, Teil A 3)', () {
    testWidgets('the setting is named like its screen', (tester) async {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      expect(avoSettingName(context, 'zip_code'), 'Postcode');
      final head = avoRecordHead(
        context,
        const AvoSettingRecord(
          tool: 'update_setting',
          key: 'zip_code',
          value: '89073',
          previous: '10115',
        ),
      );
      expect(head.title, 'Postcode');
      expect(AppTranslations.get('offer_region_title', 'de'), 'Postleitzahl');
      expect(AppTranslations.get('offer_region_title', 'en'), 'Postcode');
    });
  });

  test('a waiting change follows its queue entry (model)', () {
    final waiting = AvoListChange(
      kind: AvoListChangeKind.added,
      listId: 'w',
      listName: 'Wocheneinkauf',
      count: 1,
      items: [
        ShoppingItemModel(
          id: 'local-1',
          listId: 'w',
          name: 'Milch',
          createdAt: kNow,
          updatedAt: kNow,
        ),
      ],
      pendingOffline: true,
      queuedWriteIds: const ['q1'],
      undoOnceSent: () async => AvoUndoResult.undone,
    );
    expect(waiting.undo, isNull);
    expect(waiting.sent().undo, isNotNull);
    expect(waiting.sent().items.single.id, 'local-1');
    expect(waiting.refused().notSaved, isTrue);
  });

  test('partly refused: a move or check-off keeps what went through, other '
      'kinds are not saved (model, G12-B)', () {
    AvoListChange change(AvoListChangeKind kind) => AvoListChange(
      kind: kind,
      listId: 'd',
      listName: 'Drogerie',
      count: 3,
      items: [
        sampleItem('a', 'Seife'),
        sampleItem('b', 'Zahnpasta'),
        sampleItem('c', 'Duschgel'),
      ],
      pendingOffline: true,
      queuedWriteIds: const ['q1', 'q2', 'q3'],
      undoOnceSent: () async => AvoUndoResult.undone,
    );
    final moved = change(AvoListChangeKind.moved).partlyRefused({'b'});
    expect(moved.count, 2);
    expect(moved.failedCount, 1);
    expect(moved.items.map((i) => i.id), ['a', 'c']);
    expect(moved.notSaved, isFalse);
    expect(moved.pendingOffline, isFalse);
    expect(moved.undo, isNull);
    expect(moved.retryFailed, isNull);

    final all = change(AvoListChangeKind.moved).partlyRefused({'a', 'b', 'c'});
    expect(all.notSaved, isTrue);
    final checked = change(AvoListChangeKind.checked).partlyRefused({'b'});
    expect(checked.notSaved, isFalse);
    expect(checked.count, 2);
    expect(checked.failedCount, 1);
    expect(checked.undo, isNull);
    expect(
      change(AvoListChangeKind.unchecked).partlyRefused({'b'}).failedCount,
      1,
    );
    expect(
      change(AvoListChangeKind.updated).partlyRefused({'b'}).notSaved,
      isTrue,
    );
    expect(
      change(AvoListChangeKind.added).partlyRefused({'b'}).notSaved,
      isTrue,
    );
  });
}
