import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:shoply/core/design/design.dart';

/// One tab of [NativeTabBar]: a label and SF Symbol names.
@immutable
class NativeTabItem {
  const NativeTabItem({
    required this.label,
    required this.symbol,
    this.selectedSymbol,
    this.id,
  });

  final String label;

  /// SF Symbol shown while the tab is not selected (e.g. `house`).
  final String symbol;

  /// SF Symbol while selected, usually the `.fill` variant.
  final String? selectedSymbol;

  /// Stable id for UI tests (`accessibilityIdentifier`).
  final String? id;

  Map<String, Object?> toMap() => {
    'title': label,
    'symbol': symbol,
    'selectedSymbol': selectedSymbol ?? symbol,
    'accessibilityId': ?id,
  };

  @override
  bool operator ==(Object other) =>
      other is NativeTabItem &&
      other.label == label &&
      other.symbol == symbol &&
      other.selectedSymbol == selectedSymbol &&
      other.id == id;

  @override
  int get hashCode => Object.hash(label, symbol, selectedSymbol, id);
}

/// Where UIKit laid out the tab bar, in logical points.
///
/// All values are in the platform view's own coordinates (origin top left):
/// [width] × [height] is the whole view, i.e. the [NativeTabBar.lensHeadroom],
/// the bar and the home indicator area. The platter is the glass capsule at
/// rest; while a finger is down UIKit grows it into the headroom.
@immutable
class NativeTabBarMetrics {
  const NativeTabBarMetrics({
    required this.height,
    required this.width,
    required this.platterLeft,
    required this.platterTop,
    required this.platterRight,
    required this.platterBottom,
    this.isFallback = false,
  });

  /// Parses the `metrics` map from the native side.
  ///
  /// Null for a malformed map: a missing, non-numeric, non-finite or
  /// negative value, an empty view or capsule, or a capsule outside the view
  /// (before its first layout the bar reports no capsule).
  ///
  /// A well-formed but implausible capsule (lower than a touch target,
  /// higher than the bar, narrower than a touch target per tab for
  /// [tabCount] tabs, or reaching into the headroom), or one the native side marks with `platterFallback`, becomes
  /// the whole bar ([isFallback]): every tab then stays tappable instead of
  /// a tap falling through to the content underneath. `barHeight` defaults
  /// to [height] minus [NativeTabBar.lensHeadroom]; `safeBottom` is ignored.
  static NativeTabBarMetrics? fromMap(Object? raw, {int tabCount = 1}) {
    if (raw is! Map) return null;
    double? read(String key) {
      final value = raw[key];
      return value is num && value.isFinite ? value.toDouble() : null;
    }

    final height = read('height');
    final width = read('width');
    final left = read('platterLeft');
    final top = read('platterTop');
    final right = read('platterRight');
    final bottom = read('platterBottom');
    if (height == null ||
        width == null ||
        left == null ||
        top == null ||
        right == null ||
        bottom == null) {
      return null;
    }
    if (height <= 0 || width <= 0) return null;
    if (right <= left || bottom <= top) return null;
    // Within the view; half a point of slack for UIKit's rounding.
    if (left < -_slack ||
        top < -_slack ||
        right > width + _slack ||
        bottom > height + _slack) {
      return null;
    }
    // Missing: the view is the bar plus the headroom. Present but not a
    // usable number: malformed.
    final double reportedBar;
    if (raw['barHeight'] == null) {
      reportedBar = height - NativeTabBar.lensHeadroom;
    } else {
      final value = read('barHeight');
      if (value == null) return null;
      reportedBar = value;
    }
    if (reportedBar <= 0 || reportedBar > height + _slack) return null;
    final barHeight = math.min(reportedBar, height);

    final String? implausible;
    if (bottom - top < AvoSizes.hitTarget - _slack) {
      implausible = 'lower than a touch target';
    } else if (bottom - top > barHeight + _slack) {
      implausible = 'higher than the bar';
    } else if (right - left <
        math.max(tabCount, 1) * AvoSizes.hitTarget - _slack) {
      // Per tab, not a share of the width: on an iPad in regular width the
      // capsule sits centred and is far narrower than half the bar.
      implausible = 'narrower than its tabs';
    } else if (top < height - barHeight - _slack) {
      implausible = 'reaches into the headroom';
    } else {
      implausible = null;
    }
    final nativeFallback = (read('platterFallback') ?? 0) >= 0.5;
    if (implausible == null && !nativeFallback) {
      return NativeTabBarMetrics(
        height: height,
        width: width,
        platterLeft: left,
        platterTop: top,
        platterRight: right,
        platterBottom: bottom,
      );
    }
    if (!_loggedFallback) {
      _loggedFallback = true;
      debugPrint(
        '⚠️ [TabBar] capsule ${implausible ?? 'not found by UIKit'}, '
        'the whole bar takes touches',
      );
    }
    return NativeTabBarMetrics(
      height: height,
      width: width,
      platterLeft: 0,
      platterTop: height - barHeight,
      platterRight: width,
      platterBottom: height,
      isFallback: true,
    );
  }

