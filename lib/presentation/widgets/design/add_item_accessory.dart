import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/glass_surface.dart';

// D2 "Bottom-Accessory" (D2-Komponenten): glass, at least 52 high, radius 26,
// padding 0 14 0 10, gap 10, tinted circle 32 with a 16 pt plus (stroke
// 2.8), microphone 22 pt in a 44 pt button with margin 0 -6.
const double _padStart = 10; // D2
const double _padEnd = 14; // D2
const double _gap = 10; // D2
const double _addCircle = 32; // D2
const double _addGlyph = 16; // D2
const double _addStroke = 2.8; // D2
const double _micGlyph = 22; // D2
const double _micOverlap = 6; // D2 (margin 0 -6 around the 44 pt button)

/// Space above and below the text lines: (52 - 22) / 2, so one line at the
/// default size gives exactly the D2 height (L-04: height = lines × line
/// height + 30).
const double _textPadV = 15; // D2

// L-04 width rules: the field never gets narrower than 160 pt (the
// dictation button goes first), and the trailing value only shows while the
// field keeps at least 200 pt.
const double _minField = 160; // L-04
const double _minFieldWithTrailing = 200; // L-04

// L-04: the glyphs grow with the body text up to xxxLarge (23 pt) and stay
// there; they were drawn for the default body size of 17 pt.
const double _iconBaseText = 17; // D2 body
const double _iconMaxText = 23; // L-04 (body at xxxLarge)

/// The D2 add-item bar that floats above the tab bar on a list screen
/// (Konzept 00 §12.4, D2 "Bottom-Accessory"): a tinted plus on the leading
/// side, one text field, an optional dictation button and an optional
/// trailing value such as the estimated total "≈ 23,80 €".
///
/// Height comes only from the content, in the same layout pass: one line of
/// text gives the D2 height of 52 pt, longer entries wrap up to three lines
/// (two from AX3 on) and then scroll inside the field. There is no fixed
/// height, no measuring after the frame and no rebuild per keystroke (only
/// when the field flips between empty and not empty). This is the fix for
/// the clipped text of the old composer (A3).
///
/// The glass ([GlassSurface], floating layer) is a capsule while the text
/// fits on one line and a rounded rectangle with the same corner radius once
/// it wraps.
///
/// Width rules (L-04): the field is never narrower than 160 pt, otherwise
/// the dictation button is hidden; [trailing] only shows while the field
/// keeps at least 200 pt. Hidden parts are neither painted, hit-tested nor
/// read by VoiceOver.
///
/// Return adds the trimmed text through [onSubmit], clears the field and
/// keeps the keyboard up; an empty entry does nothing. The plus adds the text
/// as well while there is some; on an empty field it calls [onAddTap] (for
/// example the import menu) or, without one, focuses the field. No haptics
/// (Konzept 00 §11: never on buttons or fields).
///
/// Place it on the floating layer only (it uses the native glass on iOS),
/// [ShellInsets.aboveTabBar] above the bottom, 16 pt from the screen edges.
class AddItemAccessory extends StatefulWidget {
  /// Creates the add-item bar.
  const AddItemAccessory({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onSubmit,
    this.onAddTap,
    this.onDictate,
    this.trailing,
    this.hint,
    this.leadingOverride,
    this.addTapLabel,
  });

  /// The text of the field. The bar listens to it to know whether the field
  /// is empty.
  final TextEditingController controller;

  /// Focus of the field. Kept after adding, so several items can be typed in
  /// a row.
  final FocusNode focusNode;

  /// Called with the trimmed text when an item is added (Return or the plus
  /// with text). Never called with an empty string.
  final ValueChanged<String> onSubmit;

  /// What the plus does while the field is empty, for example opening the
  /// import menu. Null: the plus focuses the field.
  final VoidCallback? onAddTap;

  /// Starts dictation. Null hides the microphone.
  final VoidCallback? onDictate;

  /// A small value after the microphone, for example the estimated total
  /// `Text('≈ 23,80 €')` in footnote semibold with tabular figures. Shown
  /// only while the field keeps at least 200 pt.
  final Widget? trailing;

  /// Placeholder and VoiceOver label of the field; defaults to
  /// "Artikel hinzufügen" (`add_item`).
  final String? hint;

