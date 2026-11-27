import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/presentation/widgets/design/undo_toast.dart';

import '../../../layout/layout_matrix.dart';

/// Calls [open] once after the first frame.
class _AutoOpen extends StatefulWidget {
  const _AutoOpen(this.open);

  final void Function(BuildContext context) open;

  @override
  State<_AutoOpen> createState() => _AutoOpenState();
}

class _AutoOpenState extends State<_AutoOpen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.open(context);
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// Pumps a screen with (or without) a host and returns a context below it.
Future<BuildContext> _pump(
  WidgetTester tester, {
  bool host = true,
  bool voiceOver = false,
  LayoutCase layout = const LayoutCase(width: 390, scale: 1),
}) async {
  tester.view.physicalSize = Size(layout.width * 3, kLayoutHeight * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  late BuildContext below;
  final screen = Builder(
    builder: (context) {
      below = context;
      return const SizedBox.expand();
    },
  );
  await tester.pumpWidget(
    layoutHarness(
      layout,
      Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(accessibleNavigation: voiceOver),
          child: SizedBox.expand(
            child: host ? AvoToastHost(child: screen) : screen,
          ),
        ),
      ),
    ),
  );
  return below;
}

const _deleted = 'Milch gelöscht';

/// A context below the host (clearance tests).
late BuildContext _below;

/// The capsule: the decorated box painted in the glass fallback colour.
Finder _capsule() => find.byWidgetPredicate(
  (w) =>
      w is DecoratedBox &&
      w.decoration is BoxDecoration &&
      (w.decoration as BoxDecoration).color == AvoColors.light.glassFallback,
);