  static const double _slack = 0.5;

  /// Logs the first fallback only: metrics arrive on every layout change.
  static bool _loggedFallback = false;

  /// Height of the whole view: headroom, bar and home indicator area.
  final double height;

  /// Width of the view (the screen width).
  final double width;

  /// Edges of the resting glass capsule inside the view.
  final double platterLeft;
  final double platterTop;
  final double platterRight;
  final double platterBottom;

  /// The capsule could not be trusted, so the platter is the whole bar:
  /// full width, from the top of the bar to the bottom of the view.
  final bool isFallback;

  /// Distance from the view's bottom (the screen bottom) to the capsule's
  /// bottom edge.
  double get capsuleBottom => height - platterBottom;

  /// Height of the resting capsule.
  double get capsuleHeight => platterBottom - platterTop;

  /// Margin between the capsule and the screen edge (the smaller side).
  double get capsuleSide => math.min(platterLeft, width - platterRight);

  /// The resting capsule in view coordinates: the part that takes touches.
  Rect get capsuleRect =>
      Rect.fromLTRB(platterLeft, platterTop, platterRight, platterBottom);

  @override
  bool operator ==(Object other) =>
      other is NativeTabBarMetrics &&
      other.height == height &&
      other.width == width &&
      other.platterLeft == platterLeft &&
      other.platterTop == platterTop &&
      other.platterRight == platterRight &&
      other.platterBottom == platterBottom &&
      other.isFallback == isFallback;

  @override
  int get hashCode => Object.hash(
    height,
    width,
    platterLeft,
    platterTop,
    platterRight,
    platterBottom,
    isFallback,
  );

  @override
  String toString() =>
      'NativeTabBarMetrics(${width}x$height, capsule $capsuleRect'
      '${isFallback ? ', fallback' : ''})';
}

/// The real iOS 26 system tab bar (`UITabBar`, platform view
/// `shoply/tab_bar`, `ios/Runner/NativeTabBar.swift`).
///
/// UIKit draws everything: the Liquid Glass capsule, the selection lens that
/// flows between tabs and follows a dragging finger, SF Symbols, the large
/// content viewer and VoiceOver ("Listen, Tab, 2 von 5"). Flutter owns the
/// state: [selectedIndex] comes from the router, a tap arrives in
/// [onSelect] (also for the tab that is already selected).
///
/// **Layout.** Place it full width at the very bottom of the screen, without
/// a safe area: UIKit puts the capsule above the home indicator itself and
/// reports where in [onMetrics]. The box is as tall as the view UIKit
/// measured ([NativeTabBarMetrics.height]); until the first report it uses
/// [estimatedHeight].
///
/// **Headroom.** The top [lensHeadroom] points of the view stay empty: while
/// a finger is down, UIKit lifts and grows the capsule into them.
///
/// **Hit region.** UIKit takes every touch inside the platform view's rect,
/// so the widget claims only touches inside the resting capsule
/// ([NativeTabBarMetrics.capsuleRect]). The headroom, the side margins and
/// the home indicator area stay with the Flutter content underneath (list
/// rows scroll under the glass). Before the first metrics the whole box
/// takes touches; with implausible metrics the whole bar below the headroom
/// does ([NativeTabBarMetrics.isFallback]).
///
/// **Unavailable.** [onUnavailable] reports, at most once, a platform view
/// that does not work: never created, no answer to its first `metrics` call
/// (an empty answer is fine) or no native side on its channel. The caller
/// then shows a Flutter tab bar instead.
class NativeTabBar extends StatefulWidget {
  const NativeTabBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
    required this.estimatedHeight,
    this.onMetrics,
    this.onUnavailable,
  });

  final List<NativeTabItem> items;
  final int selectedIndex;

  /// The person tapped tab `index`, also when it is already selected.
  final ValueChanged<int> onSelect;

  /// Height of the box until UIKit reports its metrics, [lensHeadroom]
  /// included.
  final double estimatedHeight;

  /// Called whenever UIKit reports different metrics.
  final ValueChanged<NativeTabBarMetrics>? onMetrics;

  /// Called at most once when the platform view does not work, never after
  /// the widget is unmounted.
  final VoidCallback? onUnavailable;

  static const String viewType = 'shoply/tab_bar';

  /// Room above the resting capsule for the lifted lens, in points. Part of
  /// [NativeTabBarMetrics.height]; mirrors `NativeTabBarView.lensHeadroom` in
  /// Swift.
  static const double lensHeadroom = 14.0;

  @override
  State<NativeTabBar> createState() => _NativeTabBarState();
}

