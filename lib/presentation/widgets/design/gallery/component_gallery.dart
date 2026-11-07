// Debug-only component gallery (Teil A, D2 "Glas").
//
// The sample texts on this page are German literals on purpose: the page is
// a developer tool that users never see, so it is not translated. Labels the
// components read from the translation table themselves (tabs, "Zurück",
// "Mehr", "Widerrufen") stay translated.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/core/theme/app_theme.dart';
import 'package:shoply/presentation/widgets/design/add_item_accessory.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/app_tab_bar.dart';
import 'package:shoply/presentation/widgets/design/avatar.dart';
import 'package:shoply/presentation/widgets/design/avo_figure.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/avo_menu.dart';
import 'package:shoply/presentation/widgets/design/check_circle.dart';
import 'package:shoply/presentation/widgets/design/confirm_dialog.dart';
import 'package:shoply/presentation/widgets/design/empty_state.dart';
import 'package:shoply/presentation/widgets/design/filter_chip.dart';
import 'package:shoply/presentation/widgets/design/full_screen_editor.dart';
import 'package:shoply/presentation/widgets/design/glass_icon_button.dart';
import 'package:shoply/presentation/widgets/design/glass_surface.dart';
import 'package:shoply/presentation/widgets/design/glass_toolbar.dart';
import 'package:shoply/presentation/widgets/design/hint_row.dart';
import 'package:shoply/presentation/widgets/design/inset_section.dart';
import 'package:shoply/presentation/widgets/design/item_row.dart';
import 'package:shoply/presentation/widgets/design/list_card.dart';
import 'package:shoply/presentation/widgets/design/module_off_alert.dart';
import 'package:shoply/presentation/widgets/design/pro_badge.dart';
import 'package:shoply/presentation/widgets/design/progress.dart';
import 'package:shoply/presentation/widgets/design/quick_add_tile.dart';
import 'package:shoply/presentation/widgets/design/recipe_card.dart';
import 'package:shoply/presentation/widgets/design/rolling_number.dart';
import 'package:shoply/presentation/widgets/design/search_field.dart';
import 'package:shoply/presentation/widgets/design/segmented_control.dart';
import 'package:shoply/presentation/widgets/design/settings_rows.dart';
import 'package:shoply/presentation/widgets/design/skeleton.dart';
import 'package:shoply/presentation/widgets/design/status_row.dart';
import 'package:shoply/presentation/widgets/design/success_moment.dart';
import 'package:shoply/presentation/widgets/design/undo_toast.dart';
import 'package:shoply/presentation/widgets/design/value_stepper.dart';

// ------------------------------------------------------------------ metrics

const double _iconPreview = 26; // D2 tab icon, the largest icon in use
const double _iconCellMin = 88; // gallery: grid cell that fits "chevronRight"
const double _iconCellCaptions = 6.5; // gallery: cell width in caption sizes
const double _plusStroke = 2.6; // D2 button plus (18 pt, stroke 2.6)
const double _textButtonGap = 28; // D2 gap between text buttons
const double _chipRadius = 14; // D2 cover chip (height 28)
const double _chipAvatar = 20; // D2 cover chip avatar
const double _chipGap = 6; // D2 cover chip gap
const double _chipEnd = 10; // D2 cover chip `padding: 0 10 0 4`
const double _chipVertical = 6; // D2 cover chip: (28 - 16) / 2
const double _heroChipRadius = 16; // D2 hero chip (height 32)
const double _heroChipVertical = 7; // D2 hero chip: (32 - 18) / 2
const double _heroChipIcon = 16; // D2 hero chip glyph
const double _pillVertical = 3; // D2 offer pill `padding: 3px 8px`
const double _settingsGlyph = 30; // D2 X-Profil settings tile
const double _settingsGlyphIcon = 18; // D2 X-Profil tile glyph
const double _recipeRowThumb = 56; // D2 X-Wochenplan row thumbnail
const double _figurePreview = 64; // gallery: pose previews
const double _stageFigure = 96; // gallery: figure under the glass
const int _stepperMax = 12; // gallery: keeps "12 St." on one line at AX5
const double _ringSmall = 24; // Konzept 00 §12.14 ring sizes 24/44/120
const double _ringLarge = 120; // Konzept 00 §12.14
const double _chevronDown = 14; // gallery: pull-down chevron after text
const double _presenceOverlap = -2; // dot overlaps the avatar edge
const double _avatarPresence = 24; // D2-Home avatar with a presence dot
const double _avatarMedium = 36; // Konzept 00 §12.29 sizes 20/28/36/64
const double _avatarLarge = 64; // Konzept 00 §12.29
const double _thumbTintAlpha = 0.3; // gallery: tomato-coloured thumbnail
const double _stageHighlightRadius = 0.9; // gallery: warm spot on the stage
const double _stageHighlightAlpha = 0.7; // gallery: warm spot strength
const int _photoDecodeWidth = 480; // gallery: decode width of sample photos
const int _photoHeight = 360; // gallery: painted placeholder photo, 4:3

/// D2 cover chip with an avatar: `padding: 0 10 0 4`, 28 pt high.
const EdgeInsetsGeometry _avatarChipPadding = EdgeInsetsDirectional.fromSTEB(
  AvoSpacing.xs,
  AvoSpacing.xs,
  _chipEnd,
  AvoSpacing.xs,
);

void _noop() {}

/// A placeholder photo: the Avo artwork, decoded small (no network images).
/// Used where an avocado fits the sample (avocado row, avocado pasta).
ImageProvider _avoPhoto(AvoPose pose) =>
    ResizeImage(AssetImage(AvoFigure.assetFor(pose)), width: _photoDecodeWidth);

/// A placeholder photo painted from colour tokens: a diagonal gradient with
/// a warm spot. Keeps the page free of network images and of more Avo
/// figures than one per screen height where possible.
@immutable
class _GradientPhoto extends ImageProvider<_GradientPhoto> {
  const _GradientPhoto({
    required this.from,
    required this.to,
    required this.spot,
  });

  /// One of three looks ([variant] 0, 1, 2) in the current colours.
  factory _GradientPhoto.of(BuildContext context, int variant) {
    final colors = context.colors;
    final warm = colors.red.withValues(alpha: _stageHighlightAlpha);
    return switch (variant % 3) {
      0 => _GradientPhoto(
        from: colors.presence,
        to: colors.tintFill,
        spot: warm,
      ),
      1 => _GradientPhoto(
        from: colors.tintSoft,
        to: colors.tintIcon,
        spot: warm,
      ),
      _ => _GradientPhoto(
        from: colors.tintIcon,
        to: colors.chipSelected,
        spot: colors.presence,
      ),
    };
  }

  final Color from;
  final Color to;
  final Color spot;

  @override
  Future<_GradientPhoto> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_GradientPhoto>(this);

  @override
  ImageStreamCompleter loadImage(
    _GradientPhoto key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(_paint());

  Future<ImageInfo> _paint() async {
    final rect = Rect.fromLTWH(
      0,
      0,
      _photoDecodeWidth.toDouble(),
      _photoHeight.toDouble(),
    );
    final recorder = ui.PictureRecorder();
    Canvas(recorder, rect)
      ..drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [from, to],
          ).createShader(rect),
      )
      ..drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            center: Alignment.bottomLeft,
            radius: _stageHighlightRadius,
            colors: [spot, spot.withValues(alpha: 0)],
          ).createShader(rect),
      );
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(_photoDecodeWidth, _photoHeight);
      return ImageInfo(image: image);
    } finally {
      picture.dispose();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is _GradientPhoto &&
      other.from == from &&
      other.to == to &&
      other.spot == spot;

  @override
  int get hashCode => Object.hash(from, to, spot);
}

// ----------------------------------------------------------------- settings

enum _Appearance { light, dark, system }

enum _TextSize {
  standard(1.0, 'Standard'),
  xxxLarge(1.35, 'xxxL'),
  ax3(2.35, 'AX3'),
  ax5(3.1, 'AX5');

  const _TextSize(this.factor, this.label);

  /// Linear text scale applied to the content.
  final double factor;

  /// Segment label.
  final String label;

  /// The option closest to the Dynamic Type size of [context].
  static _TextSize nearest(BuildContext context) {
    final body = AvoTypography.of(context).sizeOf(AvoTextStyle.body);
    final factor = body / AvoTypography.forFactor(1).sizeOf(AvoTextStyle.body);
    var best = standard;
    for (final size in values) {
      if ((size.factor - factor).abs() < (best.factor - factor).abs()) {
        best = size;
      }
    }
    return best;
  }
}

/// What the three switches at the top select.
@immutable
class _GallerySettings {
  const _GallerySettings({
    required this.appearance,
    required this.textSize,
    required this.contrast,
  });

  final _Appearance appearance;
  final _TextSize textSize;
  final bool contrast;

