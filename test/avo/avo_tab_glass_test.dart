// F5 (Avo-Tab-Gerüst): the floating layer is glass, the conversation stays
// anchored at its end while the keyboard moves, no dimmed voice button
// without a voice mode, privacy opens in the app.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/presentation/screens/avo/avo_tab_screen.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_composer.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_context_chip.dart';
import 'package:shoply/presentation/widgets/design/glass_surface.dart';
import 'package:shoply/presentation/widgets/design/status_row.dart';
import 'package:shoply/presentation/widgets/design/undo_toast.dart';
import 'package:shoply/routes/route_paths.dart';

import '../layout/layout_matrix.dart';
import '../screens/avo/avo_fakes.dart';

const _size = Size(390, 844);

/// The tab with a keyboard inset the test can move ([keyboard]).
Future<void> _pumpWithKeyboard(
  WidgetTester tester, {
  required ValueNotifier<double> keyboard,
  required FakeAvoBackend backend,
}) async {
  await loadLayoutFonts();
  tester.view.physicalSize = _size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ValueListenableBuilder<double>(
      valueListenable: keyboard,
      builder: (context, inset, child) => MediaQuery(
        data: MediaQueryData(
          size: _size,
          devicePixelRatio: 3,
          padding: const EdgeInsets.only(top: 20),
          viewPadding: const EdgeInsets.only(top: 20),
          viewInsets: EdgeInsets.only(bottom: inset),
        ),
        child: child!,
      ),
      child: ProviderScope(
        overrides: avoOverrides(backend: backend),
        child: MaterialApp(
          theme: ThemeData(
            platform: TargetPlatform.iOS,
            fontFamily: 'CupertinoSystemText',
          ),
          home: const AvoDesignScope(
            child: AvoToastHost(child: AvoTabScreen()),
          ),
        ),
      ),
    ),
  );
  await settle(tester);
}

Future<void> _ask(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(EditableText), text);
  await tester.testTextInput.receiveAction(TextInputAction.send);
  await settle(tester);
}

ScrollPosition _position(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable).first).position;

/// Moves the keyboard in a few steps, like its animation, and lets the
/// post-frame anchoring run.
Future<void> _moveKeyboard(
  WidgetTester tester,
  ValueNotifier<double> keyboard,
  double to,
) async {
  final from = keyboard.value;
  for (var step = 1; step <= 4; step++) {
    keyboard.value = from + (to - from) * step / 4;
    await tester.pump();
    await tester.pump();
  }
}

