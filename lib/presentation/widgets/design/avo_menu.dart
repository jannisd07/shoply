import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';

// Konzept 00 §12.24 pull-down menu. D2 has no menu artboard: the values
// follow the D2 tokens and iOS where noted.
const double _menuRadius = 14; // Konzept 00 §12.24
const double _menuMinWidth = 250; // Konzept 00 §12.24
const double _menuMaxWidth = 320; // Konzept 00 §12.24
const double _bandHeight = 8; // Konzept 00 §12.24 (group band)
const double _anchorGap = AvoSpacing.s; // iOS: menu 8 pt off its button
const double _edgeGap = AvoSpacing.s; // distance to the safe area, top/bottom

/// Rows: at least 44 high; one 17/22 line gets (44 - 22) / 2 above and below.
const double _rowPadV = 11; // D2 (44 - 22) / 2

// Glyphs, drawn for the default body size of 17 pt and grown with the text
// up to xxxLarge (23 pt), like the add-item bar (L-04).
const double _iconGlyph = 20; // iOS menu symbol at body size
const double _checkGlyph = 16; // D2 check mark (check circle)
const double _checkStroke = 2.6; // iOS menu check weight (no D2 value)
const double _chevronGlyph = 14; // D2-Artikel disclosure chevron
const double _chevronStroke = 2.6; // D2-Artikel
const double _iconBaseText = 17; // D2 body
const double _iconMaxText = 23; // L-04 (body at xxxLarge)

// Shadow: the D2 glass hairline ring plus a deeper drop, since a menu
// floats above everything (D2 `.glass`: 0 0 0 .5 / .05, 0 6 20 / .10).
const double _ringSpread = 0.5; // D2
const double _ringAlpha = 0.05; // D2
const Offset _dropOffset = Offset(0, 10); // D2 6, deepened for a menu
const double _dropBlur = 30; // D2 20, deepened for a menu
const double _dropAlpha = 0.16; // D2 .10, deepened for a menu

/// Konzept 00 §12.20: disabled controls at 40 % opacity.
const double _disabledOpacity = 0.4;

/// The closing spring counts as done once the menu is practically invisible
/// (2 % opacity), so the action runs without waiting for the last frames.
const Tolerance _closeTolerance = Tolerance(distance: 0.02, velocity: 0.5);

/// Smallest height worth scrolling in; below it the menu covers its button.
const double _minScrollHeight = 2 * AvoSizes.hitTarget;

/// One entry of an Avo pull-down menu ([showAvoMenu], [AvoMenuButton]).
///
/// Use [AvoMenuItem.divider] between groups: the menu draws an 8 pt band
/// there. Destructive entries always move to the end, in their own group.
@immutable
class AvoMenuItem {
  /// Creates an entry.
  const AvoMenuItem({
    required this.label,
    this.icon,
    this.onSelected,
    this.destructive = false,
    this.checked = false,
    this.children = const <AvoMenuItem>[],
    this.subtitle,
  }) : _divider = false;

  /// A separator between groups (the 8 pt band). Has no label or action.
  const AvoMenuItem.divider()
    : label = '',
      icon = null,
      onSelected = null,
      destructive = false,
      checked = false,
      children = const <AvoMenuItem>[],
      subtitle = null,
      _divider = true;

  /// Title of the row, 17/22, leading.
  final String label;

  /// Symbol on the trailing side, decorative (VoiceOver reads [label]). It
  /// is drawn in the row colour (red for [destructive]) at about 20 pt and
  /// left out at accessibility text sizes, where the title needs the room.
  final Widget? icon;

  /// Called after the menu has closed. Null disables the row (unless it has
  /// [children]).
  final VoidCallback? onSelected;

  /// Red row at the end of the menu ("Liste löschen").
  final bool destructive;

  /// Shows a check mark on the leading side (the current choice) and is
  /// read as "selected".
  final bool checked;

  /// Entries of a submenu. A row with children opens them in place, with a
  /// back row on top, instead of calling [onSelected].
  final List<AvoMenuItem> children;

