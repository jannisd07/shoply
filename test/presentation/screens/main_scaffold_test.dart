import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/modules/app_modules.dart';
import 'package:shoply/presentation/screens/main_scaffold.dart';
import 'package:shoply/presentation/state/auth_provider.dart';
import 'package:shoply/presentation/widgets/design/app_tab_bar.dart';
import 'package:shoply/presentation/widgets/design/native_tab_bar.dart';
import 'package:shoply/routes/app_branch.dart';

class _Store implements ModuleStore {
  _Store(this.local);
  Map<String, dynamic>? local;
  @override
  Future<Map<String, dynamic>?> readLocal() async => local;
  @override
  Future<void> writeLocal(Map<String, bool> json) async => local = json;
  @override
  Future<bool?> readLegacyCalories() async => null;
  @override
  Future<Map<String, dynamic>?> readRemote() async => null;
  @override
  Future<void> writeRemote(Map<String, bool> json) async {}
}

/// What a page inside a tab saw of the shell on its last build.
typedef _Seen = ({
  double tabBarBottom,
  double tabBarHeight,
  double tabBarSide,
  double tabBarTop,
  double paddingBottom,
});

final Map<String, _Seen> _seen = {};

/// A counter page, to see that tab state survives switching. Also records
/// [ShellInsets] and the bottom padding the shell gives the tab.
class _Counter extends StatefulWidget {
  const _Counter(this.name);
  final String name;
  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int taps = 0;
  @override
  Widget build(BuildContext context) {
    _seen[widget.name] = (
      tabBarBottom: ShellInsets.tabBarBottom(context),
      tabBarHeight: ShellInsets.tabBarHeight(context),
      tabBarSide: ShellInsets.tabBarSide(context),
      tabBarTop: ShellInsets.tabBarTop(context),
      paddingBottom: MediaQuery.paddingOf(context).bottom,
    );
    return Center(
      child: TextButton(
        onPressed: () => setState(() => taps++),
        child: Text('${widget.name} $taps'),
      ),
    );
  }
}

/// A long list, for scrolling the tab back to the top.
class _LongList extends StatelessWidget {
  const _LongList();
  @override
  Widget build(BuildContext context) => ListView.builder(
        itemCount: 100,
        itemBuilder: (_, i) => SizedBox(height: 60, child: Text('row $i')),
      );
}

GoRouter _router() {
  GoRoute root(String path, String name, {List<RouteBase> routes = const []}) =>
      GoRoute(
        path: path,
        builder: (_, _) => _Counter(name),
        routes: routes,
      );
  return GoRouter(
    initialLocation: '/home',
    routes: [
      StatefulShellRoute(
        builder: (context, state, shell) =>
            MainScaffold(navigationShell: shell, location: state.fullPath),
        navigatorContainerBuilder: (context, shell, children) =>
            ShellBranchContainer(
              currentIndex: shell.currentIndex,
              children: children,
            ),
        branches: [
          StatefulShellBranch(routes: [root('/home', 'home')]),
          StatefulShellBranch(routes: [
            root('/lists', 'lists', routes: [
              GoRoute(
                path: ':id',
                builder: (_, s) => Text('list ${s.pathParameters['id']}'),
              ),
            ]),
          ]),
          StatefulShellBranch(routes: [root('/avo', 'avo')]),
          StatefulShellBranch(routes: [root('/recipes', 'recipes')]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/profile', builder: (_, _) => const _LongList()),
          ]),
        ],
      ),
    ],
  );
}

Future<GoRouter> _pump(WidgetTester tester, {bool avoOn = true}) async {
  SharedPreferences.setMockInitialValues({});
  final router = _router();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authUserIdProvider.overrideWith((ref) => null),
      moduleStoreProvider.overrideWithValue(_Store({'avo': avoOn})),
    ],
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
  return router;
}

/// How the faked native tab bar behaves.
enum _Native {
  /// Answers every call, like a working `UITabBar`.
  works,

  /// `create` never answers: the platform view never appears.
  hangs,

  /// The view is created, but its first `metrics` call fails.
  fails,
}

/// A minimal stand-in for UIKit's platform views (like Flutter's own
/// `FakeIosPlatformViewsController`): records `create` and answers every
/// call on a created view's channel: `metrics` with `{}` (not measured yet),
/// `update` with null.
class _FakeUiKitViews {
  _FakeUiKitViews([this.native = _Native.works]) {
    _messenger.setMockMethodCallHandler(
      SystemChannels.platform_views,
      _onPlatformViews,
    );
    addTearDown(() {
      _messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
      for (final channel in _channels) {
        _messenger.setMockMethodCallHandler(channel, null);
      }
    });
  }