  Brightness brightness(Brightness platform) => switch (appearance) {
    _Appearance.light => Brightness.light,
    _Appearance.dark => Brightness.dark,
    _Appearance.system => platform,
  };

  @override
  bool operator ==(Object other) =>
      other is _GallerySettings &&
      other.appearance == appearance &&
      other.textSize == textSize &&
      other.contrast == contrast;

  @override
  int get hashCode => Object.hash(appearance, textSize, contrast);
}

/// Lets a section reapply the settings to a route it pushes.
class _SettingsScope extends InheritedWidget {
  const _SettingsScope({required this.settings, required super.child});

  final _GallerySettings settings;

  static _GallerySettings? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_SettingsScope>()?.settings;

  @override
  bool updateShouldNotify(_SettingsScope oldWidget) =>
      oldWidget.settings != settings;
}

/// Applies the settings below it: brightness (Material and Cupertino theme),
/// text scale, Increase Contrast and Reduce Transparency. Builds no render
/// object, so it can wrap a sliver.
class _GalleryOverrides extends StatelessWidget {
  const _GalleryOverrides({required this.settings, required this.child});

  final _GallerySettings settings;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final brightness = settings.brightness(media.platformBrightness);
    final dark = brightness == Brightness.dark;
    return MediaQuery(
      data: media.copyWith(
        textScaler: TextScaler.linear(settings.textSize.factor),
        highContrast: settings.contrast,
        platformBrightness: brightness,
      ),
      // Cupertino first: a Material Theme keeps an inherited Cupertino theme.
      child: CupertinoTheme(
        data: dark ? AppTheme.cupertinoDark : AppTheme.cupertinoLight,
        child: Theme(
          data: AppTheme.of(
            brightness,
          ).copyWith(platform: Theme.of(context).platform),
          // With an override the scope never listens to the native channel.
          // Its dispose still clears the channel handler on iOS (lib/core),
          // which the integrator has to fix; see the Teil A report.
          child: AvoDesignScope(
            reduceTransparencyOverride: settings.contrast,
            child: _SettingsScope(settings: settings, child: child),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ gallery

/// A scrolling debug page that shows every component of the D2 library in
/// its main states, grouped into sections: icons, buttons, glass, controls,
/// rows, states, list and recipe, input, menu button.
///
/// Three switches at the top act on the content below them only (a local
/// `MediaQuery`, `Theme` and `AvoDesignScope`): appearance (light, dark,
/// system), text size (default, xxxL, AX3, AX5) and contrast (Increase
/// Contrast plus Reduce Transparency). They start from the device settings.
///
/// Put it in its own route. With a bounded height it scrolls by itself; in
/// an unbounded parent (a test's scroll view) it lays out every section at
/// once. Debug only: the sample texts are German literals.
class ComponentGallery extends StatefulWidget {
  /// Creates the gallery.
  const ComponentGallery({super.key});

  @override
  State<ComponentGallery> createState() => _ComponentGalleryState();
}

class _ComponentGalleryState extends State<ComponentGallery> {
  _Appearance _appearance = _Appearance.system;
  _TextSize? _textSize;
  bool? _contrast;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _textSize ??= _TextSize.nearest(context);
    _contrast ??= MediaQuery.highContrastOf(context);
  }

  @override
  Widget build(BuildContext context) {
    final settings = _GallerySettings(
      appearance: _appearance,
      textSize: _textSize ?? _TextSize.standard,
      contrast: _contrast ?? false,
    );
    final header = _GalleryHeader(
      settings: settings,
      onAppearance: (value) => setState(() => _appearance = value),
      onTextSize: (value) => setState(() => _textSize = value),
      onContrast: (value) => setState(() => _contrast = value),
    );
    return Material(
      type: MaterialType.transparency,
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (!constraints.hasBoundedHeight) {
            return ColoredBox(
              color: context.colors.background,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  header,
                  _GalleryOverrides(
                    settings: settings,
                    child: const _GalleryBody(),
                  ),
                ],
              ),
            );
          }
          return ColoredBox(
            color: context.colors.background,
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(child: header),
                _GalleryOverrides(
                  settings: settings,
                  child: const _GallerySliverBody(),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The sections, top to bottom.
const List<Widget> _sections = [
  _IconsSection(),
  _ButtonsSection(),
  _GlassSection(),
  _ControlsSection(),
  _RowsSection(),
  _StatesSection(),
  _ListsAndRecipesSection(),
  _InputSection(),
  _MenuSection(),
];

/// All sections in one column (unbounded parent).
class _GalleryBody extends StatelessWidget {
  const _GalleryBody();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: context.colors.background,
      child: Padding(
        padding: EdgeInsets.only(bottom: ShellInsets.bottom(context)),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: _sections,
        ),
      ),
    );
  }
}

/// All sections as a lazy sliver list (the gallery scrolls by itself).
class _GallerySliverBody extends StatelessWidget {
  const _GallerySliverBody();

  @override
  Widget build(BuildContext context) {
    return DecoratedSliver(
      decoration: BoxDecoration(color: context.colors.background),
      sliver: SliverPadding(
        padding: EdgeInsets.only(bottom: ShellInsets.bottom(context)),
        sliver: SliverList.list(children: _sections),
      ),
    );
  }
}

/// Title and the three switches. Uses the real device settings, so it stays
/// usable whatever the content shows.
class _GalleryHeader extends StatelessWidget {
  const _GalleryHeader({
    required this.settings,
    required this.onAppearance,
    required this.onTextSize,
    required this.onContrast,
  });

  final _GallerySettings settings;
  final ValueChanged<_Appearance> onAppearance;
  final ValueChanged<_TextSize> onTextSize;
  final ValueChanged<bool> onContrast;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final canPop = Navigator.maybeOf(context)?.canPop() ?? false;
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AvoSpacing.screen,
          AvoSpacing.s,
          AvoSpacing.screen,
          AvoSpacing.l,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (canPop)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: AppButton.plain(
                  label: context.tr('back'),
                  icon: const _ThemedIcon(AvoIcons.chevronBack),
                  onPressed: () => unawaited(Navigator.of(context).maybePop()),
                ),
              ),
            Semantics(
              header: true,
              child: Text(
                'Komponenten',
                style: context.text(AvoTextStyle.largeTitle),
              ),
            ),
            const SizedBox(height: AvoSpacing.xs),
            Text(
              'D2 „Glas“: jeder Baustein in seinen wichtigsten Zuständen. '
              'Die Schalter wirken nur auf den Inhalt darunter.',
              style: context.text(
                AvoTextStyle.subhead,
                color: colors.secondaryLabel,
              ),
            ),
            const SizedBox(height: AvoSpacing.l),
            _SwitchBlock(
              caption: 'Erscheinungsbild',
              child: AppSegmentedControl<_Appearance>(
                semanticLabel: 'Erscheinungsbild',
                segments: const [
                  SegmentItem(value: _Appearance.light, label: 'Hell'),
                  SegmentItem(value: _Appearance.dark, label: 'Dunkel'),
                  SegmentItem(value: _Appearance.system, label: 'System'),
                ],
                selected: settings.appearance,
                onChanged: onAppearance,
              ),
            ),
            const SizedBox(height: AvoSpacing.m),
            _SwitchBlock(
              caption: 'Textgröße',
              child: AppSegmentedControl<_TextSize>(
                semanticLabel: 'Textgröße',
                segments: [
                  for (final size in _TextSize.values)
                    SegmentItem(value: size, label: size.label),
                ],
                selected: settings.textSize,
                onChanged: onTextSize,
              ),
            ),
            const SizedBox(height: AvoSpacing.m),
            _SwitchBlock(
              caption: 'Kontrast erhöhen',
              child: AppSegmentedControl<bool>(
                semanticLabel: 'Kontrast erhöhen',
                segments: const [
                  SegmentItem(value: false, label: 'Aus'),
                  SegmentItem(value: true, label: 'An'),
                ],
                selected: settings.contrast,
                onChanged: onContrast,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SwitchBlock extends StatelessWidget {
  const _SwitchBlock({required this.caption, required this.child});

  final String caption;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // The control carries the same text as its group label.
        ExcludeSemantics(
          child: Text(
            caption,
            style: context.text(
              AvoTextStyle.footnote,
              color: context.colors.secondaryLabel,
            ),
          ),
        ),
        const SizedBox(height: AvoSpacing.xs),
        child,
      ],
    );
  }
}

// ------------------------------------------------------------ page helpers

/// Big title of a group of sections ("Zeilen").
class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AvoSpacing.screen,
        AvoSpacing.xxxl,
        AvoSpacing.screen,
        0,
      ),
      child: Semantics(
        header: true,
        child: Text(text, style: context.text(AvoTextStyle.title2)),
      ),
    );
  }
}

