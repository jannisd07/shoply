import 'dart:math' as math;

import 'package:adaptive_platform_ui/adaptive_platform_ui.dart'
    show PlatformInfo;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/core/modules/app_modules.dart';
import 'package:shoply/presentation/widgets/design/app_tab_bar.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/native_tab_bar.dart';
import 'package:shoply/routes/app_branch.dart';

/// The app shell (D2): tab content plus the floating glass tab bar with
/// Home, Listen, Avo, Rezepte, Profil. On iOS 26 and newer that is the
/// system tab bar ([NativeTabBar]), elsewhere the D2 [AppTabBar]; the D2 bar
/// also takes over when the system bar's platform view does not work.
///
/// - Switching tabs is instant (no slide) and keeps each tab's state.
/// - Tapping the active tab again returns to its root; at the root it
///   scrolls the content back to the top (UIKit).
/// - The bar hides while the keyboard is up.
/// - The Avo tab disappears while the Avo module is off.
/// - Screens built before S2 keep their bottom controls above the bar: the
///   shell raises `MediaQuery.padding.bottom` by the bar's height. New screens
///   use [ShellInsets] (based on `viewPadding`), which is not raised; with
///   the system bar the shell gives them UIKit's measurement as
///   [TabBarGeometry].
class MainScaffold extends ConsumerStatefulWidget {
  const MainScaffold({super.key, required this.navigationShell, this.location});

  final StatefulNavigationShell navigationShell;

  /// The current route pattern (for example `/lists/:listId`).
  final String? location;

  /// Tests: show the system tab bar path although the host is not iOS 26.
  @visibleForTesting
  static bool? debugUseSystemTabBar;

  /// The real iOS 26 tab bar (`UITabBar`) on iOS 26 and newer; the D2
  /// [AppTabBar] on Android and older iOS.
  static bool get useSystemTabBar => debugUseSystemTabBar ?? _isIOS26OrHigher;

  /// Parsed once: the OS version does not change while the app runs.
  static final bool _isIOS26OrHigher = PlatformInfo.isIOS26OrHigher();

  @override
  ConsumerState<MainScaffold> createState() => _MainScaffoldState();
}

class _MainScaffoldState extends ConsumerState<MainScaffold> {
  int get _currentBranch => widget.navigationShell.currentIndex;

  /// UIKit's measurement of the system tab bar, once it arrived.
  NativeTabBarMetrics? _systemBar;

  /// The system tab bar's platform view did not work: the D2 bar shows.
  bool _systemBarFailed = false;

  void _onSystemBarUnavailable() {
    if (!mounted || _systemBarFailed) return;
    debugPrint('⚠️ [TabBar] system tab bar unavailable, using AppTabBar');
    setState(() {
      _systemBarFailed = true;
      _systemBar = null;
    });
  }

  List<AppBranch> _visibleBranches(bool avoOn) => [
    AppBranch.home,
    AppBranch.lists,
    if (avoOn) AppBranch.avo,
    AppBranch.recipes,
    AppBranch.profile,
  ];

  /// A tap on the bar at [visibleIndex] (index into [branches], which skips
  /// Avo while the module is off).
  void _select(List<AppBranch> branches, int visibleIndex) {
    if (visibleIndex < 0 || visibleIndex >= branches.length) return;
    _goBranch(branches[visibleIndex]);
  }

  void _goBranch(AppBranch branch) {
    final index = branch.index;
    if (index != _currentBranch) {
      widget.navigationShell.goBranch(index);
      return;
    }
    // The active tab again, as in UIKit: first back to the tab's root, then
    // to the top of its content.
    final navigator =
        widget.navigationShell.route.branches[index].navigatorKey.currentState;
    if (navigator != null &&
        !navigator.canPop() &&
        scrollTabToTop(navigator, reduceMotion: context.reduceMotion)) {
      return;
    }
    widget.navigationShell.goBranch(index, initialLocation: true);
  }