// Not a motion value: how long a platform view may take to appear and to
// answer its first call before the bar counts as unavailable.
const Duration _unavailableTimeout = Duration(seconds: 4);

class _NativeTabBarState extends State<NativeTabBar> {
  MethodChannel? _channel;
  NativeTabBarMetrics? _metrics;

  /// What the native side was last sent; null sends on the next build.
  Map<String, Object?>? _sent;

  /// Runs until the view is created, then until it answers `metrics`.
  Timer? _watchdog;
  bool _reportedUnavailable = false;

  static final Set<Factory<OneSequenceGestureRecognizer>> _gestures = {
    Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
  };

  @override
  void initState() {
    super.initState();
    _watchdog = Timer(
      _unavailableTimeout,
      () => _reportUnavailable('the platform view was not created'),
    );
  }

  Map<String, Object?> _params(BuildContext context) => {
    'items': [for (final item in widget.items) item.toMap()],
    'selectedIndex': widget.selectedIndex,
    'tint': context.colors.tint.toARGB32(),
    'style': Theme.of(context).brightness == Brightness.dark ? 'dark' : 'light',
    // False while a route or dialog lies on top of the bar's route: the
    // native side has switched off Flutter's touch delay for the bar, so it
    // must not take taps meant for that content.
    'interactive': ModalRoute.of(context)?.isCurrent ?? true,
  };

  void _onCreated(int id) {
    _watchdog?.cancel();
    if (!mounted) return;
    final channel = MethodChannel('${NativeTabBar.viewType}/$id');
    channel.setMethodCallHandler(_handle);
    _channel = channel;
    // Whatever changed between build and creation.
    _sync(_params(context));
    _checkAlive();
  }

  /// Asks for the metrics once, in case UIKit measured before the handler
  /// was set. Any answer, `{}` included (not measured yet, for example while
  /// the bar is offstage under the keyboard), shows the view is alive; an
  /// error or no answer in time reports it unavailable.
  Future<void> _checkAlive() async {
    _watchdog = Timer(
      _unavailableTimeout,
      () => _reportUnavailable('no answer to metrics'),
    );
    try {
      final raw = await _invoke('metrics');
      _watchdog?.cancel();
      _applyMetrics(raw);
    } on Exception catch (error) {
      _reportUnavailable('metrics failed ($error)');
    }
  }

  void _reportUnavailable(String reason) {
    _watchdog?.cancel();
    if (_reportedUnavailable || !mounted) return;
    _reportedUnavailable = true;
    debugPrint('⚠️ [TabBar] native tab bar unavailable: $reason');
    widget.onUnavailable?.call();
  }