  static TestDefaultBinaryMessenger get _messenger =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  final _Native native;

  /// View type per created view id.
  final Map<int, String> viewTypes = {};

  /// Per view id: the creation params, then every `update`.
  final Map<int, List<Map<Object?, Object?>>> params = {};

  final List<MethodChannel> _channels = [];

  /// The id of the one tab bar view.
  int get tabBarId => viewTypes.entries
      .singleWhere((e) => e.value == NativeTabBar.viewType)
      .key;

  /// What the native tab bar was told last (creation params or `update`).
  Map<Object?, Object?> get latestTabBarParams => params[tabBarId]!.last;

  Future<Object?> _onPlatformViews(MethodCall call) async {
    if (call.method != 'create') return null;
    final args = call.arguments as Map<Object?, Object?>;
    final id = args['id']! as int;
    final viewType = args['viewType']! as String;
    final bytes = args['params'] as Uint8List?;
    viewTypes[id] = viewType;
    params[id] = [
      if (bytes != null)
        const StandardMessageCodec().decodeMessage(ByteData.sublistView(bytes))
            as Map<Object?, Object?>,
    ];
    if (native == _Native.hangs) return Completer<Object?>().future;
    final channel = MethodChannel('$viewType/$id');
    _channels.add(channel);
    _messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'update' && call.arguments is Map) {
        params[id]!.add(call.arguments as Map<Object?, Object?>);
      }
      if (call.method == 'metrics') {
        if (native == _Native.fails) throw PlatformException(code: 'gone');
        return <String, Object?>{};
      }
      return null;
    });
    return null;
  }

  /// A call from the native tab bar to Dart (`didSelect`, `metrics`).
  Future<void> fromNative(String method, Object? arguments) async {
    await _messenger.handlePlatformMessage(
      '${NativeTabBar.viewType}/$tabBarId',
      const StandardMethodCodec().encodeMethodCall(
        MethodCall(method, arguments),
      ),
      (_) {},
    );
  }
}

List<Object?> _itemValues(Map<Object?, Object?> params, String key) => [
      for (final item in params['items']! as List<Object?>)
        (item! as Map<Object?, Object?>)[key],
    ];

