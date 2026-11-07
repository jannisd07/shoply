import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/presentation/widgets/design/avatar.dart';

import '../../../layout/layout_matrix.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  LayoutCase layout = const LayoutCase(width: 390, scale: 1),
}) async {
  await loadLayoutFonts();
  tester.view.physicalSize = Size(layout.width * 3, kLayoutHeight * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(layoutHarness(layout, Center(child: child)));
}

ShapeDecoration _decorationOf(WidgetTester tester, Finder avatar) =>
    tester
            .widget<DecoratedBox>(
              find.descendant(of: avatar, matching: find.byType(DecoratedBox)),
            )
            .decoration
        as ShapeDecoration;

void main() {
  group('Avatar', () {
    testWidgets('initial: tint letter on tintSoft by default', (tester) async {
      await _pump(tester, const Avatar(name: 'lena'));
      expect(find.text('L'), findsOneWidget);
      expect(tester.getSize(find.byType(Avatar)), const Size(28, 28));
      final decoration = _decorationOf(tester, find.byType(Avatar));
      expect(decoration.color, AvoColors.light.tintSoft);
      expect(
        tester.widget<Text>(find.text('L')).style!.color,
        AvoColors.light.tint,
      );
    });

    testWidgets('member colour: white letter on the colour', (tester) async {
      const purple = Color(0xFF5E5CE6);
      await _pump(tester, const Avatar(name: 'Mia', color: purple, size: 36));
      final decoration = _decorationOf(tester, find.byType(Avatar));
      expect(decoration.color, purple);
      expect(
        tester.widget<Text>(find.text('M')).style!.color,
        AvoColors.light.onTint,
      );
      expect(tester.getSize(find.byType(Avatar)), const Size(36, 36));
    });

    testWidgets('ring: 2 pt outside in surface, or the given colour', (
      tester,
    ) async {
      await _pump(
        tester,
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Avatar(name: 'Jannis', ring: true),
            Builder(
              builder: (context) => Avatar(
                name: 'Lena',
                ring: true,
                ringColor: context.colors.background,
              ),
            ),
          ],
        ),
      );
      final first = _decorationOf(tester, find.byType(Avatar).first);
      final side = (first.shape as CircleBorder).side;
      expect(side.width, 2);
      expect(side.color, AvoColors.light.surface);
      expect(side.strokeAlign, BorderSide.strokeAlignOutside);
      final second = _decorationOf(tester, find.byType(Avatar).last);
      expect(
        (second.shape as CircleBorder).side.color,
        AvoColors.light.background,
      );
    });

    testWidgets('the letter keeps its size at large text sizes', (
      tester,
    ) async {
      await _pump(
        tester,
        const Avatar(name: 'Lena'),
        layout: const LayoutCase(width: 390, scale: 3.1),
      );
      expect(tester.getSize(find.byType(Avatar)), const Size(28, 28));
      final letter = tester.getRect(find.text('L'));
      expect(letter.height, lessThanOrEqualTo(28));
    });

    test('initialOf takes the first character, upper case', () {
      expect(Avatar.initialOf('lena'), 'L');
      expect(Avatar.initialOf('  Özge'), 'Ö');
      expect(Avatar.initialOf(''), '');
    });

    testWidgets('decorative for VoiceOver', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, const Avatar(name: 'Lena'));
      expect(find.bySemanticsLabel('L'), findsNothing);
      handle.dispose();
    });
  });

  group('AvatarStack', () {
    testWidgets('overlaps 6 pt with rings, +n after max', (tester) async {
      await _pump(
        tester,
        const AvatarStack(names: ['Jannis', 'Lena', 'Mia', 'Ole', 'Pia']),
      );
      final avatars = find.byType(Avatar);
      expect(avatars, findsNWidgets(3));
      final a = tester.getRect(avatars.at(0));
      final b = tester.getRect(avatars.at(1));
      expect(a.size, const Size(24, 24));
      expect(b.left - a.left, 18);
      expect(find.text('+2'), findsOneWidget);
      // 4 circles: 24 + 3 × 18.
      expect(tester.getSize(find.byType(AvatarStack)).width, 24 + 3 * 18);
      for (final avatar in tester.widgetList<Avatar>(avatars)) {
        expect(avatar.ring, isTrue);
      }
    });

    testWidgets('VoiceOver reads the given label only', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(
        tester,
        const AvatarStack(
          names: ['Jannis', 'Lena', 'Mia'],
          semanticLabel: 'Geteilt mit Jannis, Lena und Mia',
        ),
      );
      expect(
        find.bySemanticsLabel('Geteilt mit Jannis, Lena und Mia'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('J'), findsNothing);
      handle.dispose();
    });

    testWidgets('empty list renders nothing', (tester) async {
      await _pump(tester, const AvatarStack(names: []));
      expect(find.byType(Avatar), findsNothing);
    });
  });

  group('PresenceDot', () {
    testWidgets('pulses once when it appears, then rests', (tester) async {
      await _pump(tester, const PresenceDot());
      expect(tester.getSize(find.byType(PresenceDot)), const Size(9, 9));
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);
      // Rebuilding does not pulse again.
      await _pump(tester, const PresenceDot(ringColor: Color(0xFFFFFFFF)));
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('Reduce Motion: no pulse', (tester) async {
      await _pump(
        tester,
        const PresenceDot(),
        layout: const LayoutCase(width: 390, scale: 1, reduceMotion: true),
      );
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('decorative for VoiceOver', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, const PresenceDot());
      final node = tester.getSemantics(find.byType(PresenceDot));
      expect(node.label, isEmpty);
      handle.dispose();
    });
  });

  layoutMatrix(
    'Avatar, AvatarStack, PresenceDot',
    (context) => Padding(
      padding: const EdgeInsets.all(AvoSpacing.screen),
      child: Wrap(
        spacing: AvoSpacing.s,
        runSpacing: AvoSpacing.s,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Avatar(name: 'Lena', size: 20),
          const Avatar(name: 'Jannis', color: Color(0xFF0062CC)),
          const Avatar(name: 'Mia', size: 36),
          const Avatar(name: 'Özge Laktosefreie', size: 64),
          const AvatarStack(
            names: ['Jannis', 'Lena', 'Mia', 'Ole', 'Pia', 'Ute'],
            semanticLabel: 'Geteilt mit 6 Personen',
          ),
          Stack(
            clipBehavior: Clip.none,
            children: [
              const Avatar(name: 'Lena', size: 24),
              const PositionedDirectional(
                end: -2,
                bottom: -2,
                child: PresenceDot(),
              ),
            ],
          ),
          Text(
            'Lena kauft gerade mit ein',
            style: context.text(AvoTextStyle.subhead),
          ),
        ],
      ),
    ),
  );
}