  /// Replaces the plus, for example with a progress indicator while a
  /// shopping note is being read. It gets a 44 × 44 pt minimum box.
  final Widget? leadingOverride;

  /// VoiceOver label of the plus while the field is empty and [onAddTap] is
  /// set (for example "Zettel importieren"). With text in the field, or
  /// without [onAddTap], the plus reads "Hinzufügen" (`add`).
  final String? addTapLabel;

  @override
  State<AddItemAccessory> createState() => _AddItemAccessoryState();
}

class _AddItemAccessoryState extends State<AddItemAccessory> {
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    _hasText = _trimmed.isNotEmpty;
    widget.controller.addListener(_onText);
  }

  @override
  void didUpdateWidget(AddItemAccessory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onText);
      widget.controller.addListener(_onText);
      _hasText = _trimmed.isNotEmpty;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    super.dispose();
  }

  String get _trimmed => widget.controller.text.trim();

  /// The only rebuild driven by typing: empty <-> not empty (the plus
  /// changes what it does and what VoiceOver reads).
  void _onText() {
    final hasText = _trimmed.isNotEmpty;
    if (hasText != _hasText && mounted) setState(() => _hasText = hasText);
  }

  void _submit() {
    final text = _trimmed;
    if (text.isEmpty) return;
    // Clear first so listeners (suggestions, offers) do not run again on
    // the old text, then hand it over.
    widget.controller.clear();
    widget.onSubmit(text);
    widget.focusNode.requestFocus();
  }

  void _onPlus() {
    if (_trimmed.isNotEmpty) {
      _submit();
    } else if (widget.onAddTap != null) {
      widget.onAddTap!();
    } else {
      widget.focusNode.requestFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final typography = context.typography;
    final bodySize = typography.sizeOf(AvoTextStyle.body);
    final lineHeight = typography.lineHeightOf(AvoTextStyle.body);
    final iconScale = math.min(bodySize, _iconMaxText) / _iconBaseText;
    final maxLines = typography.category.index >= ContentSizeCategory.ax3.index
        ? 2
        : 3;
    final singleLineHeight = math.max(
      AvoSizes.accessoryHeight,
      lineHeight + 2 * _textPadV,
    );
    final hint = widget.hint ?? context.tr('add_item');
    final circle = _addCircle * iconScale;
    final leadingOverlap = math.max(0.0, (AvoSizes.hitTarget - circle) / 2);

    final plusLabel = !_hasText && widget.onAddTap != null
        ? (widget.addTapLabel ?? context.tr('add'))
        : context.tr('add');
    final leading = widget.leadingOverride != null
        ? _HitBox(child: widget.leadingOverride!)
        : _AddButton(
            label: plusLabel,
            diameter: circle,
            glyph: _addGlyph * iconScale,
            onPressed: _onPlus,
          );

    final field = Semantics(
      label: hint,
      child: Material(
        type: MaterialType.transparency,
        child: TextField(
          controller: widget.controller,
          focusNode: widget.focusNode,
          minLines: 1,
          maxLines: maxLines,
          keyboardType: TextInputType.text,
          // Done never inserts a line break on iOS; Return adds the item.
          textInputAction: TextInputAction.done,
          textCapitalization: TextCapitalization.sentences,
          keyboardAppearance: Theme.of(context).brightness,
          style: context.text(AvoTextStyle.body),
          cursorColor: colors.tint,
          decoration: InputDecoration(
            // Drawn as a widget so VoiceOver reads the stable label above
            // once, also after typing, instead of the placeholder text.
            hint: ExcludeSemantics(
              child: Text(
                hint,
                maxLines: maxLines,
                overflow: TextOverflow.ellipsis,
                style: context.text(
                  AvoTextStyle.body,
                  color: colors.placeholder,
                ),
              ),
            ),
            hintMaxLines: maxLines,
            // The placeholder only takes space while it is visible, so a
            // wrapped placeholder never keeps the bar tall after typing.
            maintainHintSize: false,
            hintFadeDuration: Duration.zero,
            isDense: true,
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            disabledBorder: InputBorder.none,
            errorBorder: InputBorder.none,
            focusedErrorBorder: InputBorder.none,
            constraints: const BoxConstraints(),
            contentPadding: const EdgeInsets.symmetric(vertical: _textPadV),
          ),
          // Present, so Done does not drop the focus.
          onEditingComplete: () {},
          onSubmitted: (_) => _submit(),
        ),
      ),
    );

    final dictate = widget.onDictate == null
        ? null
        : _DictateButton(
            label: context.tr('common_dictate'),
            glyph: _micGlyph * iconScale,
            onPressed: widget.onDictate!,
          );

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: GlassSurface(
            // A new text size changes the radius; the native glass reads
            // its shape only when it is created.
            key: ValueKey<double>(singleLineHeight),
            shape: GlassShape.rounded,
            radius: singleLineHeight / 2,
            child: const SizedBox.expand(),
          ),
        ),
        _AccessoryLayout(
          leading: leading,
          field: field,
          dictate: dictate,
          trailing: widget.trailing,
          leadingOverlap: leadingOverlap,
          lineHeight: lineHeight,
          textDirection: Directionality.of(context),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ buttons

/// The tinted plus: a 32 pt circle (grows with the text up to xxxLarge) in
/// a 44 pt hit area.
class _AddButton extends StatelessWidget {
  const _AddButton({
    required this.label,
    required this.diameter,
    required this.glyph,
    required this.onPressed,
  });

  final String label;
  final double diameter;
  final double glyph;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final side = math.max(AvoSizes.hitTarget, diameter);
    return TextFieldTapRegion(
      child: Semantics(
        container: true,
        button: true,
        label: label,
        onTap: onPressed,
        excludeSemantics: true,
        child: PressableScale(
          onPressed: onPressed,
          child: SizedBox.square(
            dimension: side,
            child: Center(
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: colors.tintFill,
                  shape: const CircleBorder(),
                ),
                child: SizedBox.square(
                  dimension: diameter,
                  child: Center(
                    child: AvoIcon(
                      AvoIcons.plus,
                      size: glyph,
                      color: colors.onTint,
                      strokeWidth: _addStroke,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The microphone: 22 pt glyph (grows up to xxxLarge) in a 44 pt button.
class _DictateButton extends StatelessWidget {
  const _DictateButton({
    required this.label,
    required this.glyph,
    required this.onPressed,
  });

  final String label;
  final double glyph;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final side = math.max(AvoSizes.hitTarget, glyph);
    return TextFieldTapRegion(
      child: Semantics(
        container: true,
        button: true,
        label: label,
        onTap: onPressed,
        excludeSemantics: true,
        child: PressableScale(
          onPressed: onPressed,
          child: SizedBox.square(
            dimension: side,
            child: Center(child: AvoIcon(AvoIcons.mic, size: glyph)),
          ),
        ),
      ),
    );
  }
}

/// Gives [AddItemAccessory.leadingOverride] the same 44 pt box as the plus.
class _HitBox extends StatelessWidget {
  const _HitBox({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TextFieldTapRegion(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: AvoSizes.hitTarget,
          minHeight: AvoSizes.hitTarget,
        ),
        child: Center(widthFactor: 1, heightFactor: 1, child: child),
      ),
    );
  }
}

// ------------------------------------------------------------------- layout

enum _Slot { leading, field, dictate, trailing }

/// Lays out plus, field, microphone and trailing value in one pass. It
/// decides from the real widths which optional parts fit (L-04), takes its
/// height from the field and aligns the controls with the last text line.
class _AccessoryLayout
    extends SlottedMultiChildRenderObjectWidget<_Slot, RenderBox> {
  const _AccessoryLayout({
    required this.leading,
    required this.field,
    required this.dictate,
    required this.trailing,
    required this.leadingOverlap,
    required this.lineHeight,
    required this.textDirection,
  });

  final Widget leading;
  final Widget field;
  final Widget? dictate;
  final Widget? trailing;
  final double leadingOverlap;
  final double lineHeight;
  final TextDirection textDirection;

  @override
  Iterable<_Slot> get slots => _Slot.values;

  @override
  Widget? childForSlot(_Slot slot) => switch (slot) {
    _Slot.leading => leading,
    _Slot.field => field,
    _Slot.dictate => dictate,
    _Slot.trailing => trailing,
  };

  @override
  _RenderAccessory createRenderObject(BuildContext context) => _RenderAccessory(
    leadingOverlap: leadingOverlap,
    lineHeight: lineHeight,
    textDirection: textDirection,
  );

  @override
  void updateRenderObject(BuildContext context, _RenderAccessory renderObject) {
    renderObject
      ..leadingOverlap = leadingOverlap
      ..lineHeight = lineHeight
      ..textDirection = textDirection;
  }
}

/// Result of one measuring pass.
class _Plan {
  const _Plan({
    required this.width,
    required this.height,
    required this.fieldStart,
    required this.fieldSize,
    required this.leadingSize,
    required this.dictateSize,
    required this.trailingSize,
    required this.showDictate,
    required this.showTrailing,
  });

  final double width;
  final double height;
  final double fieldStart;
  final Size fieldSize;
  final Size leadingSize;
  final Size dictateSize;
  final Size trailingSize;
  final bool showDictate;
  final bool showTrailing;
}

typedef _Measure = Size Function(RenderBox child, BoxConstraints constraints);

class _RenderAccessory extends RenderBox
    with SlottedContainerRenderObjectMixin<_Slot, RenderBox> {
  _RenderAccessory({
    required double leadingOverlap,
    required double lineHeight,
    required TextDirection textDirection,
  }) : _leadingOverlap = leadingOverlap,
       _lineHeight = lineHeight,
       _textDirection = textDirection;

  double _leadingOverlap;
  set leadingOverlap(double value) {
    if (value == _leadingOverlap) return;
    _leadingOverlap = value;
    markNeedsLayout();
  }

  double _lineHeight;
  set lineHeight(double value) {
    if (value == _lineHeight) return;
    _lineHeight = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  RenderBox? get _leading => childForSlot(_Slot.leading);
  RenderBox? get _field => childForSlot(_Slot.field);
  RenderBox? get _dictate => childForSlot(_Slot.dictate);
  RenderBox? get _trailing => childForSlot(_Slot.trailing);

  bool _showDictate = false;
  bool _showTrailing = false;

  /// Visible children in reading and paint order.
  Iterable<RenderBox> get _visible sync* {
    if (_leading != null) yield _leading!;
    if (_field != null) yield _field!;
    if (_showDictate && _dictate != null) yield _dictate!;
    if (_showTrailing && _trailing != null) yield _trailing!;
  }

  /// Space between the end of the field and the end of the bar.
  double _endWidth(
    Size dictate,
    Size trailing, {
    required bool d,
    required bool t,
  }) {
    if (d && t) {
      return (_gap - _micOverlap) +
          dictate.width +
          (_gap - _micOverlap) +
          trailing.width +
          _padEnd;
    }
    if (d) {
      return (_gap - _micOverlap) + dictate.width + (_padEnd - _micOverlap);
    }
    if (t) return _gap + trailing.width + _padEnd;
    return _padEnd;
  }

  _Plan _plan(BoxConstraints constraints, _Measure measure) {
    final bounded = constraints.hasBoundedWidth;
    final loose = BoxConstraints(
      maxWidth: bounded ? constraints.maxWidth : double.infinity,
    );
    final leading = _leading;
    final dictate = _dictate;
    final trailing = _trailing;
    final leadingSize = leading == null ? Size.zero : measure(leading, loose);
    final dictateSize = dictate == null ? Size.zero : measure(dictate, loose);
    final trailingSize = trailing == null
        ? Size.zero
        : measure(trailing, loose);

    final fieldStart = leading == null
        ? _padStart
        : _padStart -
              _leadingOverlap +
              leadingSize.width +
              (_gap - _leadingOverlap);

    var showDictate = dictate != null;
    var showTrailing = trailing != null;
    double fieldFor({required bool d, required bool t}) {
      if (!bounded) return _minFieldWithTrailing;
      return constraints.maxWidth -
          fieldStart -
          _endWidth(dictateSize, trailingSize, d: d, t: t);
    }

    if (showTrailing &&
        fieldFor(d: showDictate, t: true) < _minFieldWithTrailing) {
      showTrailing = false;
    }
    if (showDictate && fieldFor(d: true, t: showTrailing) < _minField) {
      showDictate = false;
    }
    final fieldWidth = math.max(0.0, fieldFor(d: showDictate, t: showTrailing));
    final field = _field;
    final fieldSize = field == null
        ? Size.zero
        : measure(field, BoxConstraints.tightFor(width: fieldWidth));

    final width = bounded
        ? constraints.maxWidth
        : fieldStart +
              fieldWidth +
              _endWidth(
                dictateSize,
                trailingSize,
                d: showDictate,
                t: showTrailing,
              );
    final height = [
      AvoSizes.accessoryHeight,
      fieldSize.height,
      leadingSize.height,
      if (showDictate) dictateSize.height,
      if (showTrailing) trailingSize.height,
    ].reduce(math.max);

    return _Plan(
      width: width,
      height: height,
      fieldStart: fieldStart,
      fieldSize: fieldSize,
      leadingSize: leadingSize,
      dictateSize: dictateSize,
      trailingSize: trailingSize,
      showDictate: showDictate,
      showTrailing: showTrailing,
    );
  }

  static Size _intrinsicMeasure(RenderBox child, BoxConstraints constraints) {
    final width = constraints.hasTightWidth
        ? constraints.maxWidth
        : math.min(
            child.getMaxIntrinsicWidth(double.infinity),
            constraints.maxWidth,
          );
    return constraints.constrain(
      Size(width, child.getMinIntrinsicHeight(width)),
    );
  }

  @override
  double computeMinIntrinsicWidth(double height) {
    final leading = _leading?.getMinIntrinsicWidth(height) ?? 0;
    return _padStart + leading + _gap + _minField + _padEnd;
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    final plan = _plan(const BoxConstraints(), _intrinsicMeasure);
    return plan.width;
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      _plan(BoxConstraints.tightFor(width: width), _intrinsicMeasure).height;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      computeMinIntrinsicHeight(width);

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) {
    final plan = _plan(constraints, ChildLayoutHelper.dryLayoutChild);
    return constraints.constrain(Size(plan.width, plan.height));
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    final field = _field;
    if (field == null) return null;
    final distance = field.getDistanceToActualBaseline(baseline);
    if (distance == null) return null;
    return distance + (field.parentData! as BoxParentData).offset.dy;
  }

  @override
  void performLayout() {
    final plan = _plan(constraints, ChildLayoutHelper.layoutChild);
    _showDictate = plan.showDictate;
    _showTrailing = plan.showTrailing;
    // Hidden parts still get a layout (zero size) but are neither painted,
    // hit-tested nor visited for semantics.
    if (!_showDictate && _dictate != null) {
      _dictate!.layout(BoxConstraints.tight(Size.zero));
    }
    if (!_showTrailing && _trailing != null) {
      _trailing!.layout(BoxConstraints.tight(Size.zero));
    }

    size = constraints.constrain(Size(plan.width, plan.height));
    final width = size.width;
    final height = size.height;

    final fieldTop = (height - plan.fieldSize.height) / 2;
    // Controls line up with the last text line: centred for one line, at
    // the bottom like Messages once the text wraps.
    final controlCentre =
        fieldTop + plan.fieldSize.height - _textPadV - _lineHeight / 2;

    void place(RenderBox? child, double x, Size childSize, {double? top}) {
      if (child == null) return;
      final y =
          top ??
          (controlCentre - childSize.height / 2).clamp(
            0.0,
            math.max(0.0, height - childSize.height),
          );
      final dx = _textDirection == TextDirection.rtl
          ? width - x - childSize.width
          : x;
      (child.parentData! as BoxParentData).offset = Offset(dx, y);
    }

    place(_leading, _padStart - _leadingOverlap, plan.leadingSize);
    place(_field, plan.fieldStart, plan.fieldSize, top: fieldTop);
    final fieldEnd = plan.fieldStart + plan.fieldSize.width;
    var x = fieldEnd;
    if (_showDictate) {
      x += _gap - _micOverlap;
      place(_dictate, x, plan.dictateSize);
      x += plan.dictateSize.width + (_gap - _micOverlap);
    } else {
      x += _gap;
    }
    if (_showTrailing) place(_trailing, x, plan.trailingSize);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in _visible) {
      context.paintChild(
        child,
        offset + (child.parentData! as BoxParentData).offset,
      );
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in _visible.toList().reversed) {
      final offset = (child.parentData! as BoxParentData).offset;
      final hit = result.addWithPaintOffset(
        offset: offset,
        position: position,
        hitTest: (result, transformed) =>
            child.hitTest(result, position: transformed),
      );
      if (hit) return true;
    }
    return false;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    _visible.forEach(visitor);
  }
}
