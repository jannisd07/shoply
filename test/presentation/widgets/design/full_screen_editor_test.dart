import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/glass_icon_button.dart';
import 'package:shoply/presentation/widgets/design/glass_toolbar.dart';
import 'package:shoply/presentation/widgets/design/full_screen_editor.dart';
import 'package:shoply/presentation/widgets/design/inset_section.dart';
import 'package:shoply/presentation/widgets/design/settings_rows.dart';

import '../../../layout/layout_matrix.dart';

const _bodyKey = Key('body');

Widget _body() => Column(
  key: _bodyKey,
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    InsetSection(
      children: [
        const ValueRow(title: 'Menge', value: '3 St.'),
        const ValueRow(title: 'Kategorie', value: 'Obst & Gemüse'),
        NavRow(
          title: 'Notiz',
          value: 'Laktosefreie Bio-Vollmilch, 1,5 l',
          onTap: () {},
        ),
      ],
    ),
    const SizedBox(height: AvoSpacing.section),
    InsetSection(
      children: [
        const ValueRow(title: 'Hinzugefügt von', value: 'Lena · Dienstag'),
      ],
    ),
  ],
);

/// Pumps a start screen and pushes [editor] on top of it.
Future<void> _pushEditor(
  WidgetTester tester,
  Widget editor, {
  LayoutCase layout = const LayoutCase(width: 390, scale: 1),
}) async {
  await loadLayoutFonts();
  tester.view.physicalSize = Size(layout.width * 3, kLayoutHeight * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(layoutHarness(layout, const Placeholder()));
  Navigator.of(
    tester.element(find.byType(Placeholder)),
  ).push(CupertinoPageRoute<void>(builder: (_) => editor));
  await tester.pumpAndSettle();
}

Future<void> _pumpEditor(
  WidgetTester tester,
  Widget editor, {
  LayoutCase layout = const LayoutCase(width: 390, scale: 1),
}) async {
  await loadLayoutFonts();
  tester.view.physicalSize = Size(layout.width * 3, kLayoutHeight * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(layoutHarness(layout, editor));
}

void main() {
  group('layout', () {
    testWidgets('D2: toolbar at 54, content from 110, fade behind', (
      tester,
    ) async {
      await _pumpEditor(
        tester,
        FullScreenEditor(title: 'Artikel', body: _body(), onDone: () {}),
      );
      expect(tester.getTopLeft(find.byType(GlassToolbar)).dy, 54);
      expect(tester.getTopLeft(find.byKey(_bodyKey)).dy, 110);
      final fade = tester.widget<ScrollEdgeFade>(find.byType(ScrollEdgeFade));
      expect(fade.height, 110);
      final material = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(FullScreenEditor),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(material.color, AvoColors.light.background);
    });

    testWidgets('title in the middle, back left, green "Done" right', (
      tester,
    ) async {
      await _pumpEditor(
        tester,
        FullScreenEditor(title: 'Artikel', body: _body(), onDone: () {}),
      );
      final title = tester.getCenter(find.text('Artikel'));
      expect(title.dx, 195);
      final back = tester.widget<GlassIconButton>(find.byType(GlassIconButton));
      expect(back.semanticLabel, 'Back');
      expect(tester.getTopLeft(find.byType(GlassIconButton)).dx, 16);
      final done = tester.widget<AppButton>(find.byType(AppButton));
      expect(done.label, 'Done');
      expect(done.floating, isTrue);
      expect(tester.getTopRight(find.byType(AppButton)).dx, 390 - 16);
    });

    testWidgets('close icon variant reads "Close"', (tester) async {
      await _pumpEditor(
        tester,
        FullScreenEditor(
          title: 'Neue Liste',
          body: _body(),
          onDone: () {},
          closeIcon: true,
          doneLabel: 'Erstellen',
        ),
      );
      final close = tester.widget<GlassIconButton>(
        find.byType(GlassIconButton),
      );
      expect(close.semanticLabel, 'Close');
      expect(find.text('Erstellen'), findsOneWidget);
    });

    testWidgets('large text: content starts below the taller toolbar', (
      tester,
    ) async {
      await _pumpEditor(
        tester,
        FullScreenEditor(
          title: 'Artikel',
          body: _body(),
          onDone: () {},
          doneLabel: 'Übernehmen',
        ),
        layout: const LayoutCase(width: 320, scale: 3.1, bold: true),
      );
      final bar = tester.getRect(find.byType(GlassToolbar));
      final body = tester.getTopLeft(find.byKey(_bodyKey));
      expect(bar.height, greaterThan(44));
      expect(body.dy, greaterThanOrEqualTo(bar.bottom));
      expect(body.dy - bar.bottom, closeTo(12, 1));
    });
  });

  group('done', () {
    testWidgets('done saves, disabled done does nothing', (tester) async {
      var saves = 0;
      await _pumpEditor(
        tester,
        FullScreenEditor(
          title: 'Artikel',
          body: _body(),
          onDone: () => saves++,
        ),
      );
      await tester.tap(find.text('Done'));
      expect(saves, 1);

      await _pumpEditor(
        tester,
        FullScreenEditor(
          title: 'Artikel',
          body: _body(),
          onDone: () => saves++,
          doneEnabled: false,
        ),
      );
      await tester.tap(find.text('Done'));
      expect(saves, 1);
      expect(
        tester.widget<AppButton>(find.byType(AppButton)).onPressed,
        isNull,
      );
    });
  });

  group('leaving', () {
    testWidgets('clean: back pops at once', (tester) async {
      await _pushEditor(
        tester,
        FullScreenEditor(title: 'Artikel', body: _body(), onDone: () {}),
      );
      expect(find.byType(FullScreenEditor), findsOneWidget);
      await tester.tap(find.byType(GlassIconButton));
      await tester.pumpAndSettle();
      expect(find.byType(FullScreenEditor), findsNothing);
      expect(find.byType(CupertinoAlertDialog), findsNothing);
    });

    testWidgets('clean with onCancel: onCancel instead of pop', (tester) async {
      var cancels = 0;
      await _pushEditor(
        tester,
        FullScreenEditor(
          title: 'Artikel',
          body: _body(),
          onDone: () {},
          onCancel: () => cancels++,
        ),
      );
      await tester.tap(find.byType(GlassIconButton));
      await tester.pumpAndSettle();
      expect(cancels, 1);
      expect(find.byType(FullScreenEditor), findsOneWidget);
    });

    testWidgets('dirty: back asks; keep editing stays, discard pops', (
      tester,
    ) async {
      await _pushEditor(
        tester,
        FullScreenEditor(
          title: 'Artikel',
          body: _body(),
          onDone: () {},
          dirty: true,
        ),
      );
      await tester.tap(find.byType(GlassIconButton));
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.byType(FullScreenEditor), findsOneWidget);

      await tester.tap(find.byType(GlassIconButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.byType(FullScreenEditor), findsNothing);
    });

    testWidgets('dirty: system back asks too, never pops silently', (
      tester,
    ) async {
      var cancels = 0;
      await _pushEditor(
        tester,
        FullScreenEditor(
          title: 'Artikel',
          body: _body(),
          onDone: () {},
          dirty: true,
          onCancel: () => cancels++,
        ),
      );
      final navigator = Navigator.of(
        tester.element(find.byType(FullScreenEditor)),
      );
      final popped = await navigator.maybePop();
      await tester.pumpAndSettle();
      expect(popped, isTrue); // handled by the PopScope
      expect(find.byType(FullScreenEditor), findsOneWidget);
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(cancels, 1);
    });

    testWidgets('dirty blocks the back swipe (PopScope canPop false)', (
      tester,
    ) async {
      await _pushEditor(
        tester,
        FullScreenEditor(
          title: 'Artikel',
          body: _body(),
          onDone: () {},
          dirty: true,
        ),
      );
      final scope = tester.widget<PopScope<dynamic>>(
        find.descendant(
          of: find.byType(FullScreenEditor),
          matching: find.byWidgetPredicate((w) => w is PopScope),
        ),
      );
      expect(scope.canPop, isFalse);
      // The route itself refuses a gesture pop while there are changes.
      final route = ModalRoute.of(tester.element(find.byType(GlassToolbar)))!;
      expect(route.popDisposition, RoutePopDisposition.doNotPop);
    });
  });

  group('semantics', () {
    testWidgets('header title, labelled 44 pt buttons, toolbar first', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pumpEditor(
        tester,
        FullScreenEditor(title: 'Artikel', body: _body(), onDone: () {}),
      );
      expect(
        tester.getSemantics(find.text('Artikel')),
        matchesSemantics(label: 'Artikel', isHeader: true),
      );
      expect(find.bySemanticsLabel('Back'), findsOneWidget);
      expect(find.bySemanticsLabel('Done'), findsOneWidget);
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });
  });

  layoutMatrix(
    'FullScreenEditor',
    (context) => FullScreenEditor(
      title: 'Artikel bearbeiten',
      body: _body(),
      onDone: () {},
      doneLabel: 'Fertig',
      dirty: true,
    ),
    checkTapTargets: true,
  );
}
