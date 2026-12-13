// NativeTabBar: the Dart side of the real iOS 26 `UITabBar` platform view.
// The engine and `NativeTabBar.swift` are faked on the message channels, so
// these tests check the contract (creation params, `update`, `didSelect`,
// `metrics`), the hit region and the unavailable report, not what UIKit
// draws.
import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/presentation/widgets/design/native_tab_bar.dart';
import 'package:shoply/presentation/widgets/design/success_moment.dart';

import '../../../layout/layout_matrix.dart';

const _items = [
  NativeTabItem(
    label: 'Home',
    symbol: 'house',
    selectedSymbol: 'house.fill',
    id: 'tab.home',
  ),
  NativeTabItem(label: 'Listen', symbol: 'cart', selectedSymbol: 'cart.fill'),
  NativeTabItem(label: 'Avo', symbol: 'sparkles'),
  NativeTabItem(label: 'Rezepte', symbol: 'fork.knife'),
  NativeTabItem(
    label: 'Profil',
    symbol: 'person.crop.circle',
    selectedSymbol: 'person.crop.circle.fill',
  ),
];

/// What UIKit reported on an iPhone 17 Pro (402 pt wide, iOS 26): 83 pt bar
/// plus 14 pt headroom, capsule 21 pt from the sides and the bottom.
const _metricsMap = <String, Object?>{
  'height': 97.0,
  'width': 402.0,
  'barHeight': 83.0,
  'platterLeft': 21.0,
  'platterTop': 14.0,
  'platterRight': 381.0,
  'platterBottom': 76.0,
  'safeBottom': 34.0,
};

const _metrics = NativeTabBarMetrics(
  height: 97,
  width: 402,
  platterLeft: 21,
  platterTop: 14,
  platterRight: 381,
  platterBottom: 76,
);

const _estimatedHeight = 90.0;

final _iOS = TargetPlatformVariant.only(TargetPlatform.iOS);

/// Stands in for the engine's platform view controller and for
/// `NativeTabBarView`: records the `create` call and every call on the
/// view's own channel, and sends native → Dart calls.
class _FakeNative {
  _FakeNative({this.createAnswers = true, this.answer}) {
    _messenger.setMockMethodCallHandler(
      SystemChannels.platform_views,
      _onPlatformViews,
    );
  }

  /// False: `create` never answers, as if UIKit never made the view.
  final bool createAnswers;

  /// Answers a call on the view's channel. May throw a [PlatformException],
  /// a [MissingPluginException] (how the test messenger answers a channel
  /// without a native side) or return a future that never completes.
  /// Without it: `{}` for `metrics` (not measured yet), null otherwise.
  final FutureOr<Object?> Function(MethodCall call)? answer;

  static TestDefaultBinaryMessenger get _messenger =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  int? id;
  String? viewType;
  Map<Object?, Object?>? creationParams;
  int gesturesAccepted = 0;

  /// Dart → native calls on `shoply/tab_bar/<id>`.
  final calls = <MethodCall>[];

  Iterable<MethodCall> get updates => calls.where((c) => c.method == 'update');

  MethodChannel get _view => MethodChannel('${NativeTabBar.viewType}/$id');

  Future<Object?> _onPlatformViews(MethodCall call) async {
    switch (call.method) {
      case 'create':
        final args = call.arguments as Map<Object?, Object?>;
        id = args['id'] as int;
        viewType = args['viewType'] as String;
        final raw = args['params'] as Uint8List?;
        creationParams = raw == null
            ? null
            : const StandardMessageCodec().decodeMessage(
                    ByteData.sublistView(raw),
                  )
                  as Map<Object?, Object?>;
        if (!createAnswers) return Completer<Object?>().future;
        _messenger.setMockMethodCallHandler(_view, (call) async {
          calls.add(call);
          final answer = this.answer;
          if (answer != null) return answer(call);
          return call.method == 'metrics' ? <String, Object?>{} : null;
        });
      case 'acceptGesture':
        gesturesAccepted++;
    }
    return null;
  }

  /// Sends [method] from the native side, as UIKit would.
  Future<void> send(String method, [Object? arguments]) async {
    await _messenger.handlePlatformMessage(
      _view.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall(method, arguments),
      ),
      (_) {},
    );
  }

  void dispose() {
    _messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
    if (id != null) _messenger.setMockMethodCallHandler(_view, null);
  }
}

Widget _bar({
  List<NativeTabItem> items = _items,
  int selectedIndex = 1,
  ValueChanged<int>? onSelect,
  ValueChanged<NativeTabBarMetrics>? onMetrics,
  VoidCallback? onUnavailable,
}) => NativeTabBar(
  items: items,
  selectedIndex: selectedIndex,
  onSelect: onSelect ?? (_) {},
  estimatedHeight: _estimatedHeight,
  onMetrics: onMetrics,
  onUnavailable: onUnavailable,
);

