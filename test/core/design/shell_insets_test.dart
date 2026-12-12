import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/design/design.dart';

/// Pumps a probe below a 34 pt home indicator area (an iPhone with Face ID),
/// optionally below a [TabBarGeometry], and returns its context.
Future<BuildContext> _probe(
  WidgetTester tester, {
  double safeBottom = 34,
  TabBarGeometry Function(Widget child)? geometry,
}) async {
  late BuildContext probe;
  final Widget child = Builder(
    builder: (context) {
      probe = context;
      // Subscribe like a screen does.
      ShellInsets.tabBarTop(context);
      ShellInsets.tabBarSide(context);
      return const SizedBox.shrink();
    },
  );
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(
        padding: EdgeInsets.only(bottom: safeBottom),
        viewPadding: EdgeInsets.only(bottom: safeBottom),
      ),
      child: geometry?.call(child) ?? child,
    ),
  );
  return probe;
}

TabBarGeometry _measured(Widget child) => TabBarGeometry(
  capsuleBottom: 21,
  capsuleHeight: 62,
  capsuleSide: 21,
  child: child,
);

void main() {
  group('without TabBarGeometry: the D2 constants', () {
    testWidgets('34 pt safe area: bar 20 pt above the bottom', (tester) async {
      final context = await _probe(tester);
      expect(ShellInsets.tabBarBottom(context), 20);
      expect(ShellInsets.tabBarHeight(context), AvoSizes.tabBarHeight);
      expect(ShellInsets.tabBarSide(context), AvoSizes.tabBarSide);
      expect(ShellInsets.tabBarTop(context), 20 + AvoSizes.tabBarHeight);
    });

    testWidgets('no safe area: at least tabBarBottomMin', (tester) async {
      final context = await _probe(tester, safeBottom: 0);
      expect(ShellInsets.tabBarBottom(context), AvoSizes.tabBarBottomMin);
    });

    testWidgets('bottom and aboveTabBar build on the bar top', (tester) async {
      final context = await _probe(tester);
      const top = 20 + AvoSizes.tabBarHeight;
      expect(ShellInsets.bottom(context), top + AvoSpacing.l);
      expect(
        ShellInsets.bottom(context, withAccessory: true),
        top + AvoSpacing.l + AvoSizes.accessoryHeight + AvoSizes.accessoryGap,
      );
      expect(ShellInsets.aboveTabBar(context), top + AvoSizes.accessoryGap);
    });
  });

  group('with TabBarGeometry: the measured capsule', () {
    testWidgets('bar position, height and side', (tester) async {
      final context = await _probe(tester, geometry: _measured);
      expect(ShellInsets.tabBarBottom(context), 21);
      expect(ShellInsets.tabBarHeight(context), 62);
      expect(ShellInsets.tabBarSide(context), 21);
      expect(ShellInsets.tabBarTop(context), 83);
    });

    testWidgets('independent of the safe area', (tester) async {
      final context = await _probe(tester, safeBottom: 0, geometry: _measured);
      expect(ShellInsets.tabBarBottom(context), 21);
    });

    testWidgets('bottom and aboveTabBar build on the measured top', (
      tester,
    ) async {
      final context = await _probe(tester, geometry: _measured);
      expect(ShellInsets.bottom(context), 83 + AvoSpacing.l);
      expect(
        ShellInsets.bottom(context, withAccessory: true),
        83 + AvoSpacing.l + AvoSizes.accessoryHeight + AvoSizes.accessoryGap,
      );
      expect(ShellInsets.aboveTabBar(context), 83 + AvoSizes.accessoryGap);
    });

    testWidgets('only a new measurement rebuilds the screens that read it', (
      tester,
    ) async {
      var builds = 0;
      double? side;
      // The same child instance each time, so only the dependency rebuilds it.
      final probe = Builder(
        builder: (context) {
          builds++;
          side = ShellInsets.tabBarSide(context);
          return const SizedBox.shrink();
        },
      );
      Widget host(double capsuleSide) => TabBarGeometry(
        capsuleBottom: 21,
        capsuleHeight: 62,
        capsuleSide: capsuleSide,
        child: probe,
      );
      await tester.pumpWidget(host(21));
      expect((builds, side), (1, 21));
      await tester.pumpWidget(host(21));
      expect(builds, 1);
      await tester.pumpWidget(host(16));
      expect((builds, side), (2, 16));
    });
  });

  group('TabBarGeometry.updateShouldNotify', () {
    const base = TabBarGeometry(
      capsuleBottom: 21,
      capsuleHeight: 62,
      capsuleSide: 21,
      child: SizedBox.shrink(),
    );

    test('same values: no', () {
      const same = TabBarGeometry(
        capsuleBottom: 21,
        capsuleHeight: 62,
        capsuleSide: 21,
        child: SizedBox(),
      );
      expect(same.updateShouldNotify(base), isFalse);
    });

    test('any value changed: yes', () {
      const bottom = TabBarGeometry(
        capsuleBottom: 20,
        capsuleHeight: 62,
        capsuleSide: 21,
        child: SizedBox.shrink(),
      );
      const height = TabBarGeometry(
        capsuleBottom: 21,
        capsuleHeight: 64,
        capsuleSide: 21,
        child: SizedBox.shrink(),
      );
      const side = TabBarGeometry(
        capsuleBottom: 21,
        capsuleHeight: 62,
        capsuleSide: 12,
        child: SizedBox.shrink(),
      );
      expect(bottom.updateShouldNotify(base), isTrue);
      expect(height.updateShouldNotify(base), isTrue);
      expect(side.updateShouldNotify(base), isTrue);
    });
  });
}