/// One example inside an inset group: a small caption and the component.
class _Demo extends StatelessWidget {
  const _Demo({required this.label, required this.child, this.bleed = false});

  final String label;
  final Widget child;

  /// The child brings its own side margins (chip row).
  final bool bleed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AvoSpacing.m, bottom: AvoSpacing.l),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.l),
            child: Text(
              label,
              style: context.text(
                AvoTextStyle.footnote,
                color: context.colors.secondaryLabel,
              ),
            ),
          ),
          const SizedBox(height: AvoSpacing.s),
          if (bleed)
            child
          else
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.l),
              child: child,
            ),
        ],
      ),
    );
  }
}

/// A section on the screen background, for components that bring their own
/// surface (cards, hints) or none (status rows).
class _PlainGroup extends StatelessWidget {
  const _PlainGroup({
    required this.title,
    required this.children,
    this.bleed = false,
  });

  final String title;
  final List<Widget> children;

  /// The children bring their own side margins.
  final bool bleed;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SectionCaps(title, padding: SectionCaps.plainPadding),
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: AvoSpacing.m),
          if (bleed)
            children[i]
          else
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AvoSpacing.screen,
              ),
              child: children[i],
            ),
        ],
      ],
    );
  }
}

/// A component with a small caption under it ("erledigt").
class _Captioned extends StatelessWidget {
  const _Captioned({required this.caption, required this.child});

  final String caption;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        child,
        const SizedBox(height: AvoSpacing.xs),
        Text(
          caption,
          textAlign: TextAlign.center,
          style: context.text(
            AvoTextStyle.caption1,
            color: context.colors.secondaryLabel,
          ),
        ),
      ],
    );
  }
}

/// A row of plain text buttons under the examples of a group.
class _ActionRow extends StatelessWidget {
  const _ActionRow({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AvoSpacing.l,
        vertical: AvoSpacing.xs,
      ),
      child: Wrap(spacing: AvoSpacing.l, children: children),
    );
  }
}

/// A colourful backdrop standing in for a photo, so glass can be judged.
class _ColorStage extends StatelessWidget {
  const _ColorStage({
    required this.child,
    this.figure = false,
    this.fade = false,
  });

  final Widget child;

  /// Puts Avo at the bottom end of the stage, half under the tab bar glass.
  final bool figure;

  /// Adds the D2 scroll edge fade at the top.
  final bool fade;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: [colors.presence, colors.tintFill],
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: AlignmentDirectional.bottomStart,
                radius: _stageHighlightRadius,
                colors: [
                  colors.red.withValues(alpha: _stageHighlightAlpha),
                  colors.red.withValues(alpha: 0),
                ],
              ),
            ),
          ),
        ),
        if (figure)
          const PositionedDirectional(
            bottom: AvoSpacing.xxl,
            end: AvoSpacing.xxxl,
            child: AvoFigure(pose: AvoPose.waving, size: _stageFigure),
          ),
        if (fade)
          const Positioned(top: 0, left: 0, right: 0, child: ScrollEdgeFade()),
        child,
      ],
    );
  }
}

/// An [AvoIcon] that takes size and colour from the surrounding [IconTheme]
/// (set by `AppButton`, `GlassIconButton`, `EmptyState` and menu rows).
class _ThemedIcon extends StatelessWidget {
  const _ThemedIcon(this.icon, {this.strokeWidth});

  final AvoIconData icon;
  final double? strokeWidth;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    return AvoIcon(
      icon,
      size: theme.size ?? AvoSizes.hitTarget / 2,
      color: theme.color,
      strokeWidth: strokeWidth,
    );
  }
}

/// A coloured article picture.
class _Thumb extends StatelessWidget {
  const _Thumb({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) =>
      ItemThumb(placeholder: ColoredBox(color: color));
}

/// D2 offer pill ("0,99 € · Lidl"), standing in for Teil B's.
class _OfferPill extends StatelessWidget {
  const _OfferPill(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: colors.tintSoft,
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AvoSpacing.s,
          vertical: _pillVertical,
        ),
        child: Text(
          text,
          style: context.text(
            AvoTextStyle.caption2,
            color: colors.tint,
            weight: FontWeight.w600,
            tabular: true,
          ),
        ),
      ),
    );
  }
}