  Future<Object?> _handle(MethodCall call) async {
    if (!mounted) return null;
    switch (call.method) {
      case 'didSelect':
        final index = call.arguments;
        final valid = index is int && index >= 0 && index < widget.items.length;
        if (valid) widget.onSelect(index);
        // UIKit has already moved its selection. After the frame, when the
        // shell has rebuilt with the new branch, check whether Dart followed;
        // if not (Avo just switched off, an index out of range), send Dart's
        // state again so the bar snaps back to [NativeTabBar.selectedIndex].
        // A tap Dart took needs nothing: the new index goes out with the
        // rebuild. Resending at once could carry the old index while the
        // router is still switching and make the bar flicker back.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (!valid || widget.selectedIndex != index) {
            setState(() => _sent = null);
          }
        });
        WidgetsBinding.instance.scheduleFrame();
      case 'metrics':
        _applyMetrics(call.arguments);
    }
    return null;
  }

  void _applyMetrics(Object? raw) {
    final metrics = NativeTabBarMetrics.fromMap(
      raw,
      tabCount: widget.items.length,
    );
    if (metrics == null || metrics == _metrics || !mounted) return;
    setState(() => _metrics = metrics);
    widget.onMetrics?.call(metrics);
  }

  void _sync(Map<String, Object?> params) {
    if (_channel == null || _paramsEqual(_sent, params)) return;
    _sent = params;
    _send(params);
  }

  Future<void> _send(Map<String, Object?> params) async {
    try {
      await _invoke('update', params);
    } on Exception {
      // Not delivered: the next build sends it again.
      if (identical(_sent, params)) _sent = null;
    }
  }

  /// Calls the native view. A failure is logged and rethrown; a channel
  /// without a native side also reports the bar unavailable.
  Future<Object?> _invoke(String method, [Object? arguments]) async {
    final channel = _channel;
    if (channel == null) return null;
    try {
      return await channel.invokeMethod<Object?>(method, arguments);
    } on PlatformException catch (error) {
      debugPrint('⚠️ [TabBar] $method failed: ${error.code} ${error.message}');
      rethrow;
    } on MissingPluginException {
      _reportUnavailable('$method: no native tab bar');
      rethrow;
    }
  }

  @override
  void dispose() {
    _watchdog?.cancel();
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final params = _params(context);
    if (_channel != null) {
      // After the frame: never call into the platform during build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _sync(params);
      });
    }
    final metrics = _metrics;
    return SizedBox(
      height: metrics?.height ?? widget.estimatedHeight,
      child: _HitRegion(
        region: metrics?.capsuleRect,
        child: UiKitView(
          viewType: NativeTabBar.viewType,
          creationParams: params,
          creationParamsCodec: const StandardMessageCodec(),
          onPlatformViewCreated: _onCreated,
          gestureRecognizers: _gestures,
          hitTestBehavior: PlatformViewHitTestBehavior.opaque,
        ),
      ),
    );
  }
}

/// Lets touches outside [region] through to whatever lies underneath.
///
/// UIKit claims every touch in a platform view's rect, and the tab bar's
/// view is taller and wider than its capsule; without this the headroom and
/// the margins would swallow taps meant for the content below.
class _HitRegion extends SingleChildRenderObjectWidget {
  const _HitRegion({required this.region, required Widget super.child});

  /// The part of the box that takes touches; null takes the whole box.
  final Rect? region;

  @override
  _RenderHitRegion createRenderObject(BuildContext context) =>
      _RenderHitRegion(region);

  @override
  void updateRenderObject(BuildContext context, _RenderHitRegion renderObject) {
    renderObject.region = region;
  }
}

class _RenderHitRegion extends RenderProxyBox {
  _RenderHitRegion(this.region);

  Rect? region;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final region = this.region;
    if (region != null && !region.contains(position)) return false;
    return super.hitTest(result, position: position);
  }

  @override
  void debugFillProperties(DiagnosticPropertiesBuilder properties) {
    super.debugFillProperties(properties);
    properties.add(
      DiagnosticsProperty<Rect>('region', region, defaultValue: null),
    );
  }
}

/// Compares the parameter maps sent to the native side (items are lists of
/// maps, so a plain `mapEquals` is not enough).
bool _paramsEqual(Map<String, Object?>? a, Map<String, Object?>? b) {
  if (a == null || b == null) return a == b;
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    if (!_deepEquals(entry.value, b[entry.key])) return false;
  }
  return true;
}

bool _deepEquals(Object? a, Object? b) {
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !_deepEquals(a[key], b[key])) return false;
    }
    return true;
  }
  return a == b;
}