  /// Second line under the title, 15/20 secondary (for example "Braucht
  /// eine Verbindung").
  final String? subtitle;

  final bool _divider;

  /// Whether this is a [AvoMenuItem.divider].
  bool get isDivider => _divider;

  /// Whether the row opens a submenu.
  bool get hasSubmenu => children.isNotEmpty;

  /// Whether tapping the row does something.
  bool get enabled => !_divider && (hasSubmenu || onSelected != null);
}

/// Opens a pull-down menu that grows out of [anchor] (Konzept 00 §12.24).
///
/// [anchor] is the trigger's rectangle in global coordinates, for example
/// `box.localToGlobal(Offset.zero) & box.size`; [AvoMenuButton] does this
/// for you.
///
/// - Motion: scale 0.6 → 1 plus opacity on the [AvoMotion.menu] spring, from
///   the anchor's nearest corner; interruptible. Reduce Motion: a short
///   cross-fade only.
/// - Placement: below the anchor, aligned to the anchor's edge on the side
///   it sits on; above it when there is no room below; scrolls when neither
///   side fits (accessibility text sizes). Always inside the safe area and
///   16 pt from the screen edges, 250 to min(320, screen − 32) pt wide.
/// - Rows at least 44 pt, title leading, symbol trailing, groups split by
///   an 8 pt band, a leading check mark for [AvoMenuItem.checked],
///   destructive rows red and last. A row with children opens a submenu in
///   place, with a back row.
/// - Tapping outside, Escape or the system back action closes it. Choosing a
///   row closes it and then calls [AvoMenuItem.onSelected].
/// - Every row is a VoiceOver button. Never a bottom sheet.
///
/// The future completes once the menu is gone (after the chosen action ran).
Future<void> showAvoMenu(
  BuildContext context, {
  required Rect anchor,
  required List<AvoMenuItem> items,
}) {
  if (!items.any((item) => !item.isDivider)) return Future<void>.value();
  final navigator = Navigator.of(context, rootNavigator: true);
  final overlay = navigator.overlay?.context.findRenderObject();
  var localAnchor = anchor;
  if (overlay is RenderBox && overlay.hasSize) {
    localAnchor = Rect.fromPoints(
      overlay.globalToLocal(anchor.topLeft),
      overlay.globalToLocal(anchor.bottomRight),
    );
  }
  final route = _AvoMenuRoute(
    anchor: localAnchor,
    items: items,
    barrierLabel: context.tr('common_close'),
    themes: InheritedTheme.capture(from: context, to: navigator.context),
  );
  unawaited(navigator.push(route));
  return route.done.future;
}

/// A trigger that opens [items] as a pull-down menu growing out of itself
/// ([showAvoMenu]).
///
/// The hit area is at least 44 × 44 pt around [child]; pressing shrinks it
/// to [AvoMotion.pressedScale] on touch down. VoiceOver reads it as a button
/// named [semanticLabel] and offers the top-level entries as actions too.
/// Without any enabled entry the button is disabled. No haptics.
class AvoMenuButton extends StatefulWidget {
  /// Creates a menu trigger.
  const AvoMenuButton({
    super.key,
    required this.child,
    required this.items,
    required this.semanticLabel,
  });

  /// What is shown, for example `AvoIcon(AvoIcons.more)` or a value with a
  /// chevron. Decorative for VoiceOver.
  final Widget child;

  /// The menu entries.
  final List<AvoMenuItem> items;

  /// What VoiceOver reads, for example "Mehr" or "Sortieren".
  final String semanticLabel;

  @override
  State<AvoMenuButton> createState() => _AvoMenuButtonState();
}

class _AvoMenuButtonState extends State<AvoMenuButton> {
  bool _open = false;

  bool get _enabled => widget.items.any((item) => item.enabled);

