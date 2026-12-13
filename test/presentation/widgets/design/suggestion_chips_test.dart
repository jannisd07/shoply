import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/presentation/widgets/common/liquid_glass_container.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/glass_surface.dart';
import 'package:shoply/presentation/widgets/design/suggestion_chips.dart';

import '../../../layout/layout_matrix.dart';

const _rowLabel = 'Vorschläge';

/// A chip that adds an item ([adds]: VoiceOver reads "… hinzugefügt" once
/// tapped), identified by its label unless [id] says otherwise.
SuggestionChipData _chip(
  String label, {
  String? id,
  VoidCallback? onTap,
  VoidCallback? onLongPress,
  bool primary = false,
  String? badge,
  bool adds = true,
}) => SuggestionChipData(
  id: id ?? label,
  label: label,
  semanticLabel: '$label hinzufügen',
  addedSemanticLabel: adds ? '$label hinzugefügt' : null,
  onTap: onTap ?? () {},
  onLongPress: onLongPress,
  primary: primary,
  badge: badge,
);

/// The row as the composer places it: 16 pt screen margin, some room above
/// for the badge.
Widget _frame(List<SuggestionChipData> chips, {Object? releaseKey}) => Align(
  alignment: Alignment.topCenter,
  child: Padding(
    padding: const EdgeInsets.fromLTRB(
      AvoSpacing.screen,
      AvoSpacing.xxl,
      AvoSpacing.screen,
      0,
    ),
    child: SuggestionChipRow(
      chips: chips,
      semanticLabel: _rowLabel,
      releaseKey: releaseKey,
    ),
  ),
);