/// Pumps [bar] full width at the bottom of a 402 pt screen, like the shell
/// does, with [behind] filling the screen underneath. Returns once the
/// platform view was asked for ([native] answers, or a default fake).
Future<_FakeNative> _pump(
  WidgetTester tester,
  Widget bar, {
  Brightness brightness = Brightness.light,
  Widget? behind,
  _FakeNative? native,
}) async {
  tester.view.physicalSize = const Size(402 * 3, kLayoutHeight * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final fake = native ?? _FakeNative();
  addTearDown(fake.dispose);

  await tester.pumpWidget(
    layoutHarness(
      LayoutCase(width: 402, scale: 1, brightness: brightness),
      Stack(
        children: [
          if (behind != null) Positioned.fill(child: behind),
          Positioned(left: 0, right: 0, bottom: 0, child: bar),
        ],
      ),
    ),
  );
  // The view is created asynchronously; the next frame shows it.
  await tester.pump();
  expect(fake.id, isNotNull, reason: 'platform view requested');
  return fake;
}

/// Answers the platform channel (haptics) the success moment calls.
void _silencePlatform(WidgetTester tester) {
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (_) async => null,
  );
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
}

double _barHeight(WidgetTester tester) =>
    tester.getSize(find.byType(NativeTabBar)).height;

