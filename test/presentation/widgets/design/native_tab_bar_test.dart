// NativeTabBar: the Dart side of the real iOS 26 `UITabBar` platform view.
// The engine and `NativeTabBar.swift` are faked on the message channels, so
// these tests check the contract (creation params, `update`, `didSelect`,
// `metrics`) and the hit region, not what UIKit draws.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/presentation/widgets/design/native_tab_bar.dart';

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
  _FakeNative() {
    _messenger.setMockMethodCallHandler(
      SystemChannels.platform_views,
      _onPlatformViews,
    );
  }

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
        _messenger.setMockMethodCallHandler(_view, (call) async {
          calls.add(call);
          return null;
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
  int selectedIndex = 1,
  ValueChanged<int>? onSelect,
  ValueChanged<NativeTabBarMetrics>? onMetrics,
}) => NativeTabBar(
  items: _items,
  selectedIndex: selectedIndex,
  onSelect: onSelect ?? (_) {},
  estimatedHeight: _estimatedHeight,
  onMetrics: onMetrics,
);

/// Pumps [bar] full width at the bottom of a 402 pt screen, like the shell
/// does, with [behind] filling the screen underneath. Returns once the
/// platform view exists.
Future<_FakeNative> _pump(
  WidgetTester tester,
  Widget bar, {
  Brightness brightness = Brightness.light,
  Widget? behind,
}) async {
  tester.view.physicalSize = const Size(402 * 3, kLayoutHeight * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final native = _FakeNative();
  addTearDown(native.dispose);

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
  expect(native.id, isNotNull, reason: 'platform view created');
  return native;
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
          children: [
            Positioned(left: 0, right: 0, bottom: 0, child: _bar()),
          ],
        ),
      ),
    );
  });
}