  Future<void> _show() async {
    if (_open) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final anchor = box.localToGlobal(Offset.zero) & box.size;
    _open = true;
    try {
      await showAvoMenu(context, anchor: anchor, items: widget.items);
    } finally {
      _open = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _enabled;
    final actions = <CustomSemanticsAction, VoidCallback>{
      for (final item in widget.items)
        if (!item.isDivider && !item.hasSubmenu && item.onSelected != null)
          CustomSemanticsAction(label: item.label): item.onSelected!,
    };
    Widget face = ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: AvoSizes.hitTarget,
        minHeight: AvoSizes.hitTarget,
      ),
      child: Center(widthFactor: 1, heightFactor: 1, child: widget.child),
    );
    if (!enabled) face = Opacity(opacity: _disabledOpacity, child: face);
    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      onTap: enabled ? _show : null,
      customSemanticsActions: enabled && actions.isNotEmpty ? actions : null,
      excludeSemantics: true,
      child: PressableScale(onPressed: enabled ? _show : null, child: face),
    );
  }
}

// -------------------------------------------------------------------- route

class _AvoMenuRoute extends PopupRoute<void> {
  _AvoMenuRoute({
    required this.anchor,
    required this.items,
    required this.barrierLabel,
    required this.themes,
  });

  /// The trigger in the overlay's coordinates.
  final Rect anchor;
  final List<AvoMenuItem> items;
  final CapturedThemes themes;

  /// Completes when the menu is gone and the chosen action has run.
  final Completer<void> done = Completer<void>();

  @override
  final String barrierLabel;

  // The barrier is invisible: tapping outside closes, nothing is dimmed.
  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  // The menu animates itself with springs; the route only adds and removes.
  @override
  Duration get transitionDuration => Duration.zero;

  @override
  Duration get reverseTransitionDuration => Duration.zero;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => themes.wrap(_AvoMenuPage(route: this));

  @override
  void dispose() {
    if (!done.isCompleted) done.complete();
    super.dispose();
  }
}

class _AvoMenuPage extends StatefulWidget {
  const _AvoMenuPage({required this.route});

  final _AvoMenuRoute route;

  @override
  State<_AvoMenuPage> createState() => _AvoMenuPageState();
}