/// The shell with the system tab bar on an iOS host.
void _systemBarTest(
  String description,
  Future<void> Function(WidgetTester tester, _FakeUiKitViews views) body, {
  _Native native = _Native.works,
}) {
  testWidgets(description, (tester) async {
    final views = _FakeUiKitViews(native);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await body(tester, views);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

void main() {
  setUp(_seen.clear);

  testWidgets('five D2 tabs in order', (tester) async {
    await _pump(tester);
    final bar = tester.widget<AppTabBar>(find.byType(AppTabBar));
    expect(bar.items.map((i) => i.label),
        ['Home', 'Lists', 'Avo', 'Recipes', 'Profile']);
    expect(bar.selectedIndex, 0);
  });

  testWidgets('Avo module off: the Avo tab disappears', (tester) async {
    await _pump(tester, avoOn: false);
    final bar = tester.widget<AppTabBar>(find.byType(AppTabBar));
    expect(bar.items.map((i) => i.label),
        ['Home', 'Lists', 'Recipes', 'Profile']);
  });

  testWidgets('switching tabs keeps each tab\'s state', (tester) async {
    await _pump(tester);
    await tester.tap(find.text('home 0'));
    await tester.pump();
    expect(find.text('home 1'), findsOneWidget);

    await tester.tap(find.text('Recipes'));
    await tester.pumpAndSettle();
    expect(find.text('recipes 0'), findsOneWidget);

    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.text('home 1'), findsOneWidget);
  });

  testWidgets('tapping the active tab again returns to its root',
      (tester) async {
    final router = await _pump(tester);
    await tester.tap(find.text('Lists'));
    await tester.pumpAndSettle();
    router.go('/lists/abc');
    await tester.pumpAndSettle();
    expect(find.text('list abc'), findsOneWidget);

    await tester.tap(find.text('Lists'));
    await tester.pumpAndSettle();
    expect(find.text('list abc'), findsNothing);
    expect(find.text('lists 0'), findsOneWidget);
  });

  testWidgets('the tab bar hides while the keyboard is up', (tester) async {
    await _pump(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 900);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(find.byType(AppTabBar), findsNothing);
  });

  testWidgets('D2 bar: tabs see the D2 insets, no TabBarGeometry',
      (tester) async {
    await _pump(tester);
    expect(find.byType(TabBarGeometry), findsNothing);
    expect(_seen['home']!.tabBarHeight, AvoSizes.tabBarHeight);
    expect(_seen['home']!.tabBarSide, AvoSizes.tabBarSide);
  });

  test('AppBranch order matches the shell', () {
    expect(AppBranch.values.map((b) => b.name),
        ['home', 'lists', 'avo', 'recipes', 'profile']);
  });

  group('system tab bar (iOS 26)', () {
    setUp(() => MainScaffold.debugUseSystemTabBar = true);
    tearDown(() => MainScaffold.debugUseSystemTabBar = null);

    _systemBarTest('shows the UITabBar platform view instead of AppTabBar',
        (tester, views) async {
      await _pump(tester);
      expect(find.byType(AppTabBar), findsNothing);
      final view = tester.widget<UiKitView>(find.byType(UiKitView));
      expect(view.viewType, NativeTabBar.viewType);
      expect(views.viewTypes.values, [NativeTabBar.viewType]);

      // Full width at the very bottom; UIKit places the capsule itself.
      final box = tester.getRect(find.byType(NativeTabBar));
      final screen = tester.getRect(find.byType(MainScaffold));
      expect(box.left, screen.left);
      expect(box.right, screen.right);
      expect(box.bottom, screen.bottom);
    });

    _systemBarTest('creation params list the five tabs with SF Symbols',
        (tester, views) async {
      await _pump(tester);
      final created = views.params[views.tabBarId]!.first;
      expect(_itemValues(created, 'title'),
          ['Home', 'Lists', 'Avo', 'Recipes', 'Profile']);
      expect(_itemValues(created, 'symbol'),
          ['house', 'cart', 'sparkles', 'fork.knife', 'person.crop.circle']);
      expect(created['selectedIndex'], 0);
      expect(_itemValues(views.latestTabBarParams, 'title'),
          ['Home', 'Lists', 'Avo', 'Recipes', 'Profile']);
    });

    _systemBarTest('Avo module off: four tabs, no Avo', (tester, views) async {
      await _pump(tester, avoOn: false);
      final bar = tester.widget<NativeTabBar>(find.byType(NativeTabBar));
      expect(bar.items.map((i) => i.label),
          ['Home', 'Lists', 'Recipes', 'Profile']);
      final sent = views.latestTabBarParams;
      expect(_itemValues(sent, 'title'),
          ['Home', 'Lists', 'Recipes', 'Profile']);
      expect(_itemValues(sent, 'symbol'),
          ['house', 'cart', 'fork.knife', 'person.crop.circle']);
    });

    _systemBarTest('didSelect switches the branch', (tester, views) async {
      await _pump(tester);
      await views.fromNative('didSelect', 3);
      await tester.pumpAndSettle();
      expect(find.text('recipes 0'), findsOneWidget);
      expect(
        tester.widget<NativeTabBar>(find.byType(NativeTabBar)).selectedIndex,
        3,
      );
      expect(views.latestTabBarParams['selectedIndex'], 3);
    });

    _systemBarTest('Avo off: tab indices skip the Avo branch',
        (tester, views) async {
      await _pump(tester, avoOn: false);
      await views.fromNative('didSelect', 2);
      await tester.pumpAndSettle();
      expect(find.text('recipes 0'), findsOneWidget);
      expect(
        tester.widget<NativeTabBar>(find.byType(NativeTabBar)).selectedIndex,
        2,
      );

      await views.fromNative('didSelect', 3);
      await tester.pumpAndSettle();
      expect(find.text('row 0'), findsOneWidget);
      expect(
        tester.widget<NativeTabBar>(find.byType(NativeTabBar)).selectedIndex,
        3,
      );

      // An index past the visible tabs is ignored.
      await views.fromNative('didSelect', 4);
      await tester.pumpAndSettle();
      expect(find.text('row 0'), findsOneWidget);
    });

    _systemBarTest('the active tab again: a pushed route goes back to the root',
        (tester, views) async {
      final router = await _pump(tester);
      await views.fromNative('didSelect', 1);
      await tester.pumpAndSettle();
      router.go('/lists/abc');
      await tester.pumpAndSettle();
      expect(find.text('list abc'), findsOneWidget);

      await views.fromNative('didSelect', 1);
      await tester.pumpAndSettle();
      expect(find.text('list abc'), findsNothing);
      expect(find.text('lists 0'), findsOneWidget);
    });

    _systemBarTest('the active tab again at the root scrolls to the top',
        (tester, views) async {
      await _pump(tester);
      await views.fromNative('didSelect', 4);
      await tester.pumpAndSettle();
      final position =
          tester.state<ScrollableState>(find.byType(Scrollable)).position;
      position.jumpTo(900);
      await tester.pump();
      expect(find.text('row 0'), findsNothing);

      await views.fromNative('didSelect', 4);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(position.pixels, inExclusiveRange(0, 900)); // animates
      await tester.pumpAndSettle();
      expect(position.pixels, 0);
      expect(find.text('row 0'), findsOneWidget);

      // At the top already: stays on the tab's root.
      await views.fromNative('didSelect', 4);
      await tester.pumpAndSettle();
      expect(find.text('row 0'), findsOneWidget);
    });

    _systemBarTest('keyboard up: the bar is offstage, content not raised',
        (tester, views) async {
      await _pump(tester);
      final raised = _seen['home']!.paddingBottom;
      expect(raised, greaterThan(0));

      tester.view.viewInsets = const FakeViewPadding(bottom: 900);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(find.byType(UiKitView), findsNothing);
      expect(find.byType(UiKitView, skipOffstage: false), findsOneWidget);
      expect(_seen['home']!.paddingBottom, 0);

      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(find.byType(UiKitView), findsOneWidget);
      expect(_seen['home']!.paddingBottom, raised);
      // The platform view was kept, not created again.
      expect(views.viewTypes, hasLength(1));
    });

    _systemBarTest('metrics: tabs see the measured capsule',
        (tester, views) async {
      // An iPhone safe area: 34 pt home indicator area.
      final dpr = tester.view.devicePixelRatio;
      tester.view.padding = FakeViewPadding(bottom: 34 * dpr);
      tester.view.viewPadding = FakeViewPadding(bottom: 34 * dpr);
      addTearDown(tester.view.resetPadding);
      addTearDown(tester.view.resetViewPadding);
      await _pump(tester);

      // Until UIKit measured: the D2 values (20 pt above a 34 pt safe area).
      expect(
        tester.widget<NativeTabBar>(find.byType(NativeTabBar)).estimatedHeight,
        20 + AvoSizes.tabBarHeight + NativeTabBar.lensHeadroom,
      );
      expect(_seen['home']!.tabBarBottom, 20);
      expect(_seen['home']!.tabBarHeight, AvoSizes.tabBarHeight);
      expect(_seen['home']!.tabBarSide, AvoSizes.tabBarSide);

      await tester.tap(find.text('home 0'));
      await tester.pump();
      expect(find.text('home 1'), findsOneWidget);

      await views.fromNative('metrics', <String, Object?>{
        'height': 97.0,
        'width': 402.0,
        'barHeight': 83.0,
        'platterLeft': 21.0,
        'platterTop': 14.0,
        'platterRight': 381.0,
        'platterBottom': 76.0,
        'safeBottom': 34.0,
      });
      await tester.pumpAndSettle();

      final seen = _seen['home']!;
      expect(seen.tabBarBottom, 21);
      expect(seen.tabBarHeight, 62);
      expect(seen.tabBarSide, 21);
      expect(seen.tabBarTop, 83);
      // Older screens: padding raised above the measured capsule.
      expect(seen.paddingBottom, 21 + 62 + AvoSpacing.s);
      // The tab kept its state when the measurement arrived.
      expect(find.text('home 1'), findsOneWidget);
    });

    _systemBarTest('implausible capsule: tabs see the whole bar',
        (tester, views) async {
      await _pump(tester);
      // A 20 x 20 "capsule" (the lens or a shadow, not the platter).
      await views.fromNative('metrics', <String, Object?>{
        'height': 97.0,
        'width': 402.0,
        'barHeight': 83.0,
        'platterLeft': 191.0,
        'platterTop': 40.0,
        'platterRight': 211.0,
        'platterBottom': 60.0,
        'platterFallback': 0.0,
        'safeBottom': 34.0,
      });
      await tester.pumpAndSettle();

      final seen = _seen['home']!;
      expect(seen.tabBarBottom, 0);
      expect(seen.tabBarHeight, 83);
      expect(seen.tabBarSide, 0);
      expect(seen.paddingBottom, 83 + AvoSpacing.s);
    });

    for (final native in [_Native.hangs, _Native.fails]) {
      _systemBarTest(
          'native view ${native.name}: AppTabBar takes over, tabs keep their '
          'state', (tester, views) async {
        await _pump(tester);
        await tester.tap(find.text('home 0'));
        await tester.pump();
        expect(find.text('home 1'), findsOneWidget);

        // Past the time a platform view may take to appear.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();

        expect(find.byType(AppTabBar), findsOneWidget);
        expect(find.byType(NativeTabBar, skipOffstage: false), findsNothing);
        expect(find.byType(UiKitView, skipOffstage: false), findsNothing);
        // The geometry wrapper stays (D2 values), so the tabs kept their
        // place in the tree and their state.
        expect(find.byType(TabBarGeometry), findsOneWidget);
        expect(find.text('home 1'), findsOneWidget);
        expect(_seen['home']!.tabBarHeight, AvoSizes.tabBarHeight);
        expect(_seen['home']!.tabBarSide, AvoSizes.tabBarSide);

        // The D2 bar works like on the non-system path.
        final bar = tester.widget<AppTabBar>(find.byType(AppTabBar));
        expect(bar.items.map((i) => i.label),
            ['Home', 'Lists', 'Avo', 'Recipes', 'Profile']);
        expect(bar.selectedIndex, 0);
        await tester.tap(find.text('Recipes'));
        await tester.pumpAndSettle();
        expect(find.text('recipes 0'), findsOneWidget);
        expect(
          tester.widget<AppTabBar>(find.byType(AppTabBar)).selectedIndex,
          3,
        );
        await tester.tap(find.text('Home'));
        await tester.pumpAndSettle();
        expect(find.text('home 1'), findsOneWidget);
      }, native: native);
    }

    _systemBarTest('a working native view stays after the timeout',
        (tester, views) async {
      await _pump(tester);
      await tester.pump(const Duration(seconds: 30));
      await tester.pumpAndSettle();
      expect(find.byType(AppTabBar), findsNothing);
      expect(find.byType(UiKitView), findsOneWidget);
    });
  });

  group('scrollTabToTop', () {
    Future<NavigatorState> pumpPage(WidgetTester tester, Widget page) async {
      final key = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(navigatorKey: key, home: page));
      return key.currentState!;
    }

    Widget list({ScrollController? controller, Axis axis = Axis.vertical}) =>
        ListView.builder(
          controller: controller,
          scrollDirection: axis,
          itemCount: 100,
          itemBuilder: (_, i) =>
              SizedBox(height: 60, width: 60, child: Text('$i')),
        );

    testWidgets('false at the top; scrolled: true and back to 0',
        (tester) async {
      final navigator = await pumpPage(tester, list());
      expect(scrollTabToTop(navigator, reduceMotion: false), isFalse);

      final position =
          tester.state<ScrollableState>(find.byType(Scrollable)).position;
      position.jumpTo(600);
      await tester.pump();
      expect(scrollTabToTop(navigator, reduceMotion: false), isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(position.pixels, inExclusiveRange(0, 600));
      await tester.pumpAndSettle();
      expect(position.pixels, 0);
      expect(scrollTabToTop(navigator, reduceMotion: false), isFalse);
    });

    testWidgets('Reduce Motion: jumps without animating', (tester) async {
      final navigator = await pumpPage(tester, list());
      final position =
          tester.state<ScrollableState>(find.byType(Scrollable)).position;
      position.jumpTo(600);
      await tester.pump();
      expect(scrollTabToTop(navigator, reduceMotion: true), isTrue);
      expect(position.pixels, 0); // at once, before any frame
      await tester.pump();
      expect(position.pixels, 0);
    });

    testWidgets('no scroll view: false, nothing happens', (tester) async {
      final navigator = await pumpPage(tester, const Text('plain'));
      expect(scrollTabToTop(navigator, reduceMotion: false), isFalse);
    });

    testWidgets('several scroll views: every vertical one goes up',
        (tester) async {
      final left = ScrollController();
      final right = ScrollController();
      final across = ScrollController();
      addTearDown(left.dispose);
      addTearDown(right.dispose);
      addTearDown(across.dispose);
      final navigator = await pumpPage(
        tester,
        Column(
          children: [
            SizedBox(
              height: 60,
              child: list(controller: across, axis: Axis.horizontal),
            ),
            Expanded(
              child: Row(
                children: [
                  Expanded(child: list(controller: left)),
                  Expanded(child: list(controller: right)),
                ],
              ),
            ),
          ],
        ),
      );
      left.jumpTo(300);
      across.jumpTo(200);
      await tester.pump();

      expect(scrollTabToTop(navigator, reduceMotion: false), isTrue);
      await tester.pumpAndSettle();
      expect(left.offset, 0);
      expect(right.offset, 0);
      expect(across.offset, 200); // horizontal lists stay
    });
  });
}