/// D2 cover chip "mit Lena".
class _SharedChip extends StatelessWidget {
  const _SharedChip({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return ContentGlass(
      radius: _chipRadius,
      padding: _avatarChipPadding,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Avatar(name: name, size: _chipAvatar),
          const SizedBox(width: _chipGap),
          Flexible(
            child: Text(
              'mit $name',
              style: context.text(
                AvoTextStyle.caption1,
                weight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Glass chip "Lena kauft gerade ein" with the presence dot.
class _ShoppingNowChip extends StatelessWidget {
  const _ShoppingNowChip({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return ContentGlass(
      radius: _chipRadius,
      padding: const EdgeInsets.symmetric(
        horizontal: _chipEnd,
        vertical: _chipVertical,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PresenceDot(ringColor: context.colors.surface),
          const SizedBox(width: _chipGap),
          Flexible(
            child: Text(
              '$name kauft gerade ein',
              style: context.text(
                AvoTextStyle.caption1,
                weight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// D2 hero chip "4 von 6 Zutaten da".
class _HeroChip extends StatelessWidget {
  const _HeroChip();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ContentGlass(
      radius: _heroChipRadius,
      padding: const EdgeInsetsDirectional.fromSTEB(
        AvoSpacing.s,
        _heroChipVertical,
        AvoSpacing.m,
        _heroChipVertical,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AvoIcon(AvoIcons.check, size: _heroChipIcon, color: colors.tint),
          const SizedBox(width: _chipGap),
          Flexible(
            child: Text(
              '4 von 6 Zutaten da',
              style: context.text(
                AvoTextStyle.footnote,
                weight: FontWeight.w600,
                tabular: true,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Leading tile of a list row: a soft green square with a glyph.
class _ListGlyph extends StatelessWidget {
  const _ListGlyph(this.icon);

  final AvoIconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.tintSoft,
        borderRadius: BorderRadius.circular(AvoRadii.imageSmall),
      ),
      child: SizedBox.square(
        dimension: AvoSizes.thumbSmall,
        child: Center(child: AvoIcon(icon, color: colors.tint)),
      ),
    );
  }
}

/// Leading tile of a settings row (D2 X-Profil): 30 pt, white glyph on green.
class _SettingsGlyph extends StatelessWidget {
  const _SettingsGlyph(this.icon);

  final AvoIconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.tintFill,
        borderRadius: BorderRadius.circular(AvoSpacing.s),
      ),
      child: SizedBox.square(
        dimension: _settingsGlyph,
        child: Center(
          child: AvoIcon(icon, size: _settingsGlyphIcon, color: colors.onTint),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------- icons

class _IconsSection extends StatelessWidget {
  const _IconsSection();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const _GroupTitle('Icons'),
        InsetSection(
          header: 'Alle Symbole, gefüllte Variante grün',
          headerTrailing: Text('${AvoIcons.all.length}'),
          children: const [
            Padding(padding: EdgeInsets.all(AvoSpacing.l), child: _IconGrid()),
          ],
        ),
      ],
    );
  }
}

/// Every icon of [AvoIcons.all] with its name, in as many columns as fit.
class _IconGrid extends StatelessWidget {
  const _IconGrid();

  @override
  Widget build(BuildContext context) {
    final caption = context.typography.sizeOf(AvoTextStyle.caption1);
    final minCell = math.max(_iconCellMin, caption * _iconCellCaptions);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = math.max(
          1,
          ((width + AvoSpacing.s) / (minCell + AvoSpacing.s)).floor(),
        );
        final cell = ((width - AvoSpacing.s * (columns - 1)) / columns)
            .floorToDouble();
        return Wrap(
          spacing: AvoSpacing.s,
          runSpacing: AvoSpacing.m,
          children: [
            for (final entry in AvoIcons.all.entries)
              SizedBox(
                width: cell,
                child: _IconTile(name: entry.key, icon: entry.value),
              ),
          ],
        );
      },
    );
  }
}

class _IconTile extends StatelessWidget {
  const _IconTile({required this.name, required this.icon});

  final String name;
  final AvoIconData icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AvoIcon(icon, size: _iconPreview),
            if (icon.hasFilledVariant) ...[
              const SizedBox(width: AvoSpacing.xs),
              AvoIcon(
                icon,
                size: _iconPreview,
                filled: true,
                color: colors.tintIcon,
              ),
            ],
          ],
        ),
        const SizedBox(height: AvoSpacing.xs),
        Text(
          name,
          textAlign: TextAlign.center,
          style: context.text(
            AvoTextStyle.caption1,
            color: colors.secondaryLabel,
          ),
        ),
      ],
    );
  }
}

// ----------------------------------------------------------------- buttons

class _ButtonsSection extends StatefulWidget {
  const _ButtonsSection();

  @override
  State<_ButtonsSection> createState() => _ButtonsSectionState();
}

class _ButtonsSectionState extends State<_ButtonsSection> {
  bool _working = true;

  @override
  Widget build(BuildContext context) {
    const plus = _ThemedIcon(AvoIcons.plus, strokeWidth: _plusStroke);
    const share = _ThemedIcon(AvoIcons.share);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const _GroupTitle('Buttons'),
        InsetSection(
          header: 'Varianten und Zustände',
          children: [
            const _Demo(
              label: 'Primär und sekundär (gedrückt: halten)',
              child: Wrap(
                spacing: AvoSpacing.s,
                runSpacing: AvoSpacing.s,
                children: [
                  AppButton.primary(
                    label: 'Zutaten auf die Liste',
                    icon: plus,
                    onPressed: _noop,
                  ),
                  AppButton.secondary(
                    label: 'Teilen',
                    icon: share,
                    onPressed: _noop,
                  ),
                ],
              ),
            ),
            const _Demo(
              label: 'Groß, volle Breite',
              child: AppButton.primary(
                label: 'Einkauf abschließen',
                size: AppButtonSize.large,
                expand: true,
                onPressed: _noop,
              ),
            ),
            const _Demo(
              label: 'Text-Knöpfe',
              child: Wrap(
                spacing: _textButtonGap,
                children: [
                  AppButton.plain(label: 'Alle anzeigen', onPressed: _noop),
                  AppButton.destructive(
                    label: 'Liste löschen',
                    onPressed: _noop,
                  ),
                ],
              ),
            ),
            const _Demo(
              label: 'Deaktiviert',
              child: Wrap(
                spacing: AvoSpacing.s,
                runSpacing: AvoSpacing.s,
                children: [
                  AppButton.primary(label: 'Speichern'),
                  AppButton.secondary(label: 'Teilen', icon: share),
                  AppButton.plain(label: 'Alle anzeigen'),
                  AppButton.destructive(label: 'Liste löschen'),
                ],
              ),
            ),
            _Demo(
              label: 'Arbeitet',
              child: Wrap(
                spacing: AvoSpacing.s,
                runSpacing: AvoSpacing.s,
                children: [
                  AppButton.primary(
                    label: 'Speichern',
                    working: _working,
                    workingLabel: 'Wird gespeichert',
                    onPressed: _noop,
                  ),
                  AppButton.secondary(
                    label: 'Teilen',
                    icon: share,
                    working: _working,
                    workingLabel: 'Wird geteilt',
                    onPressed: _noop,
                  ),
                ],
              ),
            ),
            ToggleRow(
              title: 'Arbeitet-Zustand',
              subtitle: 'Ein Indikator ersetzt das Symbol, die Breite bleibt.',
              value: _working,
              onChanged: (value) => setState(() => _working = value),
            ),
          ],
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------- glass

class _GlassSection extends StatefulWidget {
  const _GlassSection();

  @override
  State<_GlassSection> createState() => _GlassSectionState();
}

class _GlassSectionState extends State<_GlassSection> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tabs = [
      AppTabItem(icon: AvoIcons.home, label: context.tr('common_tab_home')),
      AppTabItem(icon: AvoIcons.cart, label: context.tr('common_tab_lists')),
      AppTabItem(icon: AvoIcons.sparkle, label: context.tr('common_tab_avo')),
      AppTabItem(
        icon: AvoIcons.forkKnife,
        label: context.tr('common_tab_recipes'),
      ),
      AppTabItem(
        icon: AvoIcons.person,
        label: context.tr('common_tab_profile'),
      ),
    ];
    final onTint = context.text(
      AvoTextStyle.subhead,
      color: colors.onTint,
      weight: FontWeight.w600,
    );
    final onGlass = context.text(AvoTextStyle.subhead, weight: FontWeight.w600);
    const shapePadding = EdgeInsets.symmetric(
      horizontal: AvoSpacing.l,
      vertical: AvoSpacing.m,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const _GroupTitle('Glas'),
        InsetSection(
          header: 'Schwebende Ebene auf Farbe',
          footer:
              'Auf dem iPhone natives Liquid Glass, sonst die Ersatzfläche.',
          children: [
            _ColorStage(
              figure: true,
              fade: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AvoSpacing.l),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GlassToolbar(
                      leading: GlassIconButton(
                        icon: const _ThemedIcon(AvoIcons.chevronBack),
                        semanticLabel: context.tr('back'),
                        onPressed: _noop,
                      ),
                      title: 'Wocheneinkauf',
                      trailing: [
                        GlassButtonGroup(
                          items: [
                            const GlassGroupItem(
                              icon: _ThemedIcon(AvoIcons.share),
                              semanticLabel: 'Teilen',
                              onPressed: _noop,
                            ),
                            GlassGroupItem(
                              icon: const _ThemedIcon(AvoIcons.more),
                              semanticLabel: context.tr('common_more'),
                              onPressed: _noop,
                            ),
                          ],
                        ),
                        const GlassIconButton(
                          icon: _ThemedIcon(AvoIcons.plus),
                          semanticLabel: 'Neue Liste',
                          tinted: true,
                          onPressed: _noop,
                        ),
                      ],
                    ),
                    const SizedBox(height: AvoSpacing.l),
                    const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: AvoSpacing.screen,
                      ),
                      child: Wrap(
                        spacing: AvoSpacing.s,
                        runSpacing: AvoSpacing.s,
                        children: [
                          AppButton.primary(
                            label: 'Zutaten auf die Liste',
                            icon: _ThemedIcon(
                              AvoIcons.plus,
                              strokeWidth: _plusStroke,
                            ),
                            floating: true,
                            onPressed: _noop,
                          ),
                          AppButton.secondary(
                            label: 'Teilen',
                            icon: _ThemedIcon(AvoIcons.share),
                            floating: true,
                            onPressed: _noop,
                          ),
                          GlassIconButton(
                            icon: _ThemedIcon(AvoIcons.heart),
                            semanticLabel: 'Merken',
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AvoSpacing.l),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AvoSpacing.screen,
                      ),
                      child: Wrap(
                        spacing: AvoSpacing.s,
                        runSpacing: AvoSpacing.s,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          GlassSurface(
                            padding: shapePadding,
                            child: Text('Kapsel', style: onGlass),
                          ),
                          const GlassSurface(
                            shape: GlassShape.circle,
                            child: SizedBox.square(
                              dimension: AvoSizes.toolbarButton,
                              child: Center(child: AvoIcon(AvoIcons.bookmark)),
                            ),
                          ),
                          GlassSurface(
                            shape: GlassShape.rounded,
                            padding: shapePadding,
                            child: Text('Abgerundet', style: onGlass),
                          ),
                          GlassSurface(
                            tinted: true,
                            padding: shapePadding,
                            child: Text('Getönt', style: onTint),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AvoSpacing.l),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AvoSpacing.screen,
                      ),
                      child: AppTabBar(
                        items: tabs,
                        selectedIndex: _tab,
                        onSelect: (index) => setState(() => _tab = index),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        InsetSection(
          header: 'Pseudo-Glas im Inhalt',
          footer:
              'Ohne Blur und ohne Platform View: Chips und Panels auf Fotos.',
          children: [
            _ColorStage(
              child: Padding(
                padding: const EdgeInsets.all(AvoSpacing.l),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Wrap(
                      spacing: AvoSpacing.s,
                      runSpacing: AvoSpacing.s,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const _SharedChip(name: 'Lena'),
                        const _ShoppingNowChip(name: 'Lena'),
                        ContentGlass(
                          tinted: true,
                          radius: AvoRadii.capsule(AvoSizes.hitTarget),
                          padding: shapePadding,
                          child: Text('Hauptaktion', style: onTint),
                        ),
                        const GlassIconButton(
                          icon: _ThemedIcon(AvoIcons.heart),
                          semanticLabel: 'Merken',
                          floating: false,
                          onPressed: _noop,
                        ),
                      ],
                    ),
                    const SizedBox(height: AvoSpacing.m),
                    GlassInfoPanel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Shakshuka mit Feta',
                            style: context.text(AvoTextStyle.title2),
                          ),
                          const SizedBox(height: AvoSpacing.xxs),
                          Text(
                            '25 Min · ★ 4,8 (126) · vegetarisch',
                            style: context.text(
                              AvoTextStyle.footnote,
                              color: colors.tertiaryLabel,
                              tabular: true,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- controls

class _ControlsSection extends StatefulWidget {
  const _ControlsSection();

  @override
  State<_ControlsSection> createState() => _ControlsSectionState();
}

class _ControlsSectionState extends State<_ControlsSection> {
  static const _chipLabels = [
    'Für dich',
    'Schnell',
    'Vegetarisch',
    'Laktosefrei',
    'Unter 2,50 €',
  ];

  bool _oat = false;
  bool _eggs = true;
  bool _bananas = false;
  bool _byOther = false;
  bool _large = false;
  int _quantity = 2;
  int _servings = 4;
  int _sort = 0;
  int _meal = 1;
  int _view = 0;
  final Set<String> _chips = {'Für dich'};
  int _step = 6;

  double get _progress => _step / 9;
  int get _kcal => 1240 + _step * 135;
  double get _price => 12.55 + _step * 1.25;

  void _changeStep(int delta) =>
      setState(() => _step = (_step + delta).clamp(0, 11));

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final percent = (_progress * 100).round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const _GroupTitle('Bedienelemente'),
        InsetSection(
          header: 'Abhak-Kreis',
          children: [
            _Demo(
              label:
                  'Offen, erledigt, von Lena, ausstehend, Fehler, '
                  'deaktiviert, Einkaufsmodus',
              child: Wrap(
                spacing: AvoSpacing.s,
                runSpacing: AvoSpacing.s,
                children: [
                  _Captioned(
                    caption: 'offen',
                    child: CheckCircle(
                      checked: _oat,
                      itemName: 'Hafermilch',
                      onChanged: (value) => setState(() => _oat = value),
                    ),
                  ),
                  _Captioned(
                    caption: 'erledigt',
                    child: CheckCircle(
                      checked: _eggs,
                      itemName: 'Eier',
                      onChanged: (value) => setState(() => _eggs = value),
                    ),
                  ),
                  _Captioned(
                    caption: 'von Lena',
                    child: CheckCircle(
                      checked: _bananas || _byOther,
                      itemName: 'Bananen',
                      state: _byOther ? CheckState.doneByOther : null,
                      byName: 'Lena',
                      statusLabel: _byOther ? 'von Lena' : null,
                      onChanged: (value) => setState(() {
                        _bananas = value;
                        _byOther = false;
                      }),
                    ),
                  ),
                  _Captioned(
                    caption: 'ausstehend',
                    child: CheckCircle(
                      checked: false,
                      itemName: 'Vollkornbrot',
                      state: CheckState.pending,
                      onChanged: (_) {},
                    ),
                  ),
                  _Captioned(
                    caption: 'Fehler',
                    child: CheckCircle(
                      checked: false,
                      itemName: 'Butter',
                      state: CheckState.failed,
                      onChanged: (_) {},
                    ),
                  ),
                  const _Captioned(
                    caption: 'deaktiviert',
                    child: CheckCircle(checked: false, itemName: 'Mehl'),
                  ),
                  _Captioned(
                    caption: 'groß',
                    child: CheckCircle(
                      checked: _large,
                      itemName: 'Laktosefreie Bio-Vollmilch',
                      size: CheckCircleSize.large,
                      onChanged: (value) => setState(() => _large = value),
                    ),
                  ),
                ],
              ),
            ),
            _ActionRow(
              children: [
                AppButton.plain(
                  label: _byOther ? 'Lena öffnet wieder' : 'Lena hakt ab',
                  onPressed: () => setState(() {
                    _byOther = !_byOther;
                    _bananas = false;
                  }),
                ),
              ],
            ),
          ],
        ),
        InsetSection(
          header: 'Stepper und Segmente',
          children: [
            _Demo(
              label: 'Menge mit Einheit (0 bis 12) und kompakt (1 bis 12)',
              child: Wrap(
                spacing: AvoSpacing.m,
                runSpacing: AvoSpacing.m,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ValueStepper(
                    value: _quantity,
                    max: _stepperMax,
                    unit: 'St.',
                    semanticLabel: 'Menge',
                    onChanged: (value) => setState(() => _quantity = value),
                  ),
                  ValueStepper(
                    value: _servings,
                    min: 1,
                    max: 12,
                    compact: true,
                    semanticLabel: 'Portionen',
                    onChanged: (value) => setState(() => _servings = value),
                  ),
                ],
              ),
            ),
            _Demo(
              label: 'Zwei, vier (wird zum Menü, wenn es nicht passt), kompakt',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppSegmentedControl<int>(
                    semanticLabel: 'Sortieren nach',
                    segments: const [
                      SegmentItem(value: 0, label: 'Kategorie'),
                      SegmentItem(value: 1, label: 'Laden'),
                    ],
                    selected: _sort,
                    onChanged: (value) => setState(() => _sort = value),
                  ),
                  const SizedBox(height: AvoSpacing.m),
                  AppSegmentedControl<int>(
                    semanticLabel: 'Mahlzeit',
                    segments: const [
                      SegmentItem(value: 0, label: 'Frühstück'),
                      SegmentItem(value: 1, label: 'Mittagessen'),
                      SegmentItem(value: 2, label: 'Abendessen'),
                      SegmentItem(value: 3, label: 'Snack'),
                    ],
                    selected: _meal,
                    onChanged: (value) => setState(() => _meal = value),
                  ),
                  const SizedBox(height: AvoSpacing.m),
                  AppSegmentedControl<int>(
                    semanticLabel: 'Ansicht',
                    compact: true,
                    segments: const [
                      SegmentItem(value: 0, label: 'Liste'),
                      SegmentItem(value: 1, label: 'Raster'),
                    ],
                    selected: _view,
                    onChanged: (value) => setState(() => _view = value),
                  ),
                ],
              ),
            ),
          ],
        ),
        InsetSection(
          header: 'Filter-Chips',
          children: [
            _Demo(
              label: 'Gewählt, inaktiv, deaktiviert',
              bleed: true,
              child: ChipRow(
                chips: [
                  for (final label in _chipLabels)
                    AppFilterChip(
                      label: label,
                      selected: _chips.contains(label),
                      onSelected: (selected) => setState(() {
                        if (selected) {
                          _chips.add(label);
                        } else {
                          _chips.remove(label);
                        }
                      }),
                    ),
                  const AppFilterChip(label: 'Saisonal', selected: false),
                ],
              ),
            ),
          ],
        ),
        InsetSection(
          header: 'Fortschritt und Zahlen',
          children: [
            _Demo(
              label: 'Linie, Ringe 24, 44 und 120, über 100 %',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  ProgressLine(
                    value: _progress,
                    semanticLabel: 'Fortschritt Wocheneinkauf',
                  ),
                  const SizedBox(height: AvoSpacing.l),
                  Wrap(
                    spacing: AvoSpacing.l,
                    runSpacing: AvoSpacing.m,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ProgressRing(
                        value: _progress,
                        size: _ringSmall,
                        semanticLabel: 'Tagesziel',
                      ),
                      ProgressRing(
                        value: _progress,
                        over: _progress > 1,
                        semanticLabel: 'Tagesziel',
                      ),
                      ProgressRing(
                        value: _progress,
                        size: _ringLarge,
                        over: _progress > 1,
                        semanticLabel: 'Kalorien',
                        semanticValue: '$_kcal kcal, $percent %',
                        center: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            RollingNumber(
                              value: _kcal,
                              locale: 'de',
                              style: context.text(AvoTextStyle.title2),
                            ),
                            Text(
                              'kcal',
                              style: context.text(
                                AvoTextStyle.footnote,
                                color: colors.secondaryLabel,
                              ),
                            ),
                          ],
                        ),
                      ),
                      ProgressRing(
                        value: 1.2,
                        over: true,
                        semanticLabel: 'Kalorien',
                        semanticValue: '120 kcal drüber',
                      ),
                    ],
                  ),
                ],
              ),
            ),
            _Demo(
              label: 'Rollende Zahl: nur geänderte Ziffern rollen',
              child: Wrap(
                spacing: AvoSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  RollingNumber(
                    value: _price,
                    fractionDigits: 2,
                    locale: 'de',
                    style: context.text(AvoTextStyle.title1),
                  ),
                  Text('€', style: context.text(AvoTextStyle.title1)),
                ],
              ),
            ),
            _ActionRow(
              children: [
                AppButton.plain(
                  label: 'Weniger',
                  onPressed: _step > 0 ? () => _changeStep(-1) : null,
                ),
                AppButton.plain(
                  label: 'Mehr',
                  onPressed: _step < 11 ? () => _changeStep(1) : null,
                ),
              ],
            ),
          ],
        ),
        InsetSection(
          header: 'Gedrückt-Zustand',
          children: [
            _Demo(
              label: 'PressableScale: 0,97 beim Herunterdrücken',
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Semantics(
                  container: true,
                  button: true,
                  label: 'Drücken und halten',
                  onTap: _noop,
                  excludeSemantics: true,
                  child: PressableScale(
                    onPressed: _noop,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.tintSoft,
                        borderRadius: BorderRadius.circular(AvoRadii.card),
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: AvoSizes.hitTarget,
                          minWidth: AvoSizes.hitTarget,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AvoSpacing.l,
                            vertical: AvoSpacing.m,
                          ),
                          child: Text(
                            'Drücken und halten',
                            style: context.text(
                              AvoTextStyle.body,
                              color: colors.tint,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// -------------------------------------------------------------------- rows

class _RowsSection extends StatefulWidget {
  const _RowsSection();

  @override
  State<_RowsSection> createState() => _RowsSectionState();
}

class _RowsSectionState extends State<_RowsSection> {
  bool _oat = false;
  bool _avocados = false;
  bool _eggs = true;
  bool _milk = false;
  bool _bread = false;
  bool _breadFailed = true;
  bool _bananas = false;
  bool _byOther = false;
  bool _tomatoes = false;
  bool _shoppingMilk = true;
  bool _offers = true;
  bool _hint = true;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    const settingsIndent = AvoSpacing.l + _settingsGlyph + AvoSpacing.m;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const _GroupTitle('Zeilen'),
        InsetSection(
          header: 'Artikelzeilen',
          separatorIndent: ItemRow.separatorIndent(context),
          children: [
            ItemRow(
              name: 'Hafermilch',
              meta: '2 L',
              checked: _oat,
              onCheckedChanged: (value) => setState(() => _oat = value),
              onTap: _noop,
              thumbnail: _Thumb(color: colors.tintSoft),
            ),
            ItemRow(
              name: 'Avocados',
              meta: '3 St.',
              checked: _avocados,
              onCheckedChanged: (value) => setState(() => _avocados = value),
              onTap: _noop,
              thumbnail: ItemThumb(image: _avoPhoto(AvoPose.excited)),
              trailing: const _OfferPill('0,99 € · Lidl'),
              semanticExtra: 'im Angebot 0,99 € bei Lidl',
            ),
            ItemRow(
              name: 'Eier',
              meta: '10 St.',
              checked: _eggs,
              onCheckedChanged: (value) => setState(() => _eggs = value),
              onTap: _noop,
              thumbnail: _Thumb(color: colors.fillStrong),
            ),
            ItemRow(
              name: 'Laktosefreie Bio-Vollmilch',
              meta: '1,5 l',
              checked: _milk,
              state: ItemRowState.pending,
              semanticExtra: 'wird gesendet',
              onCheckedChanged: (value) => setState(() => _milk = value),
              onTap: _noop,
              thumbnail: _Thumb(color: colors.presence),
            ),
            ItemRow(
              name: 'Vollkornbrot',
              meta: '1 St.',
              checked: _bread,
              state: _breadFailed ? ItemRowState.failed : ItemRowState.normal,
              onCheckedChanged: (value) => setState(() => _bread = value),
              onTap: () => setState(() => _breadFailed = false),
              thumbnail: _Thumb(color: colors.fill),
            ),
            ItemRow(
              name: 'Bananen',
              meta: _byOther ? '6 St. · von Lena' : '6 St.',
              checked: _bananas,
              state: _byOther
                  ? ItemRowState.changedByOther
                  : ItemRowState.normal,
              byName: 'Lena',
              onCheckedChanged: (value) => setState(() {
                _bananas = value;
                _byOther = false;
              }),
              onTap: _noop,
              thumbnail: _Thumb(color: colors.tintSoft),
            ),
            _ActionRow(
              children: [
                AppButton.plain(
                  label: 'Lena hakt Bananen ab',
                  onPressed: () => setState(() {
                    _bananas = true;
                    _byOther = true;
                  }),
                ),
                AppButton.plain(
                  label: 'Fehler zeigen',
                  onPressed: _breadFailed
                      ? null
                      : () => setState(() => _breadFailed = true),
                ),
              ],
            ),
          ],
        ),
        InsetSection(
          header: 'Einkaufsmodus',
          plain: true,
          separatorIndent: ItemRow.separatorIndent(context, shoppingMode: true),
          children: [
            ItemRow(
              name: 'Cherrytomaten',
              meta: '250 g',
              checked: _tomatoes,
              shoppingMode: true,
              onCheckedChanged: (value) => setState(() => _tomatoes = value),
              thumbnail: _Thumb(
                color: colors.red.withValues(alpha: _thumbTintAlpha),
              ),
            ),
            ItemRow(
              name: 'Laktosefreie Bio-Vollmilch',
              meta: '2 × 1 l',
              checked: _shoppingMilk,
              shoppingMode: true,
              onCheckedChanged: (value) =>
                  setState(() => _shoppingMilk = value),
              thumbnail: _Thumb(color: colors.fillStrong),
            ),
          ],
        ),
        InsetSection(
          header: 'Einstellungszeilen',
          separatorIndent: settingsIndent,
          children: [
            const NavRow(
              title: 'Preise & Angebote',
              value: 'Lidl, REWE',
              leading: _SettingsGlyph(AvoIcons.tag),
              onTap: _noop,
            ),
            const NavRow(
              title: 'Wochenplan',
              subtitle: '14 Tage gratis testen',
              leading: _SettingsGlyph(AvoIcons.calendar),
              pro: true,
              onTap: _noop,
            ),
            const NavRow(
              title: 'Kosten teilen',
              subtitle: 'Braucht eine Verbindung',
              leading: _SettingsGlyph(AvoIcons.people),
            ),
            ToggleRow(
              title: 'Angebote anzeigen',
              subtitle: 'Preise aus deiner Region',
              value: _offers,
              leading: const _SettingsGlyph(AvoIcons.tag),
              onChanged: (value) => setState(() => _offers = value),
            ),
            ToggleRow(
              title: 'Gesperrt',
              value: true,
              enabled: false,
              leading: const _SettingsGlyph(AvoIcons.clock),
              onChanged: (_) {},
            ),
            const ValueRow(title: 'Gespart diese Woche', value: '18,60 €'),
          ],
        ),
        const SizedBox(height: AvoSpacing.section),
        const InsetSection(
          children: [DestructiveRow(title: 'Abmelden', onTap: _noop)],
        ),
        _PlainGroup(
          title: 'Hinweiszeilen',
          children: [
            if (_hint)
              HintRow(
                text:
                    '4 von 11 Artikeln diese Woche bei Lidl im Angebot, '
                    'ca. 3,20 € gespart.',
                leading: const _SettingsGlyph(AvoIcons.tag),
                actionLabel: 'Angebote ansehen',
                onTap: _noop,
                onDismiss: () => setState(() => _hint = false),
              )
            else
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: AppButton.plain(
                  label: 'Hinweis wieder zeigen',
                  onPressed: () => setState(() => _hint = true),
                ),
              ),
            const HintRow(
              text:
                  'Tipp: Schreib „2 Laktosefreie Bio-Vollmilch“, dann '
                  'steht die Menge gleich in der Zeile.',
            ),
          ],
        ),
        _PlainGroup(
          title: 'Statuszeilen',
          bleed: true,
          children: const [
            StatusRow(
              kind: StatusKind.offline,
              text:
                  'Offline. Änderungen werden gespeichert, sobald du wieder '
                  'online bist.',
            ),
            StatusRow(
              kind: StatusKind.pending,
              text: 'Offline. 3 Änderungen warten.',
            ),
            StatusRow(
              kind: StatusKind.sending,
              text: '3 Änderungen werden gesendet.',
            ),
            StatusRow(
              kind: StatusKind.failed,
              text: '1 Änderung konnte nicht gespeichert werden.',
              actionLabel: 'Erneut versuchen',
              onAction: _noop,
            ),
            StatusRow(
              kind: StatusKind.sectionError,
              text: 'Das lässt sich gerade nicht laden.',
              actionLabel: 'Erneut versuchen',
              onAction: _noop,
            ),
            StatusRow(
              kind: StatusKind.permission,
              text: 'Mitteilungen sind ausgeschaltet.',
              actionLabel: 'Einstellungen',
              onAction: _noop,
            ),
          ],
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ states

class _StatesSection extends StatefulWidget {
  const _StatesSection();

  @override
  State<_StatesSection> createState() => _StatesSectionState();
}

class _StatesSectionState extends State<_StatesSection> {
  String? _confirmResult;
  String? _moduleResult;

  Future<void> _confirm() async {
    final confirmed = await showAvoConfirm(
      context,
      title: 'Liste löschen?',
      message: '„Wocheneinkauf“ und alle 12 Artikel werden für alle gelöscht.',
      confirmLabel: 'Löschen',
    );
    if (!mounted) return;
    setState(() => _confirmResult = confirmed ? 'Bestätigt' : 'Abgebrochen');
  }

  Future<void> _moduleOff() async {
    final enabled = await showModuleOffAlert(
      context,
      moduleName: 'Wochenplan',
      onEnable: () async {},
    );
    if (!mounted) return;
    setState(() => _moduleResult = enabled ? 'Eingeschaltet' : 'Nicht jetzt');
  }

  void _success() => unawaited(
    showSuccessMoment(
      context,
      title: 'Einkauf gespeichert',
      subtitle: '12 Artikel · 23,80 €',
    ),
  );

  void _toast() => AvoToast.show(
    context,
    message: '„Hafermilch“ gelöscht',
    actionLabel: context.tr('common_undo'),
    onAction: _noop,
  );

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const _GroupTitle('Zustände'),
        const _PlainGroup(
          title: 'Leerer Zustand',
          bleed: true,
          children: [
            EmptyState(
              title: 'Noch keine gespeicherten Rezepte.',
              message:
                  'Tippe bei einem Rezept auf das Lesezeichen, dann findest '
                  'du es hier.',
              actionLabel: 'Rezepte entdecken',
              onAction: _noop,
              pose: AvoPose.thinking,
              icon: _ThemedIcon(AvoIcons.bookmark),
            ),
          ],
        ),
        const _PlainGroup(
          title: 'Erstes Laden',
          bleed: true,
          children: [SkeletonSection()],
        ),
        InsetSection(
          header: 'Avo-Posen',
          footer:
              'Nur in der Galerie mehrere: sonst höchstens eine Figur '
              'pro Bildschirmhöhe.',
          children: [
            Padding(
              padding: const EdgeInsets.all(AvoSpacing.l),
              child: Wrap(
                spacing: AvoSpacing.l,
                runSpacing: AvoSpacing.m,
                children: [
                  for (final pose in AvoPose.values)
                    _Captioned(
                      caption: pose.name,
                      child: AvoFigure(pose: pose, size: _figurePreview),
                    ),
                ],
              ),
            ),
          ],
        ),
        InsetSection(
          header: 'Pro-Kapsel',
          children: [
            Padding(
              padding: const EdgeInsets.all(AvoSpacing.l),
              child: Wrap(
                spacing: AvoSpacing.m,
                runSpacing: AvoSpacing.s,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  MergeSemantics(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            'Wochenplan',
                            style: context.text(AvoTextStyle.body),
                          ),
                        ),
                        const SizedBox(width: _chipGap),
                        const ProBadge(),
                      ],
                    ),
                  ),
                  MergeSemantics(
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: colors.tintFill,
                        shape: const StadiumBorder(),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AvoSpacing.l,
                          vertical: AvoSpacing.m,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                'Kalorien',
                                style: context.text(
                                  AvoTextStyle.subhead,
                                  color: colors.onTint,
                                  weight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: _chipGap),
                            const ProBadge(onTint: true),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        InsetSection(
          header: 'Dialoge und Hinweise',
          footer:
              'Öffnen sich über der App, also mit den echten '
              'Geräte-Einstellungen.',
          children: [
            NavRow(
              title: 'Bestätigungsdialog',
              value: _confirmResult,
              onTap: () => unawaited(_confirm()),
            ),
            NavRow(
              title: 'Modul ausgeschaltet',
              value: _moduleResult,
              onTap: () => unawaited(_moduleOff()),
            ),
            NavRow(title: 'Erfolgsmoment', onTap: _success),
            NavRow(title: 'Rückgängig-Hinweis', onTap: _toast),
          ],
        ),
      ],
    );
  }
}

// --------------------------------------------------------- list and recipe

class _ListsAndRecipesSection extends StatefulWidget {
  const _ListsAndRecipesSection();

  @override
  State<_ListsAndRecipesSection> createState() =>
      _ListsAndRecipesSectionState();
}

class _ListsAndRecipesSectionState extends State<_ListsAndRecipesSection> {
  static const _quickAdd = [
    'Avocados',
    'Eier',
    'Olivenöl',
    'Vollkornbrot',
    'Laktosefreie Bio-Vollmilch',
    'Cherrytomaten',
  ];
  static const _people = ['Jannis', 'Lena', 'Mia', 'Ole', 'Pia', 'Ute'];

  int _presence = 0;
  int _servings = 2;

  void _added(String name) => AvoToast.show(
    context,
    message: '„$name“ hinzugefügt',
    actionLabel: context.tr('common_undo'),
    onAction: _noop,
  );

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    const recipeRowPadding = EdgeInsets.symmetric(
      horizontal: AvoSpacing.l,
      vertical: AvoSpacing.s,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const _GroupTitle('Liste und Rezept'),
        _PlainGroup(
          title: 'Listenkarten',
          children: [
            ListCard(
              title: 'Wocheneinkauf',
              meta: '12 Artikel · 4 offen · vor 2 Std.',
              done: 8,
              total: 12,
              cover: _GradientPhoto.of(context, 0),
              coverBadge: const _ShoppingNowChip(name: 'Lena'),
              sharedChip: const _SharedChip(name: 'Lena'),
              trailing: const Avatar(name: 'Dominik'),
              progressLabel: '8/12 · ≈ 23,80 €',
              semanticLabel:
                  'Wocheneinkauf, 4 offen, geteilt mit Lena, '
                  'Lena kauft gerade ein',
              onTap: _noop,
            ),
            const ListCard(
              title: 'Grillabend Samstag',
              meta: '19 Artikel · alles erledigt',
              done: 19,
              total: 19,
              trailing: AvatarStack(
                names: ['Jannis', 'Lena', 'Mia', 'Ole'],
                semanticLabel: 'Geteilt mit Jannis, Lena, Mia und Ole',
              ),
              onTap: _noop,
            ),
          ],
        ),
        const InsetSection(
          header: 'Listenzeilen',
          separatorIndent: ListRow.separatorIndent,
          children: [
            ListRow(
              title: 'WG Küche',
              subtitle: '7 offen',
              leading: _ListGlyph(AvoIcons.cart),
              trailing: AvatarStack(
                names: ['Jannis', 'Lena', 'Mia', 'Ole', 'Pia'],
                semanticLabel: 'Geteilt mit 5 Personen',
              ),
              countLabel: '3/10',
              onTap: _noop,
            ),
            ListRow(
              title: 'Drogerie',
              subtitle: 'Alles erledigt',
              allDone: true,
              countLabel: '5/5',
              leading: _ListGlyph(AvoIcons.check),
              onTap: _noop,
            ),
            ListRow(
              title: 'Archiv 2025',
              subtitle: 'Nur lesen',
              leading: _ListGlyph(AvoIcons.clock),
            ),
          ],
        ),
        InsetSection(
          header: 'Avatare und Präsenz',
          children: [
            Padding(
              padding: const EdgeInsets.all(AvoSpacing.l),
              child: Wrap(
                spacing: AvoSpacing.s,
                runSpacing: AvoSpacing.s,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Avatar(name: 'Lena', size: _chipAvatar),
                  const Avatar(name: 'Jannis'),
                  Avatar(
                    name: 'Mia',
                    size: _avatarMedium,
                    color: colors.tintFill,
                  ),
                  const Avatar(name: 'Özge', size: _avatarLarge),
                  Avatar(
                    name: 'Ole',
                    size: _avatarMedium,
                    image: _GradientPhoto.of(context, 2),
                    ring: true,
                  ),
                  const AvatarStack(
                    names: _people,
                    semanticLabel: 'Geteilt mit 6 Personen',
                  ),
                  MergeSemantics(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            const Avatar(name: 'Lena', size: _avatarPresence),
                            PositionedDirectional(
                              end: _presenceOverlap,
                              bottom: _presenceOverlap,
                              child: PresenceDot(
                                key: ValueKey(_presence),
                                ringColor: colors.surface,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: AvoSpacing.s),
                        Flexible(
                          child: Text(
                            'Lena kauft gerade ein',
                            style: context.text(AvoTextStyle.subhead),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            _ActionRow(
              children: [
                AppButton.plain(
                  label: 'Puls erneut zeigen',
                  onPressed: () => setState(() => _presence++),
                ),
              ],
            ),
          ],
        ),
        _PlainGroup(
          title: 'Schnell wieder hinzufügen',
          bleed: true,
          children: [
            QuickAddStrip(
              tiles: [
                for (final name in _quickAdd)
                  QuickAddTile(
                    name: name,
                    image: name == 'Avocados'
                        ? _avoPhoto(AvoPose.excited)
                        : null,
                    onTap: () => _added(name),
                  ),
              ],
            ),
          ],
        ),
        _PlainGroup(
          title: 'Rezeptkarten',
          bleed: true,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              padding: const EdgeInsets.symmetric(
                horizontal: AvoSpacing.screen,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  RecipeCard(
                    title: 'Avocado-Pasta',
                    meta: '15 Min · ★ 4,5',
                    image: _avoPhoto(AvoPose.excited),
                    onTap: _noop,
                    onLongPress: _noop,
                  ),
                  const SizedBox(width: AvoSpacing.m),
                  RecipeCard(
                    title: 'Laktosefreie Bio-Vollmilch-Pfannkuchen',
                    meta: '35 Min · ★ 4,6 · 2,49 €',
                    image: _GradientPhoto.of(context, 1),
                    badge: const ProBadge(),
                    onTap: _noop,
                  ),
                  const SizedBox(width: AvoSpacing.m),
                  const RecipeCard(
                    title: 'Shakshuka mit Feta',
                    meta: '25 Min · ★ 4,8',
                    onTap: _noop,
                  ),
                ],
              ),
            ),
          ],
        ),
        InsetSection(
          header: 'Rezeptzeilen',
          separatorIndent: AvoSpacing.l + _recipeRowThumb + AvoSpacing.m,
          children: [
            Padding(
              padding: recipeRowPadding,
              child: RecipeCard(
                title: 'Rotes Linsen-Dal',
                meta: '2 Zutaten fehlen · 3,49 €',
                image: _GradientPhoto.of(context, 1),
                style: RecipeCardStyle.row,
                trailing: ValueStepper(
                  value: _servings,
                  min: 1,
                  max: 12,
                  compact: true,
                  semanticLabel: 'Portionen',
                  onChanged: (value) => setState(() => _servings = value),
                ),
                onTap: _noop,
              ),
            ),
            const Padding(
              padding: recipeRowPadding,
              child: RecipeCard(
                title: 'Ofengemüse mit Halloumi',
                meta: '40 Min · ★ 4,7',
                style: RecipeCardStyle.row,
                badge: ProBadge(),
                onTap: _noop,
              ),
            ),
          ],
        ),
        _PlainGroup(
          title: 'Rezeptkarte breit',
          children: [
            RecipeCard(
              title: 'Ofengemüse mit Halloumi und Laktosefreie Bio-Vollmilch',
              meta: '35 Min · ★ 4,6 · 2,49 €',
              image: _GradientPhoto.of(context, 2),
              style: RecipeCardStyle.wide,
              onTap: _noop,
            ),
          ],
        ),
        _PlainGroup(
          title: 'Rezept-Hero',
          children: [
            RecipeHeroCard(
              title: 'Shakshuka mit Feta',
              meta: '25 Min · ★ 4,8 (126) · vegetarisch',
              image: _GradientPhoto.of(context, 0),
              topChip: const _HeroChip(),
              actionLabel: 'Zutaten auf die Liste',
              onAction: () => _added('Shakshuka mit Feta'),
              onTap: _noop,
            ),
          ],
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------- input

class _InputSection extends StatefulWidget {
  const _InputSection();

  @override
  State<_InputSection> createState() => _InputSectionState();
}

class _InputSectionState extends State<_InputSection> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode(debugLabel: 'gallery add item');
  String _query = '';
  String? _added;

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _openEditor() {
    final settings = _SettingsScope.maybeOf(context);
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (context) {
            const editor = _EditorDemo();
            if (settings == null) return editor;
            return _GalleryOverrides(settings: settings, child: editor);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final added = _added;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const _GroupTitle('Eingabe'),
        InsetSection(
          header: 'Suchfeld',
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AvoSpacing.l,
                vertical: AvoSpacing.m,
              ),
              child: AvoSearchField(
                hint: 'Rezepte suchen',
                onChanged: (text) => setState(() => _query = text),
              ),
            ),
            if (_query.isNotEmpty) ValueRow(title: 'Suche nach', value: _query),
          ],
        ),
        InsetSection(
          header: 'Hinzufügen-Feld',
          children: [
            _ColorStage(
              child: Padding(
                padding: const EdgeInsets.all(AvoSpacing.l),
                child: AddItemAccessory(
                  controller: _controller,
                  focusNode: _focus,
                  onSubmit: (text) => setState(() => _added = text),
                  onDictate: _noop,
                  trailing: Text(
                    '≈ 23,80 €',
                    style: context.text(
                      AvoTextStyle.footnote,
                      weight: FontWeight.w600,
                      tabular: true,
                    ),
                  ),
                ),
              ),
            ),
            if (added != null) ValueRow(title: 'Hinzugefügt', value: added),
          ],
        ),
        InsetSection(
          header: 'Vollbild-Editor',
          footer: 'Ersetzt alle Sheets. Mit Änderungen fragt Schließen nach.',
          children: [
            NavRow(
              title: 'Artikel bearbeiten',
              value: 'Laktosefreie Bio-Vollmilch',
              onTap: _openEditor,
            ),
          ],
        ),
      ],
    );
  }
}

/// The editor opened from the input section.
class _EditorDemo extends StatefulWidget {
  const _EditorDemo();

  @override
  State<_EditorDemo> createState() => _EditorDemoState();
}

class _EditorDemoState extends State<_EditorDemo> {
  int _quantity = 2;
  bool _onlyOffer = false;
  bool _dirty = false;

  @override
  Widget build(BuildContext context) {
    return FullScreenEditor(
      title: 'Artikel',
      closeIcon: true,
      dirty: _dirty,
      onDone: () => Navigator.of(context).pop(),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          InsetSection(
            header: 'Laktosefreie Bio-Vollmilch',
            footer: 'Eine Änderung macht den Editor „ungespeichert“.',
            children: [
              _Demo(
                label: 'Menge',
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ValueStepper(
                    value: _quantity,
                    max: _stepperMax,
                    unit: 'St.',
                    semanticLabel: 'Menge',
                    onChanged: (value) => setState(() {
                      _quantity = value;
                      _dirty = true;
                    }),
                  ),
                ),
              ),
              ToggleRow(
                title: 'Nur im Angebot kaufen',
                value: _onlyOffer,
                onChanged: (value) => setState(() {
                  _onlyOffer = value;
                  _dirty = true;
                }),
              ),
              const ValueRow(title: 'Kategorie', value: 'Milch & Käse'),
            ],
          ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------------------- menu

class _MenuSection extends StatefulWidget {
  const _MenuSection();

  @override
  State<_MenuSection> createState() => _MenuSectionState();
}

class _MenuSectionState extends State<_MenuSection> {
  static const _sorts = ['Kategorie', 'Laden', 'Alphabetisch'];

  String _sort = _sorts.first;
  String? _last;

  void _chose(String label) => setState(() => _last = label);

  List<AvoMenuItem> _sortItems() => [
    for (final sort in _sorts)
      AvoMenuItem(
        label: sort,
        checked: sort == _sort,
        onSelected: () => setState(() {
          _sort = sort;
          _last = sort;
        }),
      ),
  ];

  List<AvoMenuItem> _listItems() => [
    AvoMenuItem(
      label: 'Anheften',
      icon: const _ThemedIcon(AvoIcons.bookmark),
      onSelected: () => _chose('Anheften'),
    ),
    AvoMenuItem(
      label: 'Teilen',
      icon: const _ThemedIcon(AvoIcons.share),
      onSelected: () => _chose('Teilen'),
    ),
    AvoMenuItem(label: 'Sortieren', subtitle: _sort, children: _sortItems()),
    const AvoMenuItem.divider(),
    const AvoMenuItem(
      label: 'Preise vergleichen',
      subtitle: 'Braucht eine Verbindung',
    ),
    AvoMenuItem(
      label: 'Liste löschen',
      icon: const _ThemedIcon(AvoIcons.trash),
      destructive: true,
      onSelected: () => _chose('Liste löschen'),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const _GroupTitle('Menü-Knopf'),
        InsetSection(
          header: 'Pull-down-Menüs',
          footer: 'Mit Untermenü, deaktivierter und roter Zeile.',
          children: [
            Padding(
              padding: const EdgeInsets.all(AvoSpacing.l),
              child: Wrap(
                spacing: AvoSpacing.l,
                runSpacing: AvoSpacing.s,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  AvoMenuButton(
                    semanticLabel: context.tr('common_more'),
                    items: _listItems(),
                    child: ContentGlass(
                      radius: AvoRadii.capsule(AvoSizes.toolbarButton),
                      child: const SizedBox.square(
                        dimension: AvoSizes.toolbarButton,
                        child: Center(child: AvoIcon(AvoIcons.more)),
                      ),
                    ),
                  ),
                  AvoMenuButton(
                    semanticLabel: 'Sortieren, $_sort',
                    items: _sortItems(),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            'Sortieren: $_sort',
                            style: context.text(
                              AvoTextStyle.body,
                              color: colors.tint,
                            ),
                          ),
                        ),
                        const SizedBox(width: AvoSpacing.xs),
                        AvoIcon(
                          AvoIcons.chevronDown,
                          size: _chevronDown,
                          color: colors.tint,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            ValueRow(title: 'Zuletzt gewählt', value: _last ?? '–'),
          ],
        ),
      ],
    );
  }
}