void main() {
  testWidgets('shows the message and the tinted action', (tester) async {
    final context = await _pump(tester);
    AvoToast.show(
      context,
      message: _deleted,
      actionLabel: 'Widerrufen',
      onAction: () {},
    );
    await tester.pumpAndSettle();
    expect(find.text(_deleted), findsOneWidget);
    final message = tester.widget<Text>(find.text(_deleted)).style!;
    expect(message.fontSize, 15);
    expect(message.fontWeight, FontWeight.w600);
    final action = tester.widget<Text>(find.text('Widerrufen')).style!;
    expect(action.color, AvoColors.light.tint);
  });

  testWidgets('glass capsule: opaque fallback, hairline, at least 44 pt', (
    tester,
  ) async {
    final context = await _pump(tester);
    AvoToast.show(context, message: 'Liste geteilt');
    await tester.pumpAndSettle();
    expect(_capsule(), findsOneWidget);
    final box = tester.widget<DecoratedBox>(_capsule());
    final decoration = box.decoration as BoxDecoration;
    expect(decoration.border, isNotNull);
    expect(decoration.boxShadow, isNotEmpty);
    expect(tester.getSize(_capsule()).height, greaterThanOrEqualTo(44));
    expect(
      find.descendant(of: _capsule(), matching: find.text('Liste geteilt')),
      findsOneWidget,
    );
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('rests above the tab bar', (tester) async {
    final context = await _pump(tester);
    AvoToast.show(context, message: _deleted);
    await tester.pumpAndSettle();
    final capsule = _capsule();
    // Harness: 34 pt home indicator -> tab bar 20 pt from the bottom,
    // 64 pt tall, 12 pt gap: the toast ends 96 pt above the bottom.
    expect(tester.getRect(capsule).bottom, closeTo(kLayoutHeight - 96, 0.5));
  });

  testWidgets('a second toast replaces the first', (tester) async {
    final context = await _pump(tester);
    AvoToast.show(context, message: 'Milch gelöscht');
    await tester.pump(const Duration(milliseconds: 100));
    AvoToast.show(context, message: 'Eier gelöscht');
    await tester.pumpAndSettle();
    expect(find.text('Milch gelöscht'), findsNothing);
    expect(find.text('Eier gelöscht'), findsOneWidget);
  });

  testWidgets('gone after 4 s, still there just before', (tester) async {
    final context = await _pump(tester);
    AvoToast.show(context, message: _deleted);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 3900));
    expect(find.text(_deleted), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.text(_deleted), findsNothing);
  });

  testWidgets('a replacing toast starts its own 4 s', (tester) async {
    final context = await _pump(tester);
    AvoToast.show(context, message: 'Milch gelöscht');
    await tester.pump(const Duration(seconds: 3));
    AvoToast.show(context, message: 'Eier gelöscht');
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Eier gelöscht'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Eier gelöscht'), findsNothing);
  });

  testWidgets('custom duration', (tester) async {
    final context = await _pump(tester);
    AvoToast.show(
      context,
      message: _deleted,
      duration: const Duration(seconds: 1),
    );
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pumpAndSettle();
    expect(find.text(_deleted), findsNothing);
  });

  testWidgets('VoiceOver: 10 s and an announcement', (tester) async {
    final context = await _pump(tester, voiceOver: true);
    AvoToast.show(
      context,
      message: _deleted,
      actionLabel: 'Widerrufen',
      onAction: () {},
    );
    await tester.pumpAndSettle();
    expect(tester.takeAnnouncements().map((a) => a.message), [
      '$_deleted, Widerrufen',
    ]);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text(_deleted), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text(_deleted), findsNothing);
  });

  testWidgets('no announcement without VoiceOver', (tester) async {
    final context = await _pump(tester);
    AvoToast.show(context, message: _deleted);
    await tester.pumpAndSettle();
    expect(tester.takeAnnouncements(), isEmpty);
  });

  testWidgets('the action runs and hides the toast', (tester) async {
    var undone = 0;
    final context = await _pump(tester);
    AvoToast.show(
      context,
      message: _deleted,
      actionLabel: 'Widerrufen',
      onAction: () => undone++,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Widerrufen'));
    await tester.pumpAndSettle();
    expect(undone, 1);
    expect(find.text(_deleted), findsNothing);
  });

  testWidgets('a swipe down dismisses', (tester) async {
    final context = await _pump(tester);
    AvoToast.show(context, message: _deleted);
    await tester.pumpAndSettle();
    await tester.drag(find.text(_deleted), const Offset(0, 80));
    await tester.pumpAndSettle();
    expect(find.text(_deleted), findsNothing);
  });

  testWidgets('a short pull springs back and stays', (tester) async {
    final context = await _pump(tester);
    AvoToast.show(context, message: _deleted);
    await tester.pumpAndSettle();
    final rest = tester.getRect(find.text(_deleted));
    final gesture = await tester.startGesture(
      tester.getCenter(find.text(_deleted)),
    );
    await gesture.moveBy(const Offset(0, 10));
    await gesture.moveBy(const Offset(0, 10));
    await tester.pump();
    expect(tester.getRect(find.text(_deleted)).top, greaterThan(rest.top));
    // Hold still, then release without velocity.
    await tester.pump(const Duration(milliseconds: 300));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text(_deleted), findsOneWidget);
    expect(tester.getRect(find.text(_deleted)).top, closeTo(rest.top, 0.5));
  });

  testWidgets('pulling up resists like a rubber band', (tester) async {
    final context = await _pump(tester);
    AvoToast.show(context, message: _deleted);
    await tester.pumpAndSettle();
    final rest = tester.getRect(find.text(_deleted));
    final gesture = await tester.startGesture(
      tester.getCenter(find.text(_deleted)),
    );
    await gesture.moveBy(const Offset(0, -20));
    await gesture.moveBy(const Offset(0, -80));
    await tester.pump();
    final moved = rest.top - tester.getRect(find.text(_deleted)).top;
    expect(moved, greaterThan(0));
    expect(moved, lessThan(80));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('Reduce Motion: no rise, only a fade', (tester) async {
    final context = await _pump(
      tester,
      layout: const LayoutCase(width: 390, scale: 1, reduceMotion: true),
    );
    AvoToast.show(context, message: _deleted);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final translate = tester.widget<Transform>(
      find
          .ancestor(of: find.text(_deleted), matching: find.byType(Transform))
          .first,
    );
    expect(translate.transform.getTranslation().y, 0);
    final opacity = tester.widget<Opacity>(
      find
          .ancestor(of: find.text(_deleted), matching: find.byType(Opacity))
          .first,
    );
    expect(opacity.opacity, inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
  });

  testWidgets('spring: rises from below into place', (tester) async {
    final context = await _pump(tester);
    AvoToast.show(context, message: _deleted);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final early = tester.getRect(find.text(_deleted)).top;
    await tester.pumpAndSettle();
    final rest = tester.getRect(find.text(_deleted)).top;
    expect(early, greaterThan(rest));
  });

  testWidgets('touches outside the toast reach the screen', (tester) async {
    var taps = 0;
    tester.view.physicalSize = const Size(390 * 3, kLayoutHeight * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    late BuildContext below;
    await tester.pumpWidget(
      layoutHarness(
        const LayoutCase(width: 390, scale: 1),
        SizedBox.expand(
          child: AvoToastHost(
            child: Builder(
              builder: (context) {
                below = context;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => taps++,
                  child: const SizedBox.expand(),
                );
              },
            ),
          ),
        ),
      ),
    );
    AvoToast.show(below, message: _deleted);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(195, 200));
    expect(taps, 1);
  });

  testWidgets('without a host it uses the root overlay', (tester) async {
    final context = await _pump(tester, host: false);
    AvoToast.show(context, message: 'Milch gelöscht');
    await tester.pumpAndSettle();
    expect(find.text('Milch gelöscht'), findsOneWidget);
    AvoToast.show(context, message: 'Eier gelöscht');
    await tester.pumpAndSettle();
    expect(find.text('Milch gelöscht'), findsNothing);
    expect(find.text('Eier gelöscht'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Eier gelöscht'), findsNothing);
    // A later toast gets a fresh overlay entry.
    AvoToast.show(context, message: 'Brot gelöscht');
    await tester.pumpAndSettle();
    expect(find.text('Brot gelöscht'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('VoiceOver: action is a labelled 44 pt button', (tester) async {
    final handle = tester.ensureSemantics();
    final context = await _pump(tester);
    AvoToast.show(
      context,
      message: _deleted,
      actionLabel: 'Widerrufen',
      onAction: () {},
    );
    await tester.pumpAndSettle();
    final action = find.bySemanticsLabel('Widerrufen');
    expect(
      tester.getSemantics(action),
      isSemantics(isButton: true, hasTapAction: true),
    );
    final size = tester.getSize(action);
    expect(size.width, greaterThanOrEqualTo(44));
    expect(size.height, greaterThanOrEqualTo(44));
    expect(find.bySemanticsLabel(_deleted), findsOneWidget);
    handle.dispose();
  });

  testWidgets('from AX1 the action moves below the message', (tester) async {
    final context = await _pump(
      tester,
      layout: const LayoutCase(width: 390, scale: 2),
    );
    AvoToast.show(
      context,
      message: _deleted,
      actionLabel: 'Widerrufen',
      onAction: () {},
    );
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.text('Widerrufen')).top,
      greaterThanOrEqualTo(tester.getRect(find.text(_deleted)).bottom),
    );
  });

  group('target', () {
    const added = '3 Artikel auf Wocheneinkauf';

    void show(BuildContext context, {List<String>? log}) => AvoToast.show(
      context,
      message: added,
      actionLabel: 'Widerrufen',
      onAction: () => log?.add('undo'),
      targetLabel: 'Liste öffnen',
      onTarget: () => log?.add('open'),
    );

    testWidgets('a tap on the text opens the target and hides the toast', (
      tester,
    ) async {
      final log = <String>[];
      final context = await _pump(tester);
      show(context, log: log);
      await tester.pumpAndSettle();
      await tester.tap(find.text(added));
      await tester.pumpAndSettle();
      expect(log, ['open']);
      expect(find.text(added), findsNothing);
    });

    testWidgets('the action stays "Widerrufen" and does not open', (
      tester,
    ) async {
      final log = <String>[];
      final context = await _pump(tester);
      show(context, log: log);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Widerrufen'));
      await tester.pumpAndSettle();
      expect(log, ['undo']);
    });

    testWidgets('without onTarget the text is not a button', (tester) async {
      final handle = tester.ensureSemantics();
      final context = await _pump(tester);
      AvoToast.show(context, message: added, targetLabel: 'Liste öffnen');
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.text(added)),
        isSemantics(label: added, isButton: false),
      );
      handle.dispose();
    });

    testWidgets('VoiceOver: a button with the "Liste öffnen" action', (
      tester,
    ) async {
      final log = <String>[];
      final handle = tester.ensureSemantics();
      final context = await _pump(tester);
      show(context, log: log);
      await tester.pumpAndSettle();
      final node = tester.getSemantics(find.text(added));
      expect(
        node,
        isSemantics(
          label: added,
          hint: 'Liste öffnen',
          isButton: true,
          hasTapAction: true,
        ),
      );
      final data = node.getSemanticsData();
      expect(data.customSemanticsActionIds, isNotNull);
      final action = CustomSemanticsAction.getAction(
        data.customSemanticsActionIds!.single,
      );
      expect(action!.label, 'Liste öffnen');
      node.owner!.performAction(
        node.id,
        SemanticsAction.customAction,
        data.customSemanticsActionIds!.single,
      );
      await tester.pumpAndSettle();
      expect(log, ['open']);
      handle.dispose();
    });

    testWidgets('the text is at least 44 pt tall', (tester) async {
      final context = await _pump(tester);
      show(context);
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(GestureDetector).last).height,
        greaterThanOrEqualTo(44),
      );
    });
  });

  group('VoiceOver focus holds the timer', () {
    Future<SemanticsNode> showAndFocus(WidgetTester tester) async {
      final context = await _pump(tester, voiceOver: true);
      AvoToast.show(
        context,
        message: _deleted,
        actionLabel: 'Widerrufen',
        onAction: () {},
      );
      await tester.pumpAndSettle();
      return tester.getSemantics(find.text(_deleted));
    }

    testWidgets('no hiding while focus rests on the text; 10 s after', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final node = await showAndFocus(tester);
      final owner = node.owner!;
      await tester.pump(const Duration(seconds: 8));
      owner.performAction(node.id, SemanticsAction.didGainAccessibilityFocus);
      await tester.pump(const Duration(seconds: 30));
      expect(find.text(_deleted), findsOneWidget);
      owner.performAction(node.id, SemanticsAction.didLoseAccessibilityFocus);
      await tester.pump(const Duration(seconds: 9));
      expect(find.text(_deleted), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text(_deleted), findsNothing);
      handle.dispose();
    });

    testWidgets('focus on the action holds it as well', (tester) async {
      final handle = tester.ensureSemantics();
      final node = await showAndFocus(tester);
      final owner = node.owner!;
      final action = tester.getSemantics(find.bySemanticsLabel('Widerrufen'));
      owner.performAction(action.id, SemanticsAction.didGainAccessibilityFocus);
      await tester.pump(const Duration(seconds: 30));
      expect(find.text(_deleted), findsOneWidget);
      handle.dispose();
    });
  });

  group('onDismissed (A-V24): exactly once when the toast is gone', () {
    testWidgets('after its time, not before', (tester) async {
      var gone = 0;
      final context = await _pump(tester);
      AvoToast.show(context, message: _deleted, onDismissed: () => gone++);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 3900));
      expect(gone, 0);
      await tester.pump(const Duration(milliseconds: 200));
      // Still leaving: it counts once the toast is off the screen.
      expect(find.text(_deleted), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text(_deleted), findsNothing);
      expect(gone, 1);
      await tester.pump(const Duration(seconds: 10));
      expect(gone, 1);
    });

    testWidgets('after a swipe down', (tester) async {
      var gone = 0;
      final context = await _pump(tester);
      AvoToast.show(context, message: _deleted, onDismissed: () => gone++);
      await tester.pumpAndSettle();
      await tester.drag(find.text(_deleted), const Offset(0, 80));
      await tester.pumpAndSettle();
      expect(gone, 1);
      await tester.pump(const Duration(seconds: 10));
      expect(gone, 1);
    });

    testWidgets('a short pull that springs back does not count', (
      tester,
    ) async {
      var gone = 0;
      final context = await _pump(tester);
      AvoToast.show(context, message: _deleted, onDismissed: () => gone++);
      await tester.pumpAndSettle();
      final gesture = await tester.startGesture(
        tester.getCenter(find.text(_deleted)),
      );
      await gesture.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 500));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(gone, 0);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(gone, 1);
    });

    testWidgets('after the action, which runs first', (tester) async {
      final calls = <String>[];
      final context = await _pump(tester);
      AvoToast.show(
        context,
        message: _deleted,
        actionLabel: 'Widerrufen',
        onAction: () => calls.add('action'),
        onDismissed: () => calls.add('dismissed'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Widerrufen'));
      await tester.pumpAndSettle();
      expect(calls, ['action', 'dismissed']);
      await tester.pump(const Duration(seconds: 10));
      expect(calls, ['action', 'dismissed']);
    });

    testWidgets('after the target', (tester) async {
      final calls = <String>[];
      final context = await _pump(tester);
      AvoToast.show(
        context,
        message: 'Auf Liste Wochenende',
        targetLabel: 'Liste öffnen',
        onTarget: () => calls.add('target'),
        onDismissed: () => calls.add('dismissed'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Auf Liste Wochenende'));
      await tester.pumpAndSettle();
      expect(calls, ['target', 'dismissed']);
    });

    testWidgets('when a newer toast replaces it, also mid-exit', (
      tester,
    ) async {
      var first = 0, second = 0, third = 0;
      final context = await _pump(tester);
      AvoToast.show(
        context,
        message: 'Milch gelöscht',
        onDismissed: () {
          first++;
        },
      );
      await tester.pump(const Duration(milliseconds: 100));
      AvoToast.show(
        context,
        message: 'Eier gelöscht',
        onDismissed: () {
          second++;
        },
      );
      expect(first, 1);
      expect(second, 0);
      await tester.pumpAndSettle();
      // Replace the second one while it is leaving.
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 50));
      expect(second, 0);
      AvoToast.show(
        context,
        message: 'Brot gelöscht',
        onDismissed: () {
          third++;
        },
      );
      expect(second, 1);
      await tester.pumpAndSettle();
      expect(find.text('Brot gelöscht'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect([first, second, third], [1, 1, 1]);
    });

    testWidgets('after a VoiceOver pause, once the time runs out', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      var gone = 0;
      final context = await _pump(tester, voiceOver: true);
      AvoToast.show(context, message: _deleted, onDismissed: () => gone++);
      await tester.pumpAndSettle();
      final node = tester.getSemantics(find.text(_deleted));
      final owner = node.owner!;
      owner.performAction(node.id, SemanticsAction.didGainAccessibilityFocus);
      await tester.pump(const Duration(seconds: 30));
      expect(gone, 0);
      owner.performAction(node.id, SemanticsAction.didLoseAccessibilityFocus);
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      expect(gone, 1);
      handle.dispose();
    });

    testWidgets('VoiceOver dismiss action', (tester) async {
      final handle = tester.ensureSemantics();
      var gone = 0;
      final context = await _pump(tester, voiceOver: true);
      AvoToast.show(context, message: _deleted, onDismissed: () => gone++);
      await tester.pumpAndSettle();
      tester.semantics.dismiss(
        find.semantics.byAction(SemanticsAction.dismiss),
      );
      await tester.pumpAndSettle();
      expect(gone, 1);
      handle.dispose();
    });

    testWidgets('when the host leaves the tree', (tester) async {
      var gone = 0;
      final context = await _pump(tester);
      AvoToast.show(context, message: _deleted, onDismissed: () => gone++);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      expect(gone, 1);
    });

    testWidgets('without a host (root overlay) as well', (tester) async {
      var first = 0, second = 0;
      final context = await _pump(tester, host: false);
      AvoToast.show(
        context,
        message: 'Milch gelöscht',
        onDismissed: () {
          first++;
        },
      );
      await tester.pumpAndSettle();
      AvoToast.show(
        context,
        message: 'Eier gelöscht',
        onDismissed: () {
          second++;
        },
      );
      await tester.pumpAndSettle();
      expect(first, 1);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect([first, second], [1, 1]);
    });
  });

  // F1 P1: a finger on its way to "Widerrufen" when the time runs out still
  // undoes; it never taps the screen below. Beside the action the screen
  // works at once (the review's bars under the toast).
  group('late action after the time ran out', () {
    Future<(BuildContext, List<int>)> pumpTappable(WidgetTester tester) async {
      final taps = <int>[0];
      tester.view.physicalSize = const Size(390 * 3, kLayoutHeight * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      late BuildContext below;
      await tester.pumpWidget(
        layoutHarness(
          const LayoutCase(width: 390, scale: 1),
          SizedBox.expand(
            child: AvoToastHost(
              child: Builder(
                builder: (context) {
                  below = context;
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => taps[0]++,
                    child: const SizedBox.expand(),
                  );
                },
              ),
            ),
          ),
        ),
      );
      return (below, taps);
    }

    /// Shows a toast with "Widerrufen", lets it run out and returns the
    /// action's resting target and the text's centre.
    Future<(Rect, Offset)> runOut(
      WidgetTester tester,
      BuildContext context,
      VoidCallback onAction,
    ) async {
      AvoToast.show(
        context,
        message: _deleted,
        actionLabel: 'Widerrufen',
        onAction: onAction,
      );
      await tester.pumpAndSettle();
      final action = tester.getRect(
        find
            .ancestor(
              of: find.text('Widerrufen'),
              matching: find.byType(ConstrainedBox),
            )
            .first,
      );
      final text = tester.getCenter(find.text(_deleted));
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text(_deleted), findsNothing);
      return (action, text);
    }

    testWidgets('a late tap where the action stood runs it exactly once', (
      tester,
    ) async {
      final (context, taps) = await pumpTappable(tester);
      var undone = 0;
      final (action, _) = await runOut(tester, context, () => undone++);

      // Just beside the 44 pt target (the small margin) still counts.
      await tester.tapAt(action.centerRight + const Offset(4, 0));
      expect(undone, 1);
      expect(taps[0], 0);
      // Used once: from the next frame on, a tap there is the screen's.
      await tester.pump();
      await tester.tapAt(action.center);
      expect(undone, 1);
      expect(taps[0], 1);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a late tap beside the action reaches the screen', (
      tester,
    ) async {
      final (context, taps) = await pumpTappable(tester);
      var undone = 0;
      final (action, text) = await runOut(tester, context, () => undone++);

      await tester.tapAt(text);
      expect(taps[0], 1);
      expect(undone, 0);
      // The action's place is still live afterwards.
      await tester.tapAt(action.center);
      expect(undone, 1);
      expect(taps[0], 1);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('after 0.8 s the action\'s place is the screen again', (
      tester,
    ) async {
      final (context, taps) = await pumpTappable(tester);
      var undone = 0;
      final (action, _) = await runOut(tester, context, () => undone++);
      await tester.pump(const Duration(seconds: 1));
      await tester.tapAt(action.center);
      expect(taps[0], 1);
      expect(undone, 0);
    });

    testWidgets(
      'a scroll or drag starting on the action\'s place moves the screen',
      (tester) async {
        tester.view.physicalSize = const Size(390 * 3, kLayoutHeight * 3);
        tester.view.devicePixelRatio = 3;
        addTearDown(tester.view.reset);
        var taps = 0;
        var undone = 0;
        var dragged = 0.0;
        late BuildContext below;
        await tester.pumpWidget(
          layoutHarness(
            const LayoutCase(width: 390, scale: 1),
            SizedBox.expand(
              child: AvoToastHost(
                child: Builder(
                  builder: (context) {
                    below = context;
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => taps++,
                      onVerticalDragUpdate: (d) => dragged += d.delta.dy,
                      child: const SizedBox.expand(),
                    );
                  },
                ),
              ),
            ),
          ),
        );
        AvoToast.show(
          below,
          message: _deleted,
          actionLabel: 'Widerrufen',
          onAction: () => undone++,
        );
        await tester.pumpAndSettle();
        final action = tester.getCenter(find.text('Widerrufen'));
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();

        await tester.dragFrom(action, const Offset(0, -120));
        await tester.pump();
        expect(dragged, lessThan(-60));
        expect(undone, 0);
        await tester.tapAt(action);
        expect(undone, 1);
        expect(taps, 0);
        await tester.pump(const Duration(seconds: 1));
      },
    );

    testWidgets('a new toast replaces it at once', (tester) async {
      final (context, taps) = await pumpTappable(tester);
      var lateRuns = 0;
      await runOut(tester, context, () => lateRuns++);
      var undone = 0;
      AvoToast.show(
        context,
        message: 'Eier gelöscht',
        actionLabel: 'Widerrufen',
        onAction: () => undone++,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Widerrufen'));
      await tester.pumpAndSettle();
      expect(undone, 1);
      expect(lateRuns, 0);
      expect(taps[0], 0);
    });

    testWidgets('nothing stays without an action, after the action, a swipe, '
        'or a target only', (tester) async {
      final (context, taps) = await pumpTappable(tester);
      AvoToast.show(context, message: _deleted);
      await tester.pumpAndSettle();
      final place = tester.getCenter(find.text(_deleted));
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.tapAt(place);
      expect(taps[0], 1);

      var undone = 0;
      AvoToast.show(
        context,
        message: _deleted,
        actionLabel: 'Widerrufen',
        onAction: () => undone++,
      );
      await tester.pumpAndSettle();
      final action = tester.getCenter(find.text('Widerrufen'));
      await tester.tap(find.text('Widerrufen'));
      await tester.pumpAndSettle();
      await tester.tapAt(action);
      expect(taps[0], 2);
      expect(undone, 1);

      AvoToast.show(
        context,
        message: _deleted,
        actionLabel: 'Widerrufen',
        onAction: () => undone++,
      );
      await tester.pumpAndSettle();
      await tester.drag(find.text(_deleted), const Offset(0, 80));
      await tester.pumpAndSettle();
      await tester.tapAt(action);
      expect(taps[0], 3);
      expect(undone, 1);

      var opened = 0;
      AvoToast.show(
        context,
        message: _deleted,
        targetLabel: 'Liste öffnen',
        onTarget: () => opened++,
      );
      await tester.pumpAndSettle();
      final target = tester.getCenter(find.text(_deleted));
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.tapAt(target);
      expect(taps[0], 4);
      expect(opened, 0);
    });

    testWidgets('the action used while the toast fades leaves nothing behind', (
      tester,
    ) async {
      final (context, taps) = await pumpTappable(tester);
      var undone = 0;
      AvoToast.show(
        context,
        message: _deleted,
        actionLabel: 'Widerrufen',
        onAction: () => undone++,
      );
      await tester.pumpAndSettle();
      final action = tester.getCenter(find.text('Widerrufen'));
      // The time is up, the toast is springing away but still there.
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 30));
      await tester.tapAt(tester.getCenter(find.text('Widerrufen')));
      expect(undone, 1);
      await tester.pumpAndSettle();
      await tester.tapAt(action);
      expect(undone, 1);
      expect(taps[0], 1);
    });
  });

  // F1: the toast stays above the add-item field and the shopping bar.
  group('AvoToastClearance', () {
    Future<void> pumpWith(
      WidgetTester tester, {
      required ValueNotifier<bool> shown,
      bool ticking = true,
      double keyboard = 0,
    }) async {
      tester.view.physicalSize = const Size(390 * 3, kLayoutHeight * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        layoutHarness(
          const LayoutCase(width: 390, scale: 1),
          Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(viewInsets: EdgeInsets.only(bottom: keyboard)),
              child: SizedBox.expand(
                child: AvoToastHost(
                  child: ValueListenableBuilder<bool>(
                    valueListenable: shown,
                    builder: (context, on, _) => Stack(
                      children: [
                        const SizedBox.expand(),
                        if (on)
                          TickerMode(
                            enabled: ticking,
                            child: AvoToastClearance(
                              // A floating field 52 pt tall above the tab bar,
                              // or 8 pt above the keyboard.
                              top: (context) {
                                final k = MediaQuery.viewInsetsOf(
                                  context,
                                ).bottom;
                                return (k > 0
                                        ? k + AvoSpacing.s
                                        : ShellInsets.aboveTabBar(context)) +
                                    52;
                              },
                              child: const SizedBox(height: 52),
                            ),
                          ),
                        Builder(
                          builder: (context) {
                            _below = context;
                            return const SizedBox.shrink();
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    double toastBottom(WidgetTester tester) =>
        kLayoutHeight - tester.getRect(_capsule()).bottom;

    testWidgets('rests 8 pt above the floating element', (tester) async {
      final shown = ValueNotifier(true);
      await pumpWith(tester, shown: shown);
      AvoToast.show(_below, message: _deleted);
      await tester.pumpAndSettle();
      // Tab bar 20 + 64, gap 12, field 52, gap 8.
      expect(toastBottom(tester), closeTo(96 + 52 + 8, 0.5));
    });

    testWidgets('back above the tab bar once the element is gone', (
      tester,
    ) async {
      final shown = ValueNotifier(true);
      await pumpWith(tester, shown: shown);
      AvoToast.show(_below, message: _deleted);
      await tester.pumpAndSettle();
      shown.value = false;
      await tester.pumpAndSettle();
      expect(toastBottom(tester), closeTo(96, 0.5));
    });

    testWidgets('does not count while its screen is covered', (tester) async {
      final shown = ValueNotifier(true);
      await pumpWith(tester, shown: shown, ticking: false);
      AvoToast.show(_below, message: _deleted);
      await tester.pumpAndSettle();
      expect(toastBottom(tester), closeTo(96, 0.5));
    });

    testWidgets('above the field on the keyboard', (tester) async {
      final shown = ValueNotifier(true);
      await pumpWith(tester, shown: shown, keyboard: 300);
      AvoToast.show(_below, message: _deleted);
      await tester.pumpAndSettle();
      expect(toastBottom(tester), closeTo(300 + 8 + 52 + 8, 0.5));
    });
  });

  layoutMatrix(
    'AvoToast in its host',
    (context) => SizedBox.expand(
      child: AvoToastHost(
        child: _AutoOpen(
          (context) => AvoToast.show(
            context,
            message:
                '„Laktosefreie Bio-Vollmilch“ und 3 weitere Artikel '
                'für 12,49 € gelöscht',
            actionLabel: 'Widerrufen',
            onAction: () {},
          ),
        ),
      ),
    ),
    checkTapTargets: true,
    afterPump: (tester) async {
      await tester.pumpAndSettle();
      expect(find.text('Widerrufen'), findsOneWidget);
    },
  );
}
