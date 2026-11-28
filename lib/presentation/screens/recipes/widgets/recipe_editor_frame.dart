import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/avo_menu.dart';
import 'package:shoply/presentation/widgets/design/glass_icon_button.dart';
import 'package:shoply/presentation/widgets/design/glass_toolbar.dart';
import 'package:shoply/presentation/widgets/design/progress.dart';

/// Labels in the floating glass grow up to xxxL (body 23 pt) and then stay
/// (Konzept 13 §2.7, E-19).
const double _chromeMaxScale = 23 / 17;
const double _closeGlyph = 18; // D2 X-Essen
const double _titleChevron = 20;

/// Width of the strip at the left edge that starts the swipe back (iOS).
const double _edgeWidth = AvoSpacing.xl;

/// The fade under the floating header; also the gap above the step title.
const double _headerFade = AvoSpacing.l;

/// The frame of the recipe editor in the style of [FullScreenEditor]: glass
/// close (X) on the left, "Mehr" and the tinted capsule "Weiter" /
/// "Veröffentlichen" on the right, the progress line under it. Toolbar,
/// progress and status float over the step with a scroll edge fade, so the
/// step scrolls under them; [RecipeEditorFrame.contentTopOf] is where the
/// step's content starts. The keyboard shrinks the step, so the focused
/// field stays visible.
class RecipeEditorFrame extends StatelessWidget {
  const RecipeEditorFrame({
    super.key,
    required this.step,
    required this.stepCount,
    required this.onClose,
    required this.nextLabel,
    required this.onNext,
    required this.menuItems,
    required this.body,
    this.working = false,
    this.status,
    this.onBackDragStart,
    this.onBackDragUpdate,
    this.onBackDragEnd,
  });

  /// 0-based.
  final int step;
  final int stepCount;
  final VoidCallback onClose;
  final String nextLabel;

  /// Null dims "Weiter" (while loading).
  final VoidCallback? onNext;

  /// The "Mehr" menu ("Entwurf verwerfen").
  final List<AvoMenuEntry> menuItems;

  /// The pages of the steps.
  final Widget body;

  /// Publishing: an activity indicator in the capsule, taps blocked.
  final bool working;

  /// One [StatusRow] under the progress line (offline, not saved).
  final Widget? status;

  /// A drag from the left edge began (one step back, following the finger).
  final VoidCallback? onBackDragStart;

  /// The finger moved by this many points (positive = to the right); null
  /// turns the edge swipe off.
  final ValueChanged<double>? onBackDragUpdate;

  /// The finger lifted with this velocity in points per second (positive =
  /// to the right).
  final ValueChanged<double>? onBackDragEnd;

  /// Where the step content starts under the floating header (status bar,
  /// toolbar, progress line, status, fade). 0 outside a frame.
  static double contentTopOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ContentTop>()?.top ?? 0;