  AppTabItem _item(BuildContext context, AppBranch branch) => switch (branch) {
    AppBranch.home => AppTabItem(
      icon: AvoIcons.home,
      label: context.tr('common_tab_home'),
    ),
    AppBranch.lists => AppTabItem(
      icon: AvoIcons.cart,
      label: context.tr('common_tab_lists'),
    ),
    AppBranch.avo => AppTabItem(
      icon: AvoIcons.sparkle,
      label: context.tr('common_tab_avo'),
    ),
    AppBranch.recipes => AppTabItem(
      icon: AvoIcons.forkKnife,
      label: context.tr('common_tab_recipes'),
    ),
    AppBranch.profile => AppTabItem(
      icon: AvoIcons.person,
      label: context.tr('common_tab_profile'),
    ),
  };

  /// SF Symbols for the system tab bar (filled while selected).
  NativeTabItem _systemItem(BuildContext context, AppBranch branch) =>
      switch (branch) {
        AppBranch.home => NativeTabItem(
          label: context.tr('common_tab_home'),
          symbol: 'house',
          selectedSymbol: 'house.fill',
          id: 'tab_home',
        ),
        AppBranch.lists => NativeTabItem(
          label: context.tr('common_tab_lists'),
          symbol: 'cart',
          selectedSymbol: 'cart.fill',
          id: 'tab_lists',
        ),
        AppBranch.avo => NativeTabItem(
          label: context.tr('common_tab_avo'),
          symbol: 'sparkles',
          id: 'tab_avo',
        ),
        AppBranch.recipes => NativeTabItem(
          label: context.tr('common_tab_recipes'),
          symbol: 'fork.knife',
          id: 'tab_recipes',
        ),
        AppBranch.profile => NativeTabItem(
          label: context.tr('common_tab_profile'),
          symbol: 'person.crop.circle',
          selectedSymbol: 'person.crop.circle.fill',
          id: 'tab_profile',
        ),
      };

  @override
  Widget build(BuildContext context) {
    final avoOn = ref.watch(moduleEnabledProvider(AppModule.avo));
    final branches = _visibleBranches(avoOn);

    // Avo switched off while its tab is showing: go Home.
    if (!avoOn && _currentBranch == AppBranch.avo.index) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !ref.read(moduleEnabledProvider(AppModule.avo))) {
          widget.navigationShell.goBranch(AppBranch.home.index);
        }
      });
    }

    final mq = MediaQuery.of(context);
    final keyboardUp = mq.viewInsets.bottom > 0;
    // The geometry wrapper follows the OS only, so the tabs' subtree keeps
    // its place when the system bar fails and the D2 bar takes over.
    final wrapGeometry = MainScaffold.useSystemTabBar;
    final showNative = wrapGeometry && !_systemBarFailed;
    // This context sits above any TabBarGeometry, so these are the D2 values.
    final fallbackBottom = ShellInsets.tabBarBottom(context);
    final measured = showNative ? _systemBar : null;
    final barBottom = measured?.capsuleBottom ?? fallbackBottom;
    final barHeight = measured?.capsuleHeight ?? AvoSizes.tabBarHeight;
    final barSide = measured?.capsuleSide ?? AvoSizes.tabBarSide;
    final clearance = barBottom + barHeight + AvoSpacing.s;
    final selected = branches.indexWhere((b) => b.index == _currentBranch);
    final selectedIndex = selected < 0 ? 0 : selected;

    Widget content = MediaQuery(
      data: keyboardUp
          ? mq
          : mq.copyWith(
              padding: mq.padding.copyWith(
                bottom: math.max(mq.padding.bottom, clearance),
              ),
            ),
      child: widget.navigationShell,
    );
    if (wrapGeometry) {
      // Always present on iOS 26 (D2 values until UIKit measured, and after
      // a fallback to the D2 bar), so the tabs' subtree keeps its place when
      // the measurement arrives or the system bar fails.
      content = TabBarGeometry(
        capsuleBottom: barBottom,
        capsuleHeight: barHeight,
        capsuleSide: barSide,
        child: content,
      );
    }

    return ColoredBox(
      color: context.colors.background,
      child: Stack(
        children: [
          Positioned.fill(child: content),
          if (showNative)
            // Full width at the very bottom: UIKit lays the capsule out above
            // the home indicator itself. Kept alive (offstage) while the
            // keyboard is up, so the platform view is not rebuilt.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Offstage(
                offstage: keyboardUp,
                child: NativeTabBar(
                  items: [for (final b in branches) _systemItem(context, b)],
                  selectedIndex: selectedIndex,
                  onSelect: (i) => _select(branches, i),
                  estimatedHeight:
                      fallbackBottom +
                      AvoSizes.tabBarHeight +
                      NativeTabBar.lensHeadroom,
                  onMetrics: (m) {
                    if (mounted && m != _systemBar) {
                      setState(() => _systemBar = m);
                    }
                  },
                  onUnavailable: _onSystemBarUnavailable,
                ),
              ),
            )
          else if (!keyboardUp)
            Positioned(
              left: AvoSizes.tabBarSide,
              right: AvoSizes.tabBarSide,
              bottom: barBottom,
              child: AppTabBar(
                items: [for (final b in branches) _item(context, b)],
                selectedIndex: selectedIndex,
                onSelect: (i) => _select(branches, i),
              ),
            ),
        ],
      ),
    );
  }
}