class _AvoMenuPageState extends State<_AvoMenuPage>
    with TickerProviderStateMixin {
  /// 0 = closed, 1 = open; drives scale and opacity.
  late final AnimationController _appear = AnimationController(vsync: this);

  /// Fades a submenu page in.
  late final AnimationController _page = AnimationController(
    vsync: this,
    value: 1,
  );
  final ScrollController _scroll = ScrollController();

  /// Open submenus, outermost first.
  final List<AvoMenuItem> _path = <AvoMenuItem>[];
  bool _started = false;
  bool _closing = false;
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = context.reduceMotion;
    if (!_started) {
      _started = true;
      _animate(_appear, 1);
    }
  }

  @override
  void dispose() {
    _appear.dispose();
    _page.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// Springs [controller] to [target] from its current value and velocity,
  /// so every motion can be interrupted; a short fade under Reduce Motion.
  TickerFuture _animate(
    AnimationController controller,
    double target, {
    SpringDescription? spring,
    Tolerance tolerance = Tolerance.defaultTolerance,
  }) {
    if (_reduceMotion) {
      return controller.animateTo(
        target,
        duration: AvoMotion.fadeReduced,
        curve: Curves.easeOut,
      );
    }
    return controller.animateWith(
      SpringSimulation(
        spring ?? AvoMotion.menu,
        controller.value,
        target,
        controller.velocity,
        tolerance: tolerance,
        snapToEnd: true,
      ),
    );
  }

  void _close([AvoMenuItem? chosen]) {
    if (_closing) return;
    setState(() => _closing = true);
    _animate(
      _appear,
      0,
      tolerance: _closeTolerance,
    ).whenCompleteOrCancel(() => _finish(chosen));
  }

  void _finish(AvoMenuItem? chosen) {
    final route = widget.route;
    final navigator = route.navigator;
    if (navigator != null && route.isActive) {
      if (route.isCurrent) {
        navigator.pop();
      } else {
        navigator.removeRoute(route);
      }
    }
    // After the menu left the navigator, so the action may push, pop or
    // open a dialog without hitting the menu.
    chosen?.onSelected?.call();
    if (!route.done.isCompleted) route.done.complete();
  }

  void _select(AvoMenuItem item) {
    if (_closing || !item.enabled) return;
    if (item.hasSubmenu) {
      _openPage(() => _path.add(item));
    } else {
      _close(item);
    }
  }

  void _openPage(VoidCallback change) {
    setState(change);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _page.value = 0;
    _animate(_page, 1, spring: AvoMotion.quick);
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    final insets = MediaQuery.viewInsetsOf(context);
    final safeArea = EdgeInsets.fromLTRB(
      padding.left,
      padding.top,
      padding.right,
      math.max(padding.bottom, insets.bottom),
    );
    final parent = _path.isEmpty ? null : _path.last;
    final items = parent?.children ?? widget.route.items;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: IgnorePointer(
        ignoring: _closing,
        child: _MenuPositioner(
          anchor: widget.route.anchor,
          safeArea: safeArea,
          progress: _appear,
          reduceMotion: _reduceMotion,
          child: Semantics(
            scopesRoute: true,
            explicitChildNodes: true,
            child: _MenuPanel(
              scroll: _scroll,
              page: _page,
              child: KeyedSubtree(
                key: ValueKey<int>(_path.length),
                child: _MenuPageContent(
                  items: items,
                  parent: parent,
                  onBack: () => _openPage(_path.removeLast),
                  onSelect: _select,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// -------------------------------------------------------------------- panel

/// The white (dark: raised grey) rounded surface with shadow, scrolling its
/// rows when they do not fit.
class _MenuPanel extends StatelessWidget {
  const _MenuPanel({
    required this.scroll,
    required this.page,
    required this.child,
  });

  final ScrollController scroll;
  final Animation<double> page;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final radius = BorderRadius.circular(_menuRadius);
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: colors.surfaceRaised,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: highContrast
              ? BorderSide(color: colors.separator, width: AvoSizes.hairline)
              : BorderSide.none,
        ),
        shadows: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: _ringAlpha),
            spreadRadius: _ringSpread,
          ),
          BoxShadow(
            color: colors.shadow.withValues(alpha: _dropAlpha),
            offset: _dropOffset,
            blurRadius: _dropBlur,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: CupertinoScrollbar(
          controller: scroll,
          child: SingleChildScrollView(
            controller: scroll,
            primary: false,
            child: FadeTransition(opacity: page, child: child),
          ),
        ),
      ),
    );
  }
}

/// Rows of one menu page: optional back row, then the groups.
class _MenuPageContent extends StatelessWidget {
  const _MenuPageContent({
    required this.items,
    required this.parent,
    required this.onBack,
    required this.onSelect,
  });

  final List<AvoMenuItem> items;
  final AvoMenuItem? parent;
  final VoidCallback onBack;
  final ValueChanged<AvoMenuItem> onSelect;

  /// Splits [items] at dividers, drops empty groups and moves destructive
  /// rows into a last group of their own.
  static List<List<AvoMenuItem>> _groups(List<AvoMenuItem> items) {
    final groups = <List<AvoMenuItem>>[<AvoMenuItem>[]];
    final destructive = <AvoMenuItem>[];
    for (final item in items) {
      if (item.isDivider) {
        if (groups.last.isNotEmpty) groups.add(<AvoMenuItem>[]);
      } else if (item.destructive) {
        destructive.add(item);
      } else {
        groups.last.add(item);
      }
    }
    groups.removeWhere((group) => group.isEmpty);
    if (destructive.isNotEmpty) groups.add(destructive);
    return groups;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final typography = context.typography;
    final scale =
        math.min(typography.sizeOf(AvoTextStyle.body), _iconMaxText) /
        _iconBaseText;
    final groups = _groups(items);
    final checkColumn = items.any((item) => item.checked && !item.isDivider);
    final firstEnabled = items.where((item) => item.enabled).firstOrNull;

    final band = ExcludeSemantics(
      child: ColoredBox(
        color: colors.background,
        child: const SizedBox(height: _bandHeight, width: double.infinity),
      ),
    );
    final hairline = ExcludeSemantics(
      child: ColoredBox(
        color: colors.separator,
        child: const SizedBox(
          height: AvoSizes.hairline,
          width: double.infinity,
        ),
      ),
    );

    final children = <Widget>[];
    final parent = this.parent;
    if (parent != null) {
      children
        ..add(
          _MenuRow(
            label: parent.label,
            semanticLabel: context.tr(
              'common_back_to',
              params: {'title': parent.label},
            ),
            weight: FontWeight.w600,
            color: colors.label,
            autofocus: firstEnabled == null,
            leading: AvoIcon(
              AvoIcons.chevronBack,
              size: _chevronGlyph * scale,
              strokeWidth: _chevronStroke,
              color: colors.label,
            ),
            onTap: onBack,
          ),
        )
        ..add(band);
    }
    for (var g = 0; g < groups.length; g++) {
      if (g > 0) children.add(band);
      final group = groups[g];
      for (var i = 0; i < group.length; i++) {
        if (i > 0) children.add(hairline);
        children.add(
          _itemRow(
            context,
            group[i],
            scale: scale,
            checkColumn: checkColumn,
            autofocus: identical(group[i], firstEnabled),
          ),
        );
      }
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  Widget _itemRow(
    BuildContext context,
    AvoMenuItem item, {
    required double scale,
    required bool checkColumn,
    required bool autofocus,
  }) {
    final colors = context.colors;
    final color = item.destructive ? colors.destructive : colors.label;
    final checkSize = _checkGlyph * scale;
    Widget? trailing;
    if (item.hasSubmenu) {
      trailing = AvoIcon(
        AvoIcons.chevronRight,
        size: _chevronGlyph * scale,
        strokeWidth: _chevronStroke,
        color: colors.secondaryLabel,
      );
    } else if (item.icon != null && !context.isAccessibilityText) {
      final side = _iconGlyph * scale;
      trailing = ExcludeSemantics(
        child: ColorFiltered(
          colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
          child: IconTheme.merge(
            data: IconThemeData(size: side, color: color),
            child: SizedBox.square(
              dimension: side,
              child: FittedBox(child: item.icon),
            ),
          ),
        ),
      );
    }
    return _MenuRow(
      label: item.label,
      subtitle: item.subtitle,
      color: color,
      enabled: item.enabled,
      selected: checkColumn ? item.checked : null,
      autofocus: autofocus,
      leading: checkColumn
          ? SizedBox.square(
              dimension: checkSize,
              child: item.checked
                  ? AvoIcon(
                      AvoIcons.check,
                      size: checkSize,
                      strokeWidth: _checkStroke,
                      color: color,
                    )
                  : null,
            )
          : null,
      trailing: trailing,
      onTap: () => onSelect(item),
    );
  }
}

/// One menu row: at least 44 pt, title (and subtitle) leading, glyph
/// trailing. Highlights with the fill colour the moment a finger goes down,
/// like iOS menus, and when focused from a keyboard.
class _MenuRow extends StatefulWidget {
  const _MenuRow({
    required this.label,
    required this.color,
    required this.onTap,
    this.subtitle,
    this.leading,
    this.trailing,
    this.enabled = true,
    this.selected,
    this.semanticLabel,
    this.weight,
    this.autofocus = false,
  });

  final String label;
  final String? subtitle;
  final Color color;
  final Widget? leading;
  final Widget? trailing;
  final bool enabled;
  final bool? selected;

  /// Replaces what VoiceOver reads (back row: "Zurück zu …").
  final String? semanticLabel;
  final FontWeight? weight;
  final bool autofocus;
  final VoidCallback onTap;

  @override
  State<_MenuRow> createState() => _MenuRowState();
}

class _MenuRowState extends State<_MenuRow> {
  bool _pressed = false;
  bool _focused = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final enabled = widget.enabled;
    final highlighted = enabled && (_pressed || _focused);
    final subtitle = widget.subtitle;

    Widget row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AvoSizes.hitTarget),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AvoSpacing.l,
          vertical: _rowPadV,
        ),
        child: Row(
          children: [
            if (widget.leading != null) ...[
              ExcludeSemantics(child: widget.leading!),
              const SizedBox(width: AvoSpacing.s),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.label,
                    style: context.text(
                      AvoTextStyle.body,
                      color: widget.color,
                      weight: widget.weight,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle,
                      style: context.text(
                        AvoTextStyle.subhead,
                        color: colors.secondaryLabel,
                      ),
                    ),
                ],
              ),
            ),
            if (widget.trailing != null) ...[
              const SizedBox(width: AvoSpacing.m),
              ExcludeSemantics(child: widget.trailing!),
            ],
          ],
        ),
      ),
    );
    row = ColoredBox(
      color: highlighted ? colors.fill : colors.fill.withValues(alpha: 0),
      child: row,
    );
    if (!enabled) row = Opacity(opacity: _disabledOpacity, child: row);

    return Semantics(
      container: true,
      button: true,
      enabled: enabled,
      selected: widget.selected,
      label: widget.semanticLabel,
      onTap: enabled ? widget.onTap : null,
      excludeSemantics: widget.semanticLabel != null,
      child: FocusableActionDetector(
        enabled: enabled,
        autofocus: widget.autofocus,
        onShowFocusHighlight: (value) {
          if (mounted && value != _focused) setState(() => _focused = value);
        },
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapDown: enabled ? (_) => _setPressed(true) : null,
          onTapUp: enabled ? (_) => _setPressed(false) : null,
          onTapCancel: enabled ? () => _setPressed(false) : null,
          onTap: enabled ? widget.onTap : null,
          child: row,
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------- layout

/// Places the menu next to its anchor and paints it scaled and faded by
/// [progress] around the anchor's corner, without rebuilding per frame.
class _MenuPositioner extends SingleChildRenderObjectWidget {
  const _MenuPositioner({
    required this.anchor,
    required this.safeArea,
    required this.progress,
    required this.reduceMotion,
    required super.child,
  });

  final Rect anchor;
  final EdgeInsets safeArea;
  final Animation<double> progress;
  final bool reduceMotion;

  @override
  _RenderMenuPositioner createRenderObject(BuildContext context) =>
      _RenderMenuPositioner(
        anchor: anchor,
        safeArea: safeArea,
        progress: progress,
        reduceMotion: reduceMotion,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMenuPositioner renderObject,
  ) {
    renderObject
      ..anchor = anchor
      ..safeArea = safeArea
      ..progress = progress
      ..reduceMotion = reduceMotion;
  }
}

class _RenderMenuPositioner extends RenderBox
    with RenderObjectWithChildMixin<RenderBox> {
  _RenderMenuPositioner({
    required Rect anchor,
    required EdgeInsets safeArea,
    required Animation<double> progress,
    required bool reduceMotion,
  }) : _anchor = anchor,
       _safeArea = safeArea,
       _progress = progress,
       _reduceMotion = reduceMotion;

  Rect _anchor;
  set anchor(Rect value) {
    if (value == _anchor) return;
    _anchor = value;
    markNeedsLayout();
  }

  EdgeInsets _safeArea;
  set safeArea(EdgeInsets value) {
    if (value == _safeArea) return;
    _safeArea = value;
    markNeedsLayout();
  }

  Animation<double> _progress;
  set progress(Animation<double> value) {
    if (value == _progress) return;
    if (attached) _progress.removeListener(markNeedsPaint);
    _progress = value;
    if (attached) _progress.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  bool _reduceMotion;
  set reduceMotion(bool value) {
    if (value == _reduceMotion) return;
    _reduceMotion = value;
    markNeedsPaint();
  }

  /// Scale origin in the menu's own coordinates (the anchor's corner).
  Offset _pivot = Offset.zero;

  final LayerHandle<OpacityLayer> _opacityLayer = LayerHandle<OpacityLayer>();
  final LayerHandle<TransformLayer> _transformLayer =
      LayerHandle<TransformLayer>();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _progress.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _progress.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _opacityLayer.layer = null;
    _transformLayer.layer = null;
    super.dispose();
  }

  @override
  bool get sizedByParent => true;

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      constraints.biggest;

  double get _t => _progress.value.clamp(0.0, 1.0);

  /// The menu's transform in this box's coordinates (child offset excluded).
  Matrix4 _scaleMatrix() {
    final s = _reduceMotion ? 1.0 : 0.6 + 0.4 * _t;
    final child = this.child;
    final origin = child == null
        ? Offset.zero
        : (child.parentData! as BoxParentData).offset + _pivot;
    return Matrix4.diagonal3Values(s, s, 1)
      ..setTranslationRaw(origin.dx * (1 - s), origin.dy * (1 - s), 0);
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) return;
    final anchor = _anchor;
    final left = _safeArea.left + AvoSpacing.screen;
    final right = size.width - _safeArea.right - AvoSpacing.screen;
    final top = _safeArea.top + _edgeGap;
    final bottom = size.height - _safeArea.bottom - _edgeGap;
    final availableWidth = math.max(0.0, right - left);
    final availableHeight = math.max(0.0, bottom - top);

    final maxWidth = math.min(_menuMaxWidth, availableWidth);
    final minWidth = math.min(_menuMinWidth, maxWidth);
    final width = child
        .getMaxIntrinsicWidth(double.infinity)
        .clamp(minWidth, maxWidth);

    BoxConstraints sized(double maxHeight) => BoxConstraints(
      minWidth: width,
      maxWidth: width,
      maxHeight: math.max(0.0, maxHeight),
    );

    final below = math.max(0.0, bottom - (anchor.bottom + _anchorGap));
    final above = math.max(0.0, (anchor.top - _anchorGap) - top);
    child.layout(sized(availableHeight), parentUsesSize: true);
    var height = child.size.height;

    bool opensDown;
    double y;
    if (height <= below) {
      opensDown = true;
      y = anchor.bottom + _anchorGap;
    } else if (height <= above) {
      opensDown = false;
      y = anchor.top - _anchorGap - height;
    } else if (math.max(below, above) >= _minScrollHeight) {
      // Neither side fits: take the larger one and scroll.
      opensDown = below >= above;
      child.layout(sized(opensDown ? below : above), parentUsesSize: true);
      height = child.size.height;
      y = opensDown
          ? anchor.bottom + _anchorGap
          : anchor.top - _anchorGap - height;
    } else {
      // The anchor fills the screen: cover it rather than squeeze the menu.
      opensDown = anchor.center.dy <= size.height / 2;
      y = anchor.center.dy - height / 2;
    }
    y = y.clamp(top, math.max(top, bottom - height));

    final alignEnd = anchor.center.dx > size.width / 2;
    var x = alignEnd ? anchor.right - width : anchor.left;
    x = x.clamp(left, math.max(left, right - width));

    (child.parentData! as BoxParentData).offset = Offset(x, y);
    final cornerX = (alignEnd ? anchor.right : anchor.left).clamp(x, x + width);
    final cornerY = opensDown ? anchor.bottom : anchor.top;
    _pivot = Offset(cornerX - x, cornerY - y);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    final t = _t;
    if (child == null || t <= 0) {
      _opacityLayer.layer = null;
      _transformLayer.layer = null;
      return;
    }
    final childOffset = (child.parentData! as BoxParentData).offset;
    _opacityLayer.layer = context.pushOpacity(offset, (t * 255).round(), (
      context,
      offset,
    ) {
      _transformLayer.layer = context.pushTransform(
        needsCompositing,
        offset,
        _scaleMatrix(),
        (context, offset) => context.paintChild(child, offset + childOffset),
        oldLayer: _transformLayer.layer,
      );
    }, oldLayer: _opacityLayer.layer);
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final offset = (child.parentData! as BoxParentData).offset;
    transform
      ..multiply(_scaleMatrix())
      ..multiply(Matrix4.translationValues(offset.dx, offset.dy, 0));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null || _t <= 0) return false;
    final offset = (child.parentData! as BoxParentData).offset;
    final transform = _scaleMatrix()
      ..multiply(Matrix4.translationValues(offset.dx, offset.dy, 0));
    return result.addWithPaintTransform(
      transform: transform,
      position: position,
      hitTest: (result, position) => child.hitTest(result, position: position),
    );
  }
}