void main() {
  group('NativeTabBar', () {
    testWidgets(
      'creates the view with items, selection, tint and style (dark theme)',
      (tester) async {
        final native = await _pump(
          tester,
          _bar(selectedIndex: 3),
          brightness: Brightness.dark,
        );

        expect(native.viewType, NativeTabBar.viewType);
        final params = native.creationParams!;
        expect(params['selectedIndex'], 3);
        expect(params['style'], 'dark');
        expect(params['tint'], AvoColors.dark.tint.toARGB32());
        expect(params['items'], [
          {
            'title': 'Home',
            'symbol': 'house',
            'selectedSymbol': 'house.fill',
            'accessibilityId': 'tab.home',
          },
          {'title': 'Listen', 'symbol': 'cart', 'selectedSymbol': 'cart.fill'},
          // Without a selected symbol the plain one is sent for both.
          {'title': 'Avo', 'symbol': 'sparkles', 'selectedSymbol': 'sparkles'},
          {
            'title': 'Rezepte',
            'symbol': 'fork.knife',
            'selectedSymbol': 'fork.knife',
          },
          {
            'title': 'Profil',
            'symbol': 'person.crop.circle',
            'selectedSymbol': 'person.crop.circle.fill',
          },
        ]);
        // Until UIKit reports, the caller's estimate holds.
        expect(_barHeight(tester), _estimatedHeight);
      },
      variant: _iOS,
    );

    testWidgets('light theme sends the light style', (tester) async {
      final native = await _pump(tester, _bar());

      expect(native.creationParams!['style'], 'light');
      expect(native.creationParams!['tint'], AvoColors.light.tint.toARGB32());
    }, variant: _iOS);

    testWidgets(
      'didSelect reports the tab, also the selected one; bad indexes are '
      'ignored',
      (tester) async {
        final selected = <int>[];
        final native = await _pump(
          tester,
          _bar(selectedIndex: 1, onSelect: selected.add),
        );

        await native.send('didSelect', 3);
        await native.send('didSelect', 1);
        await native.send('didSelect', 5);
        await native.send('didSelect', -1);
        await native.send('didSelect', '2');
        await native.send('didSelect');

        expect(selected, [3, 1]);
      },
      variant: _iOS,
    );

    testWidgets('metrics resize the box and reach onMetrics once per change', (
      tester,
    ) async {
      final reported = <NativeTabBarMetrics>[];
      final native = await _pump(tester, _bar(onMetrics: reported.add));
      expect(_barHeight(tester), _estimatedHeight);

      await native.send('metrics', _metricsMap);
      await tester.pump();

      expect(_barHeight(tester), 97);
      expect(reported, [_metrics]);

      // The same numbers again (a new map): no second call.
      await native.send('metrics', Map<String, Object?>.of(_metricsMap));
      await tester.pump();
      expect(reported, hasLength(1));

      // A real change (bold text, larger bar) is passed on.
      await native.send('metrics', {
        ..._metricsMap,
        'height': 101.0,
        'barHeight': 87.0,
        'platterBottom': 80.0,
      });
      await tester.pump();
      expect(_barHeight(tester), 101);
      expect(reported, hasLength(2));
      expect(reported.last.capsuleHeight, 66);
    }, variant: _iOS);

    testWidgets('invalid metrics are ignored', (tester) async {
      final reported = <NativeTabBarMetrics>[];
      final native = await _pump(tester, _bar(onMetrics: reported.add));

      // Before its first layout the bar has a size but no capsule.
      await native.send('metrics', {'height': 97.0, 'width': 402.0});
      await native.send('metrics', <String, Object?>{});
      await native.send('metrics', 'nonsense');
      await native.send('metrics', {..._metricsMap, 'platterRight': 500.0});
      await tester.pump();

      expect(reported, isEmpty);
      expect(_barHeight(tester), _estimatedHeight);
    }, variant: _iOS);

    testWidgets(
      'a new selection sends one update, an equal rebuild sends none',
      (tester) async {
        var index = 1;
        late StateSetter setOuter;
        final native = await _pump(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              setOuter = setState;
              return _bar(selectedIndex: index);
            },
          ),
        );
        native.calls.clear();

        setOuter(() => index = 4);
        await tester.pump();

        expect(native.updates, hasLength(1));
        final update = native.updates.single.arguments as Map;
        expect(update['selectedIndex'], 4);
        expect(update['items'], hasLength(_items.length));
        expect(update['style'], 'light');
        expect(update['tint'], AvoColors.light.tint.toARGB32());

        setOuter(() {});
        await tester.pump();
        await tester.pump();

        expect(native.updates, hasLength(1));
      },
      variant: _iOS,
    );

    testWidgets(
      'after metrics only the capsule takes touches; headroom, margins and '
      'the home indicator area reach the content underneath',
      (tester) async {
        var behind = 0;
        final native = await _pump(
          tester,
          _bar(),
          behind: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => behind++,
          ),
        );

        // Before the first metrics the whole box is the tab bar's.
        var box = tester.getRect(find.byType(NativeTabBar));
        await tester.tapAt(box.topLeft + const Offset(201, 5));
        expect(behind, 0);
        expect(native.gesturesAccepted, 1);

        await native.send('metrics', _metricsMap);
        await tester.pump();
        box = tester.getRect(find.byType(NativeTabBar));
        expect(box.height, 97);
        expect(box.bottom, kLayoutHeight);

        // Headroom above the capsule (platterTop 14).
        await tester.tapAt(box.topLeft + const Offset(201, 7));
        expect(behind, 1);
        // Side margin left of the capsule (platterLeft 21).
        await tester.tapAt(box.topLeft + const Offset(10, 45));
        expect(behind, 2);
        // Home indicator area below the capsule (platterBottom 76).
        await tester.tapAt(box.topLeft + const Offset(201, 88));
        expect(behind, 3);

        // Inside the capsule: UIKit's.
        await tester.tapAt(box.topLeft + const Offset(201, 45));
        await tester.tapAt(box.topLeft + const Offset(25, 20));
        expect(behind, 3);
        expect(native.gesturesAccepted, 3);
      },
      variant: _iOS,
    );

    testWidgets('a theme change sends the new style and tint', (tester) async {
      var brightness = Brightness.light;
      late StateSetter setOuter;
      final native = await _pump(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            setOuter = setState;
            // How the app switches: a plain Theme above the shell (app.dart).
            return Theme(
              data: ThemeData(brightness: brightness),
              child: _bar(),
            );
          },
        ),
      );
      expect(native.creationParams!['style'], 'light');
      native.calls.clear();

      setOuter(() => brightness = Brightness.dark);
      await tester.pump();

      expect(native.updates, hasLength(1));
      final update = native.updates.single.arguments as Map;
      expect(update['style'], 'dark');
      expect(update['tint'], AvoColors.dark.tint.toARGB32());
      expect(update['selectedIndex'], 1);
    }, variant: _iOS);

    testWidgets('new titles (a language switch) are sent', (tester) async {
      const english = [
        NativeTabItem(
          label: 'Home',
          symbol: 'house',
          selectedSymbol: 'house.fill',
          id: 'tab.home',
        ),
        NativeTabItem(
          label: 'Lists',
          symbol: 'cart',
          selectedSymbol: 'cart.fill',
        ),
        NativeTabItem(label: 'Avo', symbol: 'sparkles'),
        NativeTabItem(label: 'Recipes', symbol: 'fork.knife'),
        NativeTabItem(
          label: 'Profile',
          symbol: 'person.crop.circle',
          selectedSymbol: 'person.crop.circle.fill',
        ),
      ];
      var items = _items;
      late StateSetter setOuter;
      final native = await _pump(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            setOuter = setState;
            return _bar(items: items);
          },
        ),
      );
      native.calls.clear();

      setOuter(() => items = english);
      await tester.pump();

      expect(native.updates, hasLength(1));
      final update = native.updates.single.arguments as Map;
      expect(
        [for (final item in update['items'] as List) (item as Map)['title']],
        ['Home', 'Lists', 'Avo', 'Recipes', 'Profile'],
      );
      expect(update['selectedIndex'], 1);
    }, variant: _iOS);

    testWidgets('a failed update is sent again after the next frame', (
      tester,
    ) async {
      var failures = 0;
      var unavailable = 0;
      late StateSetter setOuter;
      final native = await _pump(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            setOuter = setState;
            return _bar(onUnavailable: () => unavailable++);
          },
        ),
        native: _FakeNative(
          answer: (call) {
            if (call.method == 'update' && failures == 0) {
              failures++;
              throw PlatformException(code: 'busy');
            }
            return call.method == 'metrics' ? <String, Object?>{} : null;
          },
        ),
      );
      await tester.pump();
      // The update sent right after creation failed; the check after the
      // next frame sends the same params again, no rebuild needed.
      expect(failures, 1);
      expect(native.updates, hasLength(2));
      expect(native.updates.last.arguments, native.updates.first.arguments);

      // Delivered now: an equal rebuild sends nothing.
      setOuter(() {});
      await tester.pump();
      expect(native.updates, hasLength(2));
      // A failing update is no reason to give up on the bar.
      expect(unavailable, 0);
    }, variant: _iOS);

    testWidgets(
      'didSelect: a tap Dart takes is confirmed once, one it discards snaps '
      'native back to selectedIndex',
      (tester) async {
        var index = 1;
        late StateSetter setOuter;
        final native = await _pump(
          tester,
          StatefulBuilder(
            builder: (context, setState) {
              setOuter = setState;
              return _bar(
                selectedIndex: index,
                onSelect: (i) {
                  // Tab 3 is refused, as when its module was just turned off.
                  if (i != 3) setOuter(() => index = i);
                },
              );
            },
          ),
        );
        Object? sentIndex() =>
            (native.updates.single.arguments as Map)['selectedIndex'];

        native.calls.clear();
        await native.send('didSelect', 3);
        // One frame for the shell to follow, one to resend Dart's state.
        await tester.pump();
        await tester.pump();
        expect(native.updates, hasLength(1));
        expect(sentIndex(), 1);

        // Past Dart's tabs (UIKit still showed more of them).
        native.calls.clear();
        await native.send('didSelect', 7);
        // One frame for the shell to follow, one to resend Dart's state.
        await tester.pump();
        await tester.pump();
        expect(native.updates, hasLength(1));
        expect(sentIndex(), 1);

        // Taken: one update with the new tab.
        native.calls.clear();
        await native.send('didSelect', 4);
        await tester.pump();
        expect(native.updates, hasLength(1));
        expect(sentIndex(), 4);
      },
      variant: _iOS,
    );

    group('covered: Flutter content over the capsule', () {
      Object? lastCovered(_FakeNative native) =>
          (native.updates.last.arguments as Map)['covered'];

      testWidgets(
        'a full-screen route covers the bar while it slides in, leaves it '
        'unpainted (not covered) once it is up, and the pop uncovers it in its '
        'first frame, not after the exit animation',
        (tester) async {
          tester.view.physicalSize = const Size(402 * 3, kLayoutHeight * 3);
          tester.view.devicePixelRatio = 3;
          addTearDown(tester.view.reset);
          final native = _FakeNative();
          addTearDown(native.dispose);
          final navigator = GlobalKey<NavigatorState>();
          await tester.pumpWidget(
            MaterialApp(
              navigatorKey: navigator,
              home: Stack(
                children: [
                  Positioned(left: 0, right: 0, bottom: 0, child: _bar()),
                ],
              ),
            ),
          );
          await tester.pump();
          expect(native.creationParams!['covered'], isFalse);
          expect(lastCovered(native), isFalse);

          // Like the cooking mode: a cover from the bottom on the root
          // navigator.
          unawaited(
            navigator.currentState!.push(
              CupertinoPageRoute<void>(
                fullscreenDialog: true,
                builder: (_) => const ColoredBox(color: Color(0xFF000000)),
              ),
            ),
          );
          await tester.pump();
          expect(
            lastCovered(native),
            isTrue,
            reason: 'covered from the first frame',
          );
          await tester.pumpAndSettle();
          expect(
            lastCovered(native),
            isFalse,
            reason:
                'offstage under the opaque route the bar is not painted; it '
                'must come back on the direct path, not the delayed one',
          );
          expect(find.byType(NativeTabBar), findsNothing);

          navigator.currentState!.pop();
          await tester.pump();
          expect(
            lastCovered(native),
            isFalse,
            reason:
                'the leaving route ignores touches from the start of the '
                'pop, so a tap on a tab must already reach the bar',
          );
          await tester.pumpAndSettle();
          expect(lastCovered(native), isFalse);
        },
        variant: _iOS,
      );

      testWidgets('a dialog covers the bar until it is closed', (tester) async {
        final native = await _pump(tester, _bar());
        unawaited(
          showDialog<void>(
            context: tester.element(find.byType(NativeTabBar)),
            builder: (_) => const Center(child: Text('Sicher?')),
          ),
        );
        await tester.pumpAndSettle();
        expect(lastCovered(native), isTrue);

        Navigator.of(tester.element(find.text('Sicher?'))).pop();
        await tester.pumpAndSettle();
        expect(lastCovered(native), isFalse);
      }, variant: _iOS);

      testWidgets(
        'the success moment (an overlay entry, no route) covers the bar while '
        'it shows',
        (tester) async {
          _silencePlatform(tester);
          final native = await _pump(tester, _bar());
          var gone = false;
          unawaited(
            showSuccessMoment(
              tester.element(find.byType(NativeTabBar)),
              title: 'Einkauf gespeichert.',
            ).then((_) => gone = true),
          );
          await tester.pump();
          expect(lastCovered(native), isTrue);

          for (var i = 0; i < 30 && !gone; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          await tester.pump();
          expect(gone, isTrue);
          expect(lastCovered(native), isFalse);
        },
        variant: _iOS,
      );

      testWidgets(
        'content over part of the capsule covers it; content above the '
        'capsule, in the headroom or see-through over it does not',
        (tester) async {
          final native = await _pump(
            tester,
            _bar(),
            native: _FakeNative(
              answer: (call) => call.method == 'metrics' ? _metricsMap : null,
            ),
          );
          await tester.pump();
          final overlay = Overlay.of(
            tester.element(find.byType(NativeTabBar)),
            rootOverlay: true,
          );
          final barTop = tester.getTopLeft(find.byType(NativeTabBar)).dy;

          Future<bool?> coveredWith(Widget layer) async {
            final entry = OverlayEntry(builder: (_) => layer);
            overlay.insert(entry);
            await tester.pump();
            final covered = lastCovered(native) as bool?;
            entry.remove();
            entry.dispose();
            await tester.pump();
            expect(lastCovered(native), isFalse);
            return covered;
          }

          Widget tappable({double? top, double? bottom, double? height}) =>
              Positioned(
                left: 0,
                right: 0,
                top: top,
                bottom: bottom,
                height: height,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {},
                ),
              );

          // A toast resting above the bar.
          expect(
            await coveredWith(
              Stack(children: [tappable(top: barTop - 80, height: 60)]),
            ),
            isFalse,
          );
          // Only the lens headroom above the capsule (14 pt).
          expect(
            await coveredWith(
              Stack(children: [tappable(top: barTop, height: 12)]),
            ),
            isFalse,
          );
          // A toast whose lower edge just reaches over the capsule's top.
          expect(
            await coveredWith(
              Stack(children: [tappable(top: barTop - 40, height: 58)]),
            ),
            isTrue,
          );
          // Something over the rounded right end only.
          expect(
            await coveredWith(
              Stack(
                children: [
                  Positioned(
                    right: 0,
                    width: 30,
                    top: barTop,
                    height: 97,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {},
                    ),
                  ),
                ],
              ),
            ),
            isTrue,
          );
          // A layer that ignores touches.
          expect(
            await coveredWith(
              const IgnorePointer(
                child: ColoredBox(
                  color: Color(0xFF000000),
                  child: SizedBox.expand(),
                ),
              ),
            ),
            isFalse,
          );
          // A toast rising through the lower part of the capsule.
          expect(
            await coveredWith(
              Stack(children: [tappable(top: barTop + 60, height: 80)]),
            ),
            isTrue,
          );
          // A see-through layer over everything that lets touches through.
          expect(
            await coveredWith(
              GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () {},
                child: const SizedBox.expand(),
              ),
            ),
            isFalse,
          );
        },
        variant: _iOS,
      );

      testWidgets(
        'a bar offstage under the keyboard is not covered, and covered again '
        'when it comes back under a dialog',
        (tester) async {
          var offstage = false;
          late StateSetter setOuter;
          final native = await _pump(
            tester,
            StatefulBuilder(
              builder: (context, setState) {
                setOuter = setState;
                return Offstage(offstage: offstage, child: _bar());
              },
            ),
          );
          unawaited(
            showDialog<void>(
              context: tester.element(find.byType(NativeTabBar)),
              builder: (_) => const Center(child: Text('Name')),
            ),
          );
          await tester.pumpAndSettle();
          expect(lastCovered(native), isTrue);

          // The keyboard comes up: the shell takes the bar offstage.
          setOuter(() => offstage = true);
          await tester.pump();
          await tester.pump();
          expect(lastCovered(native), isFalse);

          // The keyboard goes, the dialog is still there.
          setOuter(() => offstage = false);
          await tester.pump();
          await tester.pump();
          expect(lastCovered(native), isTrue);

          Navigator.of(tester.element(find.text('Name'))).pop();
          await tester.pumpAndSettle();
          expect(lastCovered(native), isFalse);
        },
        variant: _iOS,
      );
    });

    testWidgets(
      'implausible capsule: the whole bar takes touches, the headroom stays '
      'with the content',
      (tester) async {
        var behind = 0;
        final reported = <NativeTabBarMetrics>[];
        final native = await _pump(
          tester,
          _bar(onMetrics: reported.add),
          behind: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => behind++,
          ),
        );

        // A 20 × 20 "capsule": the lens or a shadow, not the platter.
        await native.send('metrics', {
          ..._metricsMap,
          'platterLeft': 191.0,
          'platterTop': 40.0,
          'platterRight': 211.0,
          'platterBottom': 60.0,
        });
        await tester.pump();
        expect(reported, hasLength(1));
        expect(reported.single.isFallback, isTrue);
        expect(
          reported.single.capsuleRect,
          const Rect.fromLTRB(0, 14, 402, 97),
        );
        final box = tester.getRect(find.byType(NativeTabBar));
        expect(box.height, 97);

        // The headroom (top 14 pt) is the content's.
        await tester.tapAt(box.topLeft + const Offset(201, 7));
        expect(behind, 1);

        // Anywhere in the bar is UIKit's: edges and home indicator area too.
        final accepted = native.gesturesAccepted;
        await tester.tapAt(box.topLeft + const Offset(4, 20));
        await tester.tapAt(box.topLeft + const Offset(398, 50));
        await tester.tapAt(box.topLeft + const Offset(201, 92));
        await tester.tapAt(box.topLeft + const Offset(201, 45));
        expect(behind, 1);
        expect(native.gesturesAccepted, accepted + 4);
      },
      variant: _iOS,
    );

    testWidgets('platterFallback from UIKit: the whole bar takes touches', (
      tester,
    ) async {
      final reported = <NativeTabBarMetrics>[];
      final native = await _pump(tester, _bar(onMetrics: reported.add));

      await native.send('metrics', {..._metricsMap, 'platterFallback': 1.0});
      await tester.pump();

      expect(reported.single.isFallback, isTrue);
      expect(reported.single.capsuleRect, const Rect.fromLTRB(0, 14, 402, 97));
    }, variant: _iOS);

    testWidgets('after dispose native calls no longer reach the widget', (
      tester,
    ) async {
      final selected = <int>[];
      final native = await _pump(tester, _bar(onSelect: selected.add));

      await tester.pumpWidget(const SizedBox());
      await native.send('didSelect', 2);

      expect(selected, isEmpty);
    }, variant: _iOS);
  });

  group('NativeTabBar unavailable', () {
    testWidgets('never created: onUnavailable once, after the timeout', (
      tester,
    ) async {
      var unavailable = 0;
      await _pump(
        tester,
        _bar(onUnavailable: () => unavailable++),
        native: _FakeNative(createAnswers: false),
      );

      await tester.pump(const Duration(seconds: 3));
      expect(unavailable, 0);
      await tester.pump(const Duration(seconds: 2));
      expect(unavailable, 1);
      await tester.pump(const Duration(seconds: 30));
      expect(unavailable, 1);
    }, variant: _iOS);

    testWidgets('metrics fails: onUnavailable once', (tester) async {
      var unavailable = 0;
      await _pump(
        tester,
        _bar(onUnavailable: () => unavailable++),
        native: _FakeNative(
          answer: (call) {
            if (call.method == 'metrics') {
              throw PlatformException(code: 'gone');
            }
            return null;
          },
        ),
      );
      await tester.pump();
      expect(unavailable, 1);

      await tester.pump(const Duration(seconds: 30));
      expect(unavailable, 1);
    }, variant: _iOS);

    testWidgets('metrics never answers: onUnavailable after the timeout', (
      tester,
    ) async {
      var unavailable = 0;
      await _pump(
        tester,
        _bar(onUnavailable: () => unavailable++),
        native: _FakeNative(
          answer: (call) =>
              call.method == 'metrics' ? Completer<Object?>().future : null,
        ),
      );

      await tester.pump(const Duration(seconds: 3));
      expect(unavailable, 0);
      await tester.pump(const Duration(seconds: 2));
      expect(unavailable, 1);
      await tester.pump(const Duration(seconds: 30));
      expect(unavailable, 1);
    }, variant: _iOS);

    testWidgets('no native side on the view channel (MissingPluginException): '
        'onUnavailable once', (tester) async {
      var unavailable = 0;
      final native = await _pump(
        tester,
        _bar(onUnavailable: () => unavailable++),
        native: _FakeNative(answer: (_) => throw MissingPluginException()),
      );
      await tester.pump();
      // Both the first update and metrics failed; one report.
      expect(
        native.calls.map((c) => c.method),
        containsAll(['update', 'metrics']),
      );
      expect(unavailable, 1);

      await tester.pump(const Duration(seconds: 30));
      expect(unavailable, 1);
    }, variant: _iOS);

    testWidgets(
      'a working view is never reported, also while it answers {} and is '
      'not measured yet',
      (tester) async {
        var unavailable = 0;
        final native = await _pump(
          tester,
          _bar(onUnavailable: () => unavailable++),
        );
        await tester.pump(const Duration(seconds: 30));
        expect(native.calls.map((c) => c.method), contains('metrics'));
        expect(unavailable, 0);

        await native.send('metrics', _metricsMap);
        await tester.pump(const Duration(seconds: 30));
        expect(unavailable, 0);
      },
      variant: _iOS,
    );

    testWidgets('unmounted before the timeout: no callback', (tester) async {
      var unavailable = 0;
      await _pump(
        tester,
        _bar(onUnavailable: () => unavailable++),
        native: _FakeNative(createAnswers: false),
      );
      await tester.pump(const Duration(seconds: 2));

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 30));

      expect(unavailable, 0);
    }, variant: _iOS);
  });

  group('NativeTabBarMetrics', () {
    test('reads the iPhone 17 Pro numbers', () {
      final metrics = NativeTabBarMetrics.fromMap(_metricsMap);

      expect(metrics, _metrics);
      expect(metrics!.hashCode, _metrics.hashCode);
      expect(metrics.capsuleBottom, 21);
      expect(metrics.capsuleHeight, 62);
      expect(metrics.capsuleSide, 21);
      expect(metrics.capsuleRect, const Rect.fromLTRB(21, 14, 381, 76));
      // The capsule rests right below the headroom.
      expect(metrics.platterTop, NativeTabBar.lensHeadroom);
      expect(metrics.isFallback, isFalse);
      // UIKit saying it found the capsule changes nothing.
      expect(
        NativeTabBarMetrics.fromMap({..._metricsMap, 'platterFallback': 0.0}),
        _metrics,
      );
    });

    test('accepts ints and ignores extra keys', () {
      final metrics = NativeTabBarMetrics.fromMap({
        'height': 97,
        'width': 402,
        'platterLeft': 21,
        'platterTop': 14,
        'platterRight': 381,
        'platterBottom': 76,
        'lens': 'whatever',
      });

      expect(metrics, _metrics);
    });

    test('capsuleSide is the smaller margin', () {
      const metrics = NativeTabBarMetrics(
        height: 97,
        width: 402,
        platterLeft: 20,
        platterTop: 14,
        platterRight: 380,
        platterBottom: 76,
      );

      expect(metrics.capsuleSide, 20);
      expect(
        const NativeTabBarMetrics(
          height: 97,
          width: 402,
          platterLeft: 24,
          platterTop: 14,
          platterRight: 384,
          platterBottom: 76,
        ).capsuleSide,
        18,
      );
    });

    test('a capsule touching the view edges is valid', () {
      final metrics = NativeTabBarMetrics.fromMap({
        ..._metricsMap,
        'platterLeft': 0.0,
        'platterTop': 0.0,
        'platterRight': 402.0,
        'platterBottom': 97.0,
      });

      expect(metrics, isNotNull);
      expect(metrics!.capsuleSide, 0);
      expect(metrics.capsuleBottom, 0);
      // Taller than the bar, so not trusted: the whole bar below the
      // headroom takes touches.
      expect(metrics.isFallback, isTrue);
      expect(metrics.capsuleRect, const Rect.fromLTRB(0, 14, 402, 97));
    });

    test('implausible capsules become the whole bar', () {
      const wholeBar = NativeTabBarMetrics(
        height: 97,
        width: 402,
        platterLeft: 0,
        platterTop: 14,
        platterRight: 402,
        platterBottom: 97,
        isFallback: true,
      );
      Map<String, Object?> capsule(double l, double t, double r, double b) => {
        ..._metricsMap,
        'platterLeft': l,
        'platterTop': t,
        'platterRight': r,
        'platterBottom': b,
      };

      final cases = <String, Map<String, Object?>>{
        '20 x 20 (the lens or a shadow)': capsule(191, 40, 211, 60),
        'lower than a touch target': capsule(21, 40, 381, 76),
        'taller than the bar': capsule(21, 0, 381, 97),
        'narrower than its tabs (5 x 44)': capsule(150, 14, 300, 76),
        'reaching into the headroom': capsule(21, 5, 381, 70),
        'marked by UIKit': {..._metricsMap, 'platterFallback': 1.0},
        // Without barHeight the bar is the view minus the headroom.
        'no barHeight': Map<String, Object?>.of(capsule(191, 40, 211, 60))
          ..remove('barHeight'),
      };
      for (final entry in cases.entries) {
        expect(
          NativeTabBarMetrics.fromMap(entry.value, tabCount: 5),
          wholeBar,
          reason: entry.key,
        );
      }

      // An iPad in regular width: a centred capsule far narrower than half
      // the bar is still the capsule (5 tabs x 44 pt fit).
      final ipad = NativeTabBarMetrics.fromMap({
        'height': 88.0,
        'width': 1180.0,
        'barHeight': 74.0,
        'platterLeft': 340.0,
        'platterTop': 20.0,
        'platterRight': 840.0,
        'platterBottom': 70.0,
      }, tabCount: 5);
      expect(ipad?.isFallback, isFalse);
      expect(ipad?.capsuleRect, const Rect.fromLTRB(340, 20, 840, 70));

      // What the shell hands to ShellInsets.
      expect(wholeBar.capsuleBottom, 0);
      expect(wholeBar.capsuleHeight, 83);
      expect(wholeBar.capsuleSide, 0);
    });

    test('a malformed barHeight is rejected', () {
      for (final value in <Object>['83', double.nan, -1.0, 0.0, 120.0]) {
        expect(
          NativeTabBarMetrics.fromMap({..._metricsMap, 'barHeight': value}),
          isNull,
          reason: '$value',
        );
      }
    });

    test('rejects incomplete, empty or impossible maps', () {
      Map<String, Object?> without(String key) =>
          Map<String, Object?>.of(_metricsMap)..remove(key);
      Map<String, Object?> change(String key, Object? value) => {
        ..._metricsMap,
        key: value,
      };

      final bad = <String, Object?>{
        'null': null,
        'not a map': 'metrics',
        'a list': [97.0, 402.0],
        'empty': <String, Object?>{},
        for (final key in [
          'height',
          'width',
          'platterLeft',
          'platterTop',
          'platterRight',
          'platterBottom',
        ])
          'no $key': without(key),
        'zero height': change('height', 0.0),
        'zero width': change('width', 0.0),
        'negative height': change('height', -97.0),
        'NaN height': change('height', double.nan),
        'infinite width': change('width', double.infinity),
        'text value': change('platterTop', '14'),
        'empty capsule (width)': change('platterRight', 21.0),
        'empty capsule (height)': change('platterBottom', 14.0),
        'right of left': change('platterRight', 10.0),
        'bottom above top': change('platterBottom', 10.0),
        'left outside': change('platterLeft', -5.0),
        'top outside': change('platterTop', -5.0),
        'right outside': change('platterRight', 410.0),
        'bottom outside': change('platterBottom', 120.0),
      };

      for (final entry in bad.entries) {
        expect(
          NativeTabBarMetrics.fromMap(entry.value),
          isNull,
          reason: entry.key,
        );
      }
    });

    test('equality covers every field', () {
      const base = _metrics;
      final variants = [
        const NativeTabBarMetrics(
          height: 98,
          width: 402,
          platterLeft: 21,
          platterTop: 14,
          platterRight: 381,
          platterBottom: 76,
        ),
        const NativeTabBarMetrics(
          height: 97,
          width: 403,
          platterLeft: 21,
          platterTop: 14,
          platterRight: 381,
          platterBottom: 76,
        ),
        const NativeTabBarMetrics(
          height: 97,
          width: 402,
          platterLeft: 22,
          platterTop: 14,
          platterRight: 381,
          platterBottom: 76,
        ),
        const NativeTabBarMetrics(
          height: 97,
          width: 402,
          platterLeft: 21,
          platterTop: 15,
          platterRight: 381,
          platterBottom: 76,
        ),
        const NativeTabBarMetrics(
          height: 97,
          width: 402,
          platterLeft: 21,
          platterTop: 14,
          platterRight: 382,
          platterBottom: 76,
        ),
        const NativeTabBarMetrics(
          height: 97,
          width: 402,
          platterLeft: 21,
          platterTop: 14,
          platterRight: 381,
          platterBottom: 77,
        ),
        const NativeTabBarMetrics(
          height: 97,
          width: 402,
          platterLeft: 21,
          platterTop: 14,
          platterRight: 381,
          platterBottom: 76,
          isFallback: true,
        ),
      ];
      for (final other in variants) {
        expect(other, isNot(base));
      }
    });
  });

  // Every width and text size: the box at the bottom of the screen never
  // overflows (UIKit draws the labels, so there is no Flutter text to clip).
  group('layout', () {
    late _FakeNative native;
    setUp(() => native = _FakeNative());
    tearDown(() => native.dispose());
    layoutMatrix(
      'NativeTabBar',
      (context) => SizedBox(
        width: double.infinity,
        height: 200,
        child: Stack(
          children: [Positioned(left: 0, right: 0, bottom: 0, child: _bar())],
        ),
      ),
    );
  });
}