Future<void> _pump(
  WidgetTester tester,
  List<SuggestionChipData> chips, {
  LayoutCase layout = const LayoutCase(width: 390, scale: 1),
  bool settle = true,
}) async {
  await loadLayoutFonts();
  tester.view.physicalSize = Size(layout.width * 3, kLayoutHeight * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(layoutHarness(layout, _frame(chips)));
  if (settle) await tester.pumpAndSettle();
}

Finder _surfaceOf(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(GlassSurface));

/// A chip's place in the row, by its id.
Finder _slot(String id) => find.byKey(ValueKey<String>(id));

/// The appearance fade of a chip: the outermost Opacity inside it.
double _appearOpacity(WidgetTester tester, String id) => tester
    .widget<Opacity>(
      find.descendant(of: _slot(id), matching: find.byType(Opacity)).first,
    )
    .opacity;

/// The leading glyph of the chip [label].
AvoIconData _glyphOf(WidgetTester tester, String label) => tester
    .widget<AvoIcon>(
      find.descendant(of: _surfaceOf(label), matching: find.byType(AvoIcon)),
    )
    .icon;

/// The press state of the chip [label] (lives as long as its element).
State _pressOf(WidgetTester tester, String label) => tester.state(
  find.ancestor(of: find.text(label), matching: find.byType(PressableScale)),
);

/// Longer than the row's rest after a tap (about 0.7 s).
const _pastRest = Duration(seconds: 1);

/// Stands in for the composer: a tap adds the chip's item, and the item
/// leaves the suggestions at once (it is open on the list now). [type]
/// switches to the chips of typed text, like the first key.
class _Host extends StatefulWidget {
  const _Host({super.key, required this.names, required this.added});

  final List<String> names;
  final List<String> added;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late List<SuggestionChipData> _chips = [
    for (final name in widget.names) _dropping(name),
  ];
  int _typed = 0;

  SuggestionChipData _dropping(String name) => _chip(
    name,
    onTap: () {
      widget.added.add(name);
      drop(name);
    },
  );

  /// The list loses [name] without a tap on it (another add, a sync).
  void drop(String name) => setState(
    () => _chips = [
      for (final c in _chips)
        if (c.id != name) c,
    ],
  );

  /// The person typed [text]: the typed chip first, then the rest.
  void type(String text) => setState(() {
    _typed++;
    _chips = [
      _chip(text, id: 'typed', primary: true),
      for (final c in _chips)
        if (c.id != 'typed') c,
    ];
  });

  @override
  Widget build(BuildContext context) => _frame(_chips, releaseKey: _typed);
}

const _names = ['Brot', 'Eier', 'Milch', 'Butter', 'Tee'];

Future<GlobalKey<_HostState>> _pumpHost(
  WidgetTester tester,
  List<String> added, {
  LayoutCase layout = const LayoutCase(width: 390, scale: 1),
}) async {
  await loadLayoutFonts();
  tester.view.physicalSize = Size(layout.width * 3, kLayoutHeight * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final key = GlobalKey<_HostState>();
  await tester.pumpWidget(
    layoutHarness(layout, _Host(key: key, names: _names, added: added)),
  );
  await tester.pumpAndSettle();
  return key;
}

const _many = [
  'Milch',
  'Brot',
  'Butter',
  'Bananen',
  'Joghurt',
  'Haferflocken',
  'Tomaten',
  'Paprika',
  'Mineralwasser',
];

void main() {
  group('SuggestionChipRow', () {
    testWidgets('shows each label after a plus glyph, in order', (
      tester,
    ) async {
      await _pump(tester, [_chip('Ei'), _chip('Tee'), _chip('Reis')]);

      for (final label in ['Ei', 'Tee', 'Reis']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.byType(GlassSurface), findsNWidgets(3));
      expect(find.byType(AvoIcon), findsNWidgets(3));
      expect(
        tester.widget<AvoIcon>(find.byType(AvoIcon).first).icon,
        AvoIcons.plus,
      );
      final xs = [
        for (final label in ['Ei', 'Tee', 'Reis'])
          tester.getRect(_surfaceOf(label)).left,
      ];
      expect(xs, orderedEquals([...xs]..sort()));
      // Start-aligned at the margin, 8 pt apart.
      expect(xs.first, AvoSpacing.screen);
      expect(
        tester.getRect(_surfaceOf('Tee')).left -
            tester.getRect(_surfaceOf('Ei')).right,
        closeTo(AvoSpacing.s, 0.01),
      );
      for (final label in ['Ei', 'Tee', 'Reis']) {
        expect(
          tester.getSize(_surfaceOf(label)).height,
          greaterThanOrEqualTo(AvoSizes.hitTarget),
        );
      }
    });

    testWidgets('tap calls onTap; long press calls onLongPress only', (
      tester,
    ) async {
      final calls = <String>[];
      await _pump(tester, [
        _chip(
          'Gurke',
          onTap: () => calls.add('tap'),
          onLongPress: () => calls.add('long'),
        ),
        _chip('Tee', onTap: () => calls.add('tee')),
      ]);

      await tester.tap(find.text('Gurke'));
      await tester.pumpAndSettle();
      expect(calls, ['tap']);
      // Shown as added until the taps rest; then it is a chip again (the
      // parent still offers it).
      await tester.pump(_pastRest);
      await tester.pumpAndSettle();

      await tester.longPress(find.text('Gurke'));
      await tester.pumpAndSettle();
      expect(calls, ['tap', 'long']);

      await tester.tap(find.text('Tee'));
      await tester.pumpAndSettle();
      expect(calls, ['tap', 'long', 'tee']);
    });

    testWidgets('pressing scales the chip on touch down', (tester) async {
      await _pump(tester, [_chip('Gurke')]);

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Gurke')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final scale = tester
          .widget<Transform>(
            find
                .descendant(
                  of: find.byType(PressableScale),
                  matching: find.byType(Transform),
                )
                .first,
          )
          .transform
          .storage[0];
      expect(scale, closeTo(AvoMotion.pressedScale, 0.002));
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('drops chips that do not fit at 320 pt and keeps the order', (
      tester,
    ) async {
      await _pump(tester, [
        for (final l in _many) _chip(l),
      ], layout: const LayoutCase(width: 320, scale: 1));

      expect(tester.takeException(), isNull);
      final shown = [
        for (final l in _many)
          if (find.text(l).evaluate().isNotEmpty) l,
      ];
      expect(shown, isNotEmpty);
      expect(shown.length, lessThan(_many.length));
      expect(shown, _many.take(shown.length).toList(), reason: 'a prefix');

      // Every shown chip lies completely inside the row.
      final row = tester.getRect(find.byType(SuggestionChipRow));
      expect(row.width, 320 - 2 * AvoSpacing.screen);
      for (final l in shown) {
        final chip = tester.getRect(_surfaceOf(l));
        expect(chip.left, greaterThanOrEqualTo(row.left - 0.01));
        expect(chip.right, lessThanOrEqualTo(row.right + 0.01));
      }

      // A wider phone shows at least as many.
      await _pump(tester, [
        for (final l in _many) _chip(l),
      ], layout: const LayoutCase(width: 440, scale: 1));
      final wide = _many.where((l) => find.text(l).evaluate().isNotEmpty);
      expect(wide.length, greaterThanOrEqualTo(shown.length));
    });

    testWidgets('a lone chip that does not fit wraps at full width', (
      tester,
    ) async {
      const long = 'Laktosefreie Bio-Vollmilch aus der Region, 3,8 % Fett';
      await _pump(tester, [
        _chip(long, primary: true),
        _chip('Milch'),
      ], layout: const LayoutCase(width: 320, scale: 1));

      expect(tester.takeException(), isNull);
      expect(find.text(long), findsOneWidget);
      expect(find.text('Milch'), findsNothing);
      final row = tester.getRect(find.byType(SuggestionChipRow));
      expect(tester.getSize(_surfaceOf(long)).width, closeTo(row.width, 0.01));
      final line = AvoTypography.forFactor(1).lineHeightOf(AvoTextStyle.body);
      expect(tester.getSize(find.text(long)).height, greaterThan(line * 1.5));
      expect(tester.getSize(_surfaceOf(long)).height, greaterThan(line * 2));
      expect(tester.widget<Text>(find.text(long)).maxLines, 2);
      expectNoClippedText(tester);
    });

    testWidgets('the primary chip is tinted glass with on-tint content', (
      tester,
    ) async {
      await _pump(tester, [_chip('Gurke', primary: true), _chip('Saft')]);

      expect(tester.widget<GlassSurface>(_surfaceOf('Gurke')).tinted, isTrue);
      expect(tester.widget<GlassSurface>(_surfaceOf('Saft')).tinted, isFalse);
      expect(
        tester.widget<Text>(find.text('Gurke')).style!.color,
        AvoColors.light.onTint,
      );
      expect(
        tester.widget<Text>(find.text('Saft')).style!.color,
        AvoColors.light.label,
      );
      final glyph = find.descendant(
        of: _surfaceOf('Gurke'),
        matching: find.byType(AvoIcon),
      );
      expect(tester.widget<AvoIcon>(glyph).color, AvoColors.light.onTint);
    });

    testWidgets('badge sits on the top trailing corner, size unchanged', (
      tester,
    ) async {
      await _pump(tester, [_chip('Gurke', primary: true), _chip('Tee')]);
      final rowSize = tester.getSize(find.byType(SuggestionChipRow));
      final chipBefore = tester.getRect(_surfaceOf('Gurke'));
      final teeBefore = tester.getRect(_surfaceOf('Tee'));

      await _pump(tester, [
        _chip('Gurke', primary: true, badge: '0,79 €'),
        _chip('Tee'),
      ]);

      expect(find.text('0,79 €'), findsOneWidget);
      expect(tester.getSize(find.byType(SuggestionChipRow)), rowSize);
      final chip = tester.getRect(_surfaceOf('Gurke'));
      expect(chip, chipBefore);
      expect(tester.getRect(_surfaceOf('Tee')), teeBefore);

      final pill = tester.getRect(
        find
            .ancestor(
              of: find.text('0,79 €'),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      expect(pill.top, lessThan(chip.top), reason: 'pokes out at the top');
      expect(pill.bottom, greaterThan(chip.top), reason: 'overlaps the edge');
      expect(pill.right, greaterThan(chip.right), reason: 'trailing corner');
      final badgeText = tester.widget<Text>(find.text('0,79 €'));
      expect(badgeText.style!.color, AvoColors.light.tint);
      expect(badgeText.style!.fontFeatures, isNotEmpty, reason: 'tabular');
      expectNoClippedText(tester);
    });

    testWidgets('semantics: a named container of labelled buttons', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, [
        _chip('Gurke', primary: true, badge: '0,79 €', onLongPress: () {}),
        _chip('Ei'),
      ]);

      expect(find.bySemanticsLabel(_rowLabel), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Gurke hinzufügen, 0,79 €')),
        isSemantics(
          label: 'Gurke hinzufügen, 0,79 €',
          isButton: true,
          hasTapAction: true,
          hasLongPressAction: true,
        ),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Ei hinzufügen')),
        isSemantics(
          isButton: true,
          hasTapAction: true,
          hasLongPressAction: false,
        ),
      );
      // The visible text is read once, through the button label.
      expect(find.bySemanticsLabel('Gurke'), findsNothing);
      expect(find.bySemanticsLabel('0,79 €'), findsNothing);
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('VoiceOver lists the long press as a named action', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final calls = <String>[];
      await _pump(tester, [
        SuggestionChipData(
          id: 'Gurke',
          label: 'Gurke',
          semanticLabel: 'Gurke hinzufügen',
          onTap: () => calls.add('tap'),
          onLongPress: () => calls.add('long'),
          longPressLabel: 'Angebot zeigen',
        ),
        // A long press without a label: no named action.
        _chip('Tee', onLongPress: () {}),
        // A label without a long press: nothing to offer.
        SuggestionChipData(
          id: 'Ei',
          label: 'Ei',
          semanticLabel: 'Ei hinzufügen',
          onTap: () {},
          longPressLabel: 'Angebot zeigen',
        ),
      ]);

      List<String> actionsOf(String label) => [
        for (final id
            in tester
                    .getSemantics(find.bySemanticsLabel(label))
                    .getSemanticsData()
                    .customSemanticsActionIds ??
                const <int>[])
          CustomSemanticsAction.getAction(id)!.label!,
      ];
      expect(actionsOf('Gurke hinzufügen'), ['Angebot zeigen']);
      expect(actionsOf('Tee hinzufügen'), isEmpty);
      expect(actionsOf('Ei hinzufügen'), isEmpty);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Gurke hinzufügen')),
        isSemantics(hasTapAction: true, hasLongPressAction: true),
      );

      final node = tester.getSemantics(
        find.bySemanticsLabel('Gurke hinzufügen'),
      );
      node.owner!.performAction(
        node.id,
        SemanticsAction.customAction,
        CustomSemanticsAction.getIdentifier(
          const CustomSemanticsAction(label: 'Angebot zeigen'),
        ),
      );
      await tester.pumpAndSettle();
      expect(calls, ['long']);
      handle.dispose();
    });

    testWidgets('VoiceOver reads the spoken price instead of the badge', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, [
        SuggestionChipData(
          id: 'Milch',
          label: 'Milch',
          semanticLabel: 'Milch hinzufügen',
          onTap: () {},
          primary: true,
          badge: '0,99 €',
          semanticBadge: 'im Angebot 0,99 Euro',
        ),
      ]);
      expect(
        find.bySemanticsLabel('Milch hinzufügen, im Angebot 0,99 Euro'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp('0,99 €')), findsNothing);
      handle.dispose();
    });

    testWidgets('an empty list renders nothing', (tester) async {
      await _pump(tester, const []);

      expect(tester.getSize(find.byType(SuggestionChipRow)), Size.zero);
      expect(find.byType(GlassSurface), findsNothing);
    });

    testWidgets('typing keeps the typed chip (same id); only a new chip '
        'fades in', (tester) async {
      await _pump(tester, [_chip('G', id: 'typed', primary: true)]);
      final typed = tester.state(
        find.descendant(
          of: _slot('typed'),
          matching: find.byType(PressableScale),
        ),
      );

      await _pump(tester, [
        _chip('Gu', id: 'typed', primary: true),
      ], settle: false);
      expect(
        tester.state(
          find.descendant(
            of: _slot('typed'),
            matching: find.byType(PressableScale),
          ),
        ),
        same(typed),
        reason: 'keyed by id, not by text',
      );
      expect(_appearOpacity(tester, 'typed'), 1);

      await _pump(tester, [
        _chip('Gur', id: 'typed', primary: true),
        _chip('Gurke'),
      ], settle: false);
      expect(_appearOpacity(tester, 'typed'), 1, reason: 'no re-appearance');
      expect(_appearOpacity(tester, 'Gurke'), lessThan(1), reason: 'new chip');

      await tester.pumpAndSettle();
      expect(_appearOpacity(tester, 'Gurke'), 1);
      final transforms = find.descendant(
        of: find.byType(SuggestionChipRow),
        matching: find.byType(Transform),
      );
      for (final e in transforms.evaluate()) {
        expect((e.widget as Transform).transform.storage[0], 1);
      }
    });

    testWidgets('Reduce Motion: new chips only fade', (tester) async {
      await _pump(
        tester,
        [_chip('Gurke', primary: true), _chip('Tee')],
        layout: const LayoutCase(width: 390, scale: 1, reduceMotion: true),
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 80));

      final opacity = _appearOpacity(tester, 'Gurke');
      expect(opacity, greaterThan(0));
      expect(opacity, lessThan(1));
      final transforms = find.descendant(
        of: find.byType(SuggestionChipRow),
        matching: find.byType(Transform),
      );
      for (final e in transforms.evaluate()) {
        expect((e.widget as Transform).transform.storage[0], 1);
      }
      await tester.pumpAndSettle();
      expect(_appearOpacity(tester, 'Gurke'), 1);
    });

    testWidgets('Reduce Transparency: opaque surfaces', (tester) async {
      await _pump(tester, [
        _chip('Gurke', primary: true),
        _chip('Tee'),
      ], layout: const LayoutCase(width: 390, scale: 1, highContrast: true));

      ShapeDecoration decorationOf(String label) =>
          tester
                  .widget<DecoratedBox>(
                    find
                        .descendant(
                          of: _surfaceOf(label),
                          matching: find.byType(DecoratedBox),
                        )
                        .first,
                  )
                  .decoration
              as ShapeDecoration;
      expect(decorationOf('Gurke').color!.a, 1.0);
      expect(decorationOf('Tee').color!.a, 1.0);
    });

    testWidgets(
      'on iOS each chip is native glass, kept while typing',
      (tester) async {
        await _pump(tester, [
          _chip('G', id: 'typed', primary: true),
          _chip('Gurke'),
        ]);
        expect(tester.takeException(), isNull);
        expect(find.byType(LiquidGlassContainer), findsNWidgets(2));
        final glass = tester.element(find.byType(LiquidGlassContainer).first);

        await _pump(tester, [
          _chip('Gu', id: 'typed', primary: true),
          _chip('Gurke'),
        ]);
        expect(
          tester.element(find.byType(LiquidGlassContainer).first),
          same(glass),
        );
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  });

  // Review 2026-12-13 (Funde, row 2): a tap drops the chip from the parent's
  // list at once; the chips behind it must not slide under the finger.
  group('SuggestionChipRow while tapping', () {
    testWidgets('a second finger down in the same frame adds the chip under '
        'it', (tester) async {
      final added = <String>[];
      await _pumpHost(tester, added);
      final brot = tester.getCenter(find.text('Brot'));
      final eier = tester.getCenter(find.text('Eier'));

      await tester.tapAt(brot);
      // Down before the frame in which the parent drops "Brot".
      final second = await tester.startGesture(eier);
      await tester.pump();
      await second.up();
      await tester.pump();

      expect(added, ['Brot', 'Eier']);
    });

    testWidgets('a tap in the next frame adds the chip under it', (
      tester,
    ) async {
      final added = <String>[];
      await _pumpHost(tester, added);
      final brot = tester.getCenter(find.text('Brot'));
      final eier = tester.getCenter(find.text('Eier'));
      final milch = tester.getCenter(find.text('Milch'));

      await tester.tapAt(brot);
      await tester.pump();
      await tester.tapAt(eier);
      await tester.pump();
      await tester.tapAt(milch);
      await tester.pump();

      expect(added, ['Brot', 'Eier', 'Milch']);
    });

    testWidgets('the tapped chip turns into "added" and ignores a second '
        'tap; nothing moves', (tester) async {
      final added = <String>[];
      await _pumpHost(tester, added);
      // The chips that fit at 390 pt.
      const shown = ['Brot', 'Eier', 'Milch'];
      final before = {for (final n in shown) n: tester.getRect(_surfaceOf(n))};

      await tester.tap(find.text('Brot'));
      await tester.pump();
      expect(find.text('Brot'), findsOneWidget, reason: 'held in place');
      expect(_glyphOf(tester, 'Brot'), AvoIcons.check);
      expect(_glyphOf(tester, 'Eier'), AvoIcons.plus);
      for (final n in shown) {
        expect(tester.getRect(_surfaceOf(n)), before[n], reason: n);
      }

      final again = await tester.startGesture(
        tester.getCenter(find.text('Brot')),
      );
      await tester.pump(const Duration(milliseconds: 300));
      final press = tester
          .widget<Transform>(
            find
                .descendant(
                  of: find.ancestor(
                    of: find.text('Brot'),
                    matching: find.byType(PressableScale),
                  ),
                  matching: find.byType(Transform),
                )
                .first,
          )
          .transform
          .storage[0];
      expect(press, 1, reason: 'an added chip does not press');
      await again.up();
      await tester.pump();
      expect(added, ['Brot'], reason: 'an added chip is inert');
    });

    testWidgets('a press stays with its chip when the list changes under it', (
      tester,
    ) async {
      final added = <String>[];
      final host = await _pumpHost(tester, added);
      final eier = _pressOf(tester, 'Eier');

      final finger = await tester.startGesture(
        tester.getCenter(find.text('Eier')),
      );
      // Another add (no tap here) removes "Brot" meanwhile.
      host.currentState!.drop('Brot');
      await tester.pump();
      expect(_pressOf(tester, 'Eier'), same(eier), reason: 'keyed by id');
      await finger.up();
      await tester.pump();

      expect(added, ['Eier']);
    });

    testWidgets('after a rest without taps the row moves to the new list; '
        'each tap restarts the rest', (tester) async {
      final added = <String>[];
      await _pumpHost(tester, added);
      final milch = _pressOf(tester, 'Milch');
      final milchBefore = tester.getRect(_surfaceOf('Milch')).left;

      await tester.tap(find.text('Brot'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Eier'));
      await tester.pump(const Duration(milliseconds: 400));
      // 0.8 s after "Brot", 0.4 s after "Eier": still held.
      expect(find.text('Brot'), findsOneWidget);
      expect(find.text('Eier'), findsOneWidget);
      expect(_glyphOf(tester, 'Eier'), AvoIcons.check);
      expect(tester.getRect(_surfaceOf('Milch')).left, milchBefore);

      // The rest ends: the added chips go, the others move up.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 100));
      final sliding = tester.getRect(_surfaceOf('Milch')).left;
      expect(sliding, lessThan(milchBefore), reason: 'moving');
      expect(sliding, greaterThan(AvoSpacing.screen), reason: 'not a jump');

      await tester.pumpAndSettle();
      expect(added, ['Brot', 'Eier']);
      expect(find.text('Brot'), findsNothing);
      expect(find.text('Eier'), findsNothing);
      expect(tester.getRect(_surfaceOf('Milch')).left, AvoSpacing.screen);
      expect(_pressOf(tester, 'Milch'), same(milch), reason: 'same element');
      expect(_glyphOf(tester, 'Milch'), AvoIcons.plus);
      expect(tester.takeException(), isNull);
      expectNoClippedText(tester);
    });

    testWidgets('typing ends the hold at once', (tester) async {
      final added = <String>[];
      final host = await _pumpHost(tester, added);

      await tester.tap(find.text('Brot'));
      await tester.pump();
      expect(find.text('Brot'), findsOneWidget);

      host.currentState!.type('M');
      await tester.pump();
      expect(find.text('M'), findsOneWidget, reason: 'no wait for the rest');
      expect(find.text('Brot'), findsNothing);
      // First at once (it grows in from 92 % around its centre).
      final eier = tester.getRect(_surfaceOf('Eier')).left;
      expect(tester.getRect(_surfaceOf('M')).center.dx, lessThan(eier));
      await tester.pumpAndSettle();
      expect(tester.getRect(_surfaceOf('M')).left, AvoSpacing.screen);
      expect(tester.takeException(), isNull);
    });

    testWidgets('VoiceOver: the added chip says so and is no button; a '
        'VoiceOver tap holds the row too', (tester) async {
      final handle = tester.ensureSemantics();
      final added = <String>[];
      await _pumpHost(tester, added);

      final eier = tester.getSemantics(
        find.bySemanticsLabel('Eier hinzufügen'),
      );
      eier.owner!.performAction(eier.id, SemanticsAction.tap);
      await tester.pump();
      expect(added, ['Eier']);

      expect(find.bySemanticsLabel('Eier hinzufügen'), findsNothing);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Eier hinzugefügt')),
        isSemantics(
          label: 'Eier hinzugefügt',
          isButton: false,
          hasTapAction: false,
          hasLongPressAction: false,
        ),
      );
      // The chips behind it stay where they were.
      final milch = tester.getSemantics(
        find.bySemanticsLabel('Milch hinzufügen'),
      );
      milch.owner!.performAction(milch.id, SemanticsAction.tap);
      await tester.pump();
      expect(added, ['Eier', 'Milch']);
      handle.dispose();
    });

    testWidgets('a chip that adds nothing (it opens something) stays a chip', (
      tester,
    ) async {
      var taps = 0;
      await _pump(tester, [
        _chip('PLZ für Angebote', adds: false, onTap: () => taps++),
        _chip('Milch'),
      ]);

      await tester.tap(find.text('PLZ für Angebote'));
      await tester.pump();
      expect(_glyphOf(tester, 'PLZ für Angebote'), AvoIcons.plus);
      await tester.tap(find.text('PLZ für Angebote'));
      await tester.pump();
      expect(taps, 2);
    });

    testWidgets('Reduce Motion: the held chips only fade, nothing slides', (
      tester,
    ) async {
      final added = <String>[];
      await _pumpHost(
        tester,
        added,
        layout: const LayoutCase(width: 390, scale: 1, reduceMotion: true),
      );
      final milchBefore = tester.getRect(_surfaceOf('Milch')).left;

      await tester.tap(find.text('Brot'));
      await tester.pump(_pastRest);
      await tester.pump(const Duration(milliseconds: 80));
      final fading = _appearOpacity(tester, 'Brot');
      expect(fading, greaterThan(0));
      expect(fading, lessThan(1));
      expect(tester.getRect(_surfaceOf('Milch')).left, milchBefore);
      for (final e
          in find
              .descendant(
                of: find.byType(SuggestionChipRow),
                matching: find.byType(Transform),
              )
              .evaluate()) {
        expect((e.widget as Transform).transform.storage[0], 1);
      }

      await tester.pumpAndSettle();
      expect(find.text('Brot'), findsNothing);
      expect(tester.getRect(_surfaceOf('Eier')).left, AvoSpacing.screen);
    });

    // Review: someone tapping at a 0.8 to 1.2 s rhythm hits the row while
    // it moves on; a chip moving away must not hand the tap to its
    // neighbour. A miss adds nothing.
    testWidgets('a tap while the row slides adds nothing; once it settles, '
        'the chip under the finger', (tester) async {
      final added = <String>[];
      await _pumpHost(tester, added);
      final milchBefore = tester.getCenter(find.text('Milch'));

      await tester.tap(find.text('Brot'));
      await tester.pump(_pastRest);
      await tester.pump(const Duration(milliseconds: 100));
      final milchNow = tester.getCenter(find.text('Milch'));
      expect(milchNow.dx, lessThan(milchBefore.dx), reason: 'sliding');
      // Where "Milch" was (now its neighbour slides in) and where it is.
      await tester.tapAt(milchBefore);
      await tester.tapAt(milchNow);
      await tester.pump();
      expect(added, ['Brot']);

      await tester.pumpAndSettle();
      await tester.tap(find.text('Milch'));
      await tester.pump();
      expect(added, ['Brot', 'Milch']);
    });

    testWidgets('Reduce Motion: no taps while the chips fade and for a '
        'moment after the row takes its new places', (tester) async {
      final added = <String>[];
      await _pumpHost(
        tester,
        added,
        layout: const LayoutCase(width: 390, scale: 1, reduceMotion: true),
      );

      await tester.tap(find.text('Brot'));
      await tester.pump(_pastRest);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Eier'));
      await tester.pump();
      expect(added, ['Brot'], reason: 'fading');

      // The fade ends, the row jumps: "Eier" now stands where "Brot" was.
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
      expect(find.text('Brot'), findsNothing);
      expect(tester.getRect(_surfaceOf('Eier')).left, AvoSpacing.screen);
      await tester.tap(find.text('Eier'));
      await tester.pump();
      expect(added, ['Brot'], reason: 'just jumped');

      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('Eier'));
      await tester.pump();
      expect(added, ['Brot', 'Eier']);
    });

    testWidgets('the row hidden while held: back fresh, nothing held', (
      tester,
    ) async {
      final added = <String>[];
      await _pumpHost(tester, added);
      await tester.tap(find.text('Brot'));
      await tester.pump();

      await tester.pumpWidget(
        layoutHarness(
          const LayoutCase(width: 390, scale: 1),
          const SizedBox.shrink(),
        ),
      );
      await _pump(tester, [_chip('Brot'), _chip('Eier')]);
      expect(_glyphOf(tester, 'Brot'), AvoIcons.plus);
    });
  });

  group('SuggestionChipRow.restingHeight', () {
    double restingOf(
      WidgetTester tester, {
      required String first,
      bool badge = false,
    }) => SuggestionChipRow.restingHeight(
      tester.element(find.byType(SuggestionChipRow)),
      width: tester.getSize(find.byType(SuggestionChipRow)).width,
      firstLabel: first,
      badge: badge,
    );

    testWidgets('one line: the laid out row', (tester) async {
      await _pump(tester, [_chip('Milch'), _chip('Eier')]);
      expect(
        restingOf(tester, first: 'Milch'),
        closeTo(tester.getSize(find.byType(SuggestionChipRow)).height, 0.5),
      );
      expect(
        SuggestionChipRow.restingHeight(
          tester.element(find.byType(SuggestionChipRow)),
          width: double.infinity,
        ),
        closeTo(tester.getSize(find.byType(SuggestionChipRow)).height, 0.5),
        reason: 'without a label: one line',
      );
    });

    testWidgets('a first chip too wide for the row: two lines', (tester) async {
      const long = 'Laktosefreie Bio-Vollmilch aus der Region, 3,8 % Fett';
      await _pump(tester, [
        _chip(long, primary: true),
      ], layout: const LayoutCase(width: 320, scale: 1));
      expect(
        restingOf(tester, first: long),
        closeTo(tester.getSize(find.byType(SuggestionChipRow)).height, 0.5),
      );
    });

    testWidgets('with the badge: up to the top of the price pill', (
      tester,
    ) async {
      await _pump(tester, [_chip('Gurke', primary: true, badge: '0,79 €')]);
      final pill = tester.getRect(
        find
            .ancestor(
              of: find.text('0,79 €'),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      final row = tester.getRect(find.byType(SuggestionChipRow));
      expect(
        restingOf(tester, first: 'Gurke', badge: true),
        closeTo(row.bottom - pill.top, 0.5),
      );
    });
  });

  layoutMatrix(
    'SuggestionChipRow',
    (context) => Padding(
      padding: const EdgeInsets.fromLTRB(
        AvoSpacing.screen,
        AvoSpacing.xxl,
        AvoSpacing.screen,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // While typing: the typed text with an offer, two completions.
          SuggestionChipRow(
            semanticLabel: _rowLabel,
            chips: [
              _chip(
                'Gurke',
                primary: true,
                badge: '0,79 €',
                onLongPress: () {},
              ),
              _chip('Gurkensalat'),
              _chip('Gurkenwasser'),
            ],
          ),
          const SizedBox(height: AvoSpacing.xxxl),
          // A typed text longer than the line.
          SuggestionChipRow(
            semanticLabel: _rowLabel,
            chips: [
              _chip(
                'Laktosefreie Bio-Vollmilch aus der Region, 3,8 % Fett',
                primary: true,
                badge: '1,29 €',
              ),
              _chip('Milch'),
            ],
          ),
          const SizedBox(height: AvoSpacing.xxxl),
          // Before the first letter: frequent items.
          SuggestionChipRow(
            semanticLabel: _rowLabel,
            chips: [for (final l in _many) _chip(l)],
          ),
        ],
      ),
    ),
    checkTapTargets: true,
  );
}