/// Scrolls the content of [navigator]'s top route to its start, the way a
/// tap on the selected tab does in UIKit.
///
/// Takes the route's [PrimaryScrollController] and every outermost vertical
/// [Scrollable] in the route (lists nested inside another vertical list, such
/// as a multi-line text field, stay put). Returns false when none of them was
/// scrolled away from the start, so the caller can go to the tab's root
/// instead; a route without scroll views also returns false.
@visibleForTesting
bool scrollTabToTop(NavigatorState navigator, {required bool reduceMotion}) {
  // The top route: popUntil hands it to the predicate first, and a predicate
  // that answers true pops nothing.
  Route<dynamic>? top;
  navigator.popUntil((route) {
    top = route;
    return true;
  });
  final route = top;
  final context = route is ModalRoute ? route.subtreeContext : null;
  if (context == null || !context.mounted) return false;

  final positions = <ScrollPosition>{};
  final primary = PrimaryScrollController.maybeOf(context);
  if (primary != null) {
    positions.addAll(primary.positions.where((p) => p.axis == Axis.vertical));
  }
  void visit(Element element) {
    if (element is StatefulElement) {
      final state = element.state;
      if (state is ScrollableState && state.position.axis == Axis.vertical) {
        positions.add(state.position);
        return;
      }
    }
    element.visitChildren(visit);
  }

  context.visitChildElements(visit);

  final moving = [
    for (final p in positions)
      if (p.hasContentDimensions &&
          p.hasPixels &&
          p.pixels > p.minScrollExtent + _scrolledTolerance)
        p,
  ];
  for (final p in moving) {
    if (reduceMotion) {
      p.jumpTo(p.minScrollExtent);
    } else {
      p.animateTo(
        p.minScrollExtent,
        duration: AvoMotion.standardSettle,
        curve: AvoMotion.standardCurve,
      );
    }
  }
  return moving.isNotEmpty;
}

/// Less than this away from the start counts as at the top.
const double _scrolledTolerance = 0.5;

/// Holds the tab navigators. Only the current one is painted and ticks;
/// the others keep their state offstage. A tab is built the first time it
/// is shown. Switching is instant (Konzept 00 §10: no tab transition).
class ShellBranchContainer extends StatefulWidget {
  const ShellBranchContainer({
    super.key,
    required this.currentIndex,
    required this.children,
  });

  final int currentIndex;
  final List<Widget> children;

  @override
  State<ShellBranchContainer> createState() => _ShellBranchContainerState();
}

class _ShellBranchContainerState extends State<ShellBranchContainer> {
  final Set<int> _built = {};

  @override
  Widget build(BuildContext context) {
    _built.add(widget.currentIndex);
    return Stack(
      fit: StackFit.expand,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          if (_built.contains(i))
            Offstage(
              offstage: i != widget.currentIndex,
              child: TickerMode(
                enabled: i == widget.currentIndex,
                child: widget.children[i],
              ),
            ),
      ],
    );
  }
}
