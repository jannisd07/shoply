// F5 fixes in Avo's messages and cards: the incremental parse of a streamed
// answer, the long-press menu at the finger, "Teilen", the spring curve and
// the selection haptic of a choice.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_choice_card.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_message_text.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_user_bubble.dart';

const _screen = Size(390, 844);

Widget _host(Widget child) => MediaQuery(
  data: const MediaQueryData(size: _screen),
  child: MaterialApp(
    home: AvoDesignScope(
      child: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: SingleChildScrollView(
            child: SizedBox(width: double.infinity, child: child),
          ),
        ),
      ),
    ),
  ),
);

/// Blocks as plain strings: records with a List inside only compare by
/// identity, so the characters are joined first.
List<String> _shape(List<AvoTextBlock> blocks) => [
  for (final b in blocks)
    '${b.bullet ? '•' : '¶'}${b.chars.map((c) => '${c.$1}:${c.$2}').join('|')}',
];

void main() {
  group('parseAvoTextFrom (P2-6)', () {
    const answer =
        'Hier ist dein Plan:\n\n'
        '## Montag\n'
        'Pasta mit **Tomaten**\nund Salat\n'
        '- Nudeln\n'
        '* Tomaten\n'
        '-\n'
        '- Basilikum\n\n'
        'Guten Appetit!';

    test('resuming at stableEnd gives the same blocks as a full parse', () {
      // Stream the answer character by character like the widget does:
      // keep the stable blocks, parse only the rest again.
      var stable = <AvoTextBlock>[];
      var stableEnd = 0;
      for (var n = 1; n <= answer.length; n++) {
        final source = answer.substring(0, n);
        final tail = parseAvoTextFrom(source, stableEnd);
        final blocks = [...stable, ...tail.blocks];
        expect(
          _shape(blocks),
          _shape(parseAvoText(source)),
          reason: 'prefix of length $n',
        );
        stable = [...stable, ...tail.blocks.take(tail.stableCount)];
        stableEnd = tail.stableEnd;
      }
      expect(stable, isNotEmpty);
    });

    test('a line that may still become a bullet is never stable', () {
      final parse = parseAvoTextFrom('Absatz\n\n-', 0);
      // "-" alone is a paragraph now, "- x" would be a bullet: the parse
      // resumes at its line, not after it.
      expect(parse.stableEnd, 'Absatz\n\n'.length);
      expect(parse.stableCount, 1);
    });
  });

  group('AvoMessageText', () {
    testWidgets('finished paragraphs stay static while new words fade', (
      tester,
    ) async {
      final text = ValueNotifier('Erster Absatz.');
      await tester.pumpWidget(_host(AvoMessageText(text: text)));
      text.value = 'Erster Absatz.\n\nZweiter';
      await tester.pump(const Duration(milliseconds: 40));
      final fading = find.descendant(
        of: find.byType(AvoMessageText),
        matching: find.byType(AnimatedBuilder),
      );
      final first = find.text('Erster Absatz.');
      final second = find.text('Zweiter');
      expect(first, findsOneWidget);
      expect(second, findsOneWidget);
      // Only the new paragraph follows the fade.
      expect(fading, findsOneWidget);
      expect(find.descendant(of: fading, matching: second), findsOneWidget);
      expect(find.descendant(of: fading, matching: first), findsNothing);
      await tester.pumpAndSettle();
      // Once the fade is over the new paragraph is static, too.
      expect(fading, findsNothing);
      expect(second, findsOneWidget);
    });

    testWidgets('long answer: the menu opens at the finger, on screen', (
      tester,
    ) async {
      final long = List.generate(
        60,
        (i) => 'Absatz $i mit etwas mehr Text, damit es umbricht.',
      ).join('\n\n');
      await tester.pumpWidget(_host(AvoMessageText(text: ValueNotifier(long))));
      const finger = Offset(200, 420);
      await tester.longPressAt(finger);
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Share'), findsOneWidget);
      final copy = tester.getRect(find.text('Copy'));
      expect(copy.top, greaterThanOrEqualTo(0));
      expect(copy.bottom, lessThanOrEqualTo(_screen.height));
      // Next to the finger, not at the far end of the answer.
      expect((copy.center.dy - finger.dy).abs(), lessThan(_screen.height / 2));
    });

    testWidgets('short bubble: copy and edit from a long press', (
      tester,
    ) async {
      var edited = 0;
      await tester.pumpWidget(
        _host(AvoUserBubble(text: 'Milch drauf', onEdit: () => edited++)),
      );
      await tester.longPress(find.text('Milch drauf'));
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsOneWidget);
      await tester.tap(find.text('Edit and resend'));
      await tester.pumpAndSettle();
      expect(edited, 1);
    });
  });

  group('AvoMotion.standardCurve (P3-19/20/21)', () {
    test('runs from 0 to 1 without overshoot', () {
      const curve = AvoMotion.standardCurve;
      expect(curve.transform(0), 0);
      expect(curve.transform(1), 1);
      var last = 0.0;
      for (var i = 1; i < 100; i++) {
        final v = curve.transform(i / 100);
        expect(v, greaterThanOrEqualTo(last));
        expect(v, lessThanOrEqualTo(1));
        last = v;
      }
      // A spring leads: most of the way is done early.
      expect(curve.transform(0.5), greaterThan(0.9));
    });
  });

  testWidgets('choosing an answer clicks (P3-24)', (tester) async {
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    String? chosen;
    await tester.pumpWidget(
      _host(
        AvoChoiceCard(
          options: const [
            AvoChoiceOption(id: 'a', title: 'Wocheneinkauf'),
            AvoChoiceOption(id: 'b', title: 'Party'),
          ],
          onSelect: (id) => chosen = id,
        ),
      ),
    );
    await tester.tap(find.text('Party'));
    await tester.pumpAndSettle();
    expect(chosen, 'b');
    expect(haptics, ['HapticFeedbackType.selectionClick']);
  });
}