  Widget _header(BuildContext context) {
    final colors = context.colors;
    final status = this.status;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ColoredBox(
          color: colors.background,
          child: Padding(
            padding: EdgeInsets.only(top: GlassToolbar.topOffset(context)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: _chromeMaxScale,
                  child: GlassToolbar(
                    leading: GlassIconButton(
                      icon: const AvoIcon(AvoIcons.xmark, size: _closeGlyph),
                      semanticLabel: context.tr('common_close'),
                      onPressed: onClose,
                    ),
                    trailing: [
                      if (menuItems.isNotEmpty) AvoMenuButton(items: menuItems),
                      AppButton.primary(
                        label: nextLabel,
                        floating: true,
                        working: working,
                        workingLabel: context.tr('recipe_editor_publishing'),
                        onPressed: onNext,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AvoSpacing.m),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AvoSpacing.screen,
                  ),
                  child: ProgressLine(
                    value: (step + 1) / stepCount,
                    semanticLabel: context.tr('common_progress'),
                    semanticValue: context.tr(
                      'recipe_editor_step_of',
                      params: {'n': '${step + 1}', 'total': '$stepCount'},
                    ),
                  ),
                ),
                if (status != null)
                  Padding(
                    padding: const EdgeInsets.only(top: AvoSpacing.s),
                    child: status,
                  ),
              ],
            ),
          ),
        ),
        // Content scrolling up fades out under the chrome (D2 scroll edge).
        const ScrollEdgeFade(height: _headerFade),
      ],
    );
  }

  Widget _content(BuildContext context, double top) {
    final update = onBackDragUpdate;
    final end = onBackDragEnd;
    return _ContentTop(
      top: top,
      child: Stack(
        children: [
          Positioned.fill(child: body),
          if (update != null)
            Positioned(
              left: 0,
              top: top,
              bottom: 0,
              width: _edgeWidth,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                excludeFromSemantics: true,
                onHorizontalDragStart: (_) => onBackDragStart?.call(),
                onHorizontalDragUpdate: (d) => update(d.primaryDelta ?? 0),
                onHorizontalDragEnd: (d) => end?.call(d.primaryVelocity ?? 0),
                onHorizontalDragCancel: () => end?.call(0),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ColoredBox(
      color: colors.background,
      child: _KeyboardInset(
        // The header is laid out first; the step gets its height in the same
        // layout pass (no measuring after the frame), like Scaffold does for
        // a body behind its app bar.
        child: CustomMultiChildLayout(
          delegate: _FrameLayout(),
          children: [
            LayoutId(
              id: _FrameSlot.body,
              child: LayoutBuilder(
                builder: (context, constraints) => Semantics(
                  container: true,
                  sortKey: const OrdinalSortKey(1),
                  child: _content(
                    context,
                    constraints is _FrameConstraints
                        ? constraints.headerHeight
                        : 0,
                  ),
                ),
              ),
            ),
            LayoutId(
              id: _FrameSlot.header,
              // VoiceOver reads the toolbar first, then the step.
              child: Semantics(
                container: true,
                explicitChildNodes: true,
                sortKey: const OrdinalSortKey(0),
                child: _header(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _FrameSlot { header, body }

/// Box constraints of the step that also carry the header height.
class _FrameConstraints extends BoxConstraints {
  _FrameConstraints(super.size, {required this.headerHeight}) : super.tight();

  final double headerHeight;

  @override
  bool operator ==(Object other) =>
      other is _FrameConstraints &&
      super == other &&
      other.headerHeight == headerHeight;

  @override
  int get hashCode => Object.hash(super.hashCode, headerHeight);
}

class _FrameLayout extends MultiChildLayoutDelegate {
  @override
  void performLayout(Size size) {
    final header = layoutChild(
      _FrameSlot.header,
      BoxConstraints.tightFor(
        width: size.width,
      ).copyWith(maxHeight: size.height),
    );
    positionChild(_FrameSlot.header, Offset.zero);
    layoutChild(
      _FrameSlot.body,
      _FrameConstraints(size, headerHeight: header.height),
    );
    positionChild(_FrameSlot.body, Offset.zero);
  }

  @override
  bool shouldRelayout(_FrameLayout oldDelegate) => false;
}

class _ContentTop extends InheritedWidget {
  const _ContentTop({required this.top, required super.child});

  final double top;

  @override
  bool updateShouldNotify(_ContentTop oldWidget) => oldWidget.top != top;
}

/// Shrinks its child by the keyboard height. Only this widget depends on the
/// keyboard inset, so the frame is not rebuilt per keyboard frame.
class _KeyboardInset extends StatelessWidget {
  const _KeyboardInset({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: MediaQuery.removeViewInsets(
        context: context,
        removeBottom: true,
        child: child,
      ),
    );
  }
}

/// One step of the editor: the step name as a large title that opens the
/// step menu (Wayfinding: "Zutaten ⌄", under it "Neues Rezept · 3 von 4"),
/// then the step's sections. Scrolls; dragging hides the keyboard.
class RecipeEditorStepPage extends StatelessWidget {
  const RecipeEditorStepPage({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onTitleTap,
    required this.child,
  });

  final String title;

  /// "Neues Rezept · 3 von 4".
  final String subtitle;

  /// Opens the step menu, anchored at the title.
  final ValueChanged<BuildContext> onTitleTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // The editor covers the tab bar: only the home indicator (zero while
    // the keyboard is up) and a section gap below the last field.
    final bottom = MediaQuery.paddingOf(context).bottom + AvoSpacing.section;
    return SingleChildScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.only(
        top: RecipeEditorFrame.contentTopOf(context),
        bottom: bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.screen),
            child: Builder(
              builder: (anchor) => Semantics(
                button: true,
                header: true,
                label: '$title, $subtitle',
                hint: context.tr('recipe_editor_switch_step'),
                excludeSemantics: true,
                onTap: () => onTitleTap(anchor),
                child: PressableScale(
                  onPressed: () => onTitleTap(anchor),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              style: context.text(AvoTextStyle.largeTitle),
                            ),
                          ),
                          const SizedBox(width: AvoSpacing.s),
                          AvoIcon(
                            AvoIcons.chevronDown,
                            size: _titleChevron,
                            color: colors.secondaryLabel,
                          ),
                        ],
                      ),
                      Text(
                        subtitle,
                        style: context.text(
                          AvoTextStyle.footnote,
                          color: colors.secondaryLabel,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: AvoSpacing.l),
          child,
        ],
      ),
    );
  }
}