final _longAnswer = List.filled(
  60,
  'Das ist ein langer Satz in einer langen Antwort von Avo.',
).join(' ');

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('P2-5: the keyboard keeps the end of the conversation in view', () {
    testWidgets('read to the end: stays at the end while it opens', (
      tester,
    ) async {
      final keyboard = ValueNotifier<double>(0);
      addTearDown(keyboard.dispose);
      await _pumpWithKeyboard(
        tester,
        keyboard: keyboard,
        backend: FakeAvoBackend([AvoScript.text(_longAnswer)]),
      );
      await _ask(tester, 'Erzähl mir viel');
      await tester.pump(const Duration(seconds: 2));
      final position = _position(tester);
      position.jumpTo(position.maxScrollExtent);
      await tester.pump();

      await _moveKeyboard(tester, keyboard, 300);
      expect(
        position.pixels,
        moreOrLessEquals(position.maxScrollExtent, epsilon: 1),
      );
      await _moveKeyboard(tester, keyboard, 0);
      expect(
        position.pixels,
        moreOrLessEquals(position.maxScrollExtent, epsilon: 1),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('scrolled up: the keyboard does not move the conversation', (
      tester,
    ) async {
      final keyboard = ValueNotifier<double>(0);
      addTearDown(keyboard.dispose);
      await _pumpWithKeyboard(
        tester,
        keyboard: keyboard,
        backend: FakeAvoBackend([AvoScript.text(_longAnswer)]),
      );
      await _ask(tester, 'Erzähl mir viel');
      await tester.pump(const Duration(seconds: 2));
      final position = _position(tester);
      position.jumpTo(position.maxScrollExtent / 2);
      await tester.pump();
      final before = position.pixels;

      await _moveKeyboard(tester, keyboard, 300);
      expect(position.pixels, moreOrLessEquals(before, epsilon: 1));
    });
  });

  group('P1-2: glass at the bottom', () {
    testWidgets('the bottom edge is solid only from the composer middle', (
      tester,
    ) async {
      await pumpAvoAt(tester, width: 390, height: 844, scale: 1);
      final edge = find.byWidgetPredicate((w) {
        if (w is! DecoratedBox) return false;
        final d = w.decoration;
        if (d is! BoxDecoration) return false;
        final g = d.gradient;
        return g is LinearGradient &&
            g.colors.length == 3 &&
            g.colors.first.a == 0 &&
            g.colors[1] == g.colors[2] &&
            g.begin == Alignment.topCenter;
      });
      expect(edge, findsOneWidget);
      final rect = tester.getRect(edge);
      final gradient =
          (tester.widget<DecoratedBox>(edge).decoration as BoxDecoration)
                  .gradient!
              as LinearGradient;
      final solidFrom = rect.top + gradient.stops![1] * rect.height;
      final composer = tester.getRect(find.byType(AvoComposer));
      final placeholder = tester.getRect(find.text('Ask Avo…'));
      // Solid behind the placeholder line, not higher than its top.
      expect(solidFrom, lessThanOrEqualTo(placeholder.top + 1));
      expect(solidFrom, greaterThan(composer.top));
      // A short fade, not a wall behind the whole composer and tab bar.
      expect(rect.top, greaterThan(composer.top - 40));
    });
  });

  group('P2-9: the pinned status band', () {
    testWidgets('sits on glass under the head', (tester) async {
      await pumpAvoAt(tester, width: 390, height: 844, scale: 1, offline: true);
      await _ask(tester, 'Erste Frage');
      await _ask(tester, 'Zweite Frage');
      await tester.pump(const Duration(seconds: 2));
      expect(avoStatusInConversation(tester), isFalse, reason: 'pinned');
      expect(
        find.ancestor(
          of: find.byType(StatusRow),
          matching: find.byType(GlassSurface),
        ),
        findsOneWidget,
      );
    });
  });

  group('P2-10: no dimmed voice button without a voice mode', () {
    testWidgets('empty: hidden; with text: "Send"', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpAvoAt(tester, width: 390, height: 844, scale: 1);
      expect(find.bySemanticsLabel('Start voice mode'), findsNothing);
      await tester.enterText(find.byType(EditableText), 'Hallo');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.getSemantics(find.bySemanticsLabel('Send')),
        isSemantics(isButton: true, isEnabled: true, hasEnabledState: true),
      );
      handle.dispose();
    });
  });

  group('P3-25: the context capsule', () {
    testWidgets('is glass', (tester) async {
      await tester.pumpWidget(
        avoHarness(
          AvoContextChip(name: 'Wocheneinkauf', onRemove: () {}),
          const [],
        ),
      );
      expect(
        find.descendant(
          of: find.byType(AvoContextChip),
          matching: find.byType(GlassSurface),
        ),
        findsOneWidget,
      );
    });
  });

  group('P2-11: privacy', () {
    testWidgets('opens the in-app privacy page, not the browser', (
      tester,
    ) async {
      await loadLayoutFonts();
      tester.view.physicalSize = _size * 3;
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (context, state) => const AvoTabScreen()),
          GoRoute(
            path: RoutePaths.settingsLegalDocument(':doc'),
            builder: (context, state) =>
                Text('legal ${state.pathParameters['doc']}'),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: avoOverrides(backend: FakeAvoBackend()),
          child: MaterialApp.router(
            theme: ThemeData(platform: TargetPlatform.iOS),
            routerConfig: router,
            builder: (context, child) =>
                AvoDesignScope(child: AvoToastHost(child: child!)),
          ),
        ),
      );
      await settle(tester);
      await tester.tap(find.text('Privacy'));
      await settle(tester);
      expect(find.text('legal privacy'), findsOneWidget);
    });
  });
}
