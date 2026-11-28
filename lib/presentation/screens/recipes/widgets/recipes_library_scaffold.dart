import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:go_router/go_router.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/data/models/dietary_preference.dart';
import 'package:shoply/data/models/recipe.dart';
import 'package:shoply/data/services/allergen_matcher.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/avo_menu.dart';
import 'package:shoply/presentation/widgets/design/empty_state.dart';
import 'package:shoply/presentation/widgets/design/glass_icon_button.dart';
import 'package:shoply/presentation/widgets/design/glass_toolbar.dart';
import 'package:shoply/presentation/widgets/design/inset_section.dart';
import 'package:shoply/presentation/widgets/design/item_row.dart';
import 'package:shoply/presentation/widgets/design/status_row.dart';
import 'package:shoply/presentation/widgets/design/swipe_actions.dart';
import 'package:shoply/routes/route_paths.dart';

/// Space between the toolbar row and the large title (D2-Liste: 8).
const double _kTitleTop = AvoSpacing.s; // D2

/// Space between the large title and its meta line (D2-Liste: 6).
const double _kMetaTop = 6; // D2

/// Placeholder glyph of a row thumbnail: title3 (20 at the default size),
/// at most half of the fixed 44 pt square so it never fills the frame.
double _thumbGlyph(BuildContext context) => math.min(
  context.typography.sizeOf(AvoTextStyle.title3),
  AvoSizes.thumbSmall / 2,
);

/// Back from a library page: pop, or (a deep link opened the page on its
/// own) go to the Rezepte tab.
Future<void> libraryBack(BuildContext context) async {
  final navigator = Navigator.of(context);
  final router = GoRouter.maybeOf(context);
  final popped = await navigator.maybePop();
  if (!popped && context.mounted) router?.go(RoutePaths.recipes);
}

/// The frame of every library push screen (D2 style): a large title 34/41
/// under the floating glass back button, content scrolling beneath the
/// [ScrollEdgeFade], and the title moving into the toolbar once the large
/// title has scrolled away.
///
/// [header] replaces the large title (the creator page puts its profile
/// head there). [plain] uses the white background of D2-Rezepte instead of
/// the grouped grey. Pull to refresh runs [onRefresh].
class RecipesLibraryPage extends StatefulWidget {
  const RecipesLibraryPage({
    super.key,
    required this.title,
    this.subtitle,
    this.header,
    this.collapseAfter,
    required this.slivers,
    this.trailing = const [],
    this.onRefresh,
    this.plain = false,
  });

  /// Large title and inline title.
  final String title;

  /// Meta line under the large title ("12 Rezepte").
  final String? subtitle;

  /// Replaces the large title block.
  final Widget? header;

  /// Scroll offset after which the inline title shows; defaults to the
  /// large title's line height.
  final double? collapseAfter;

  /// The content below the title.
  final List<Widget> slivers;

  /// Toolbar items at the end (a tinted plus, a menu).
  final List<Widget> trailing;

  /// Pull to refresh.
  final Future<void> Function()? onRefresh;

  /// White background (grids) instead of the grouped grey (inset rows).
  final bool plain;

  @override
  State<RecipesLibraryPage> createState() => _RecipesLibraryPageState();
}

class _RecipesLibraryPageState extends State<RecipesLibraryPage>
    with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  final _inline = ValueNotifier<bool>(false);
  double _threshold = 41;

  /// Opacity of the inline title: 0 hidden, 1 shown. Springs between the
  /// two (Reduce Motion: jumps).
  late final AnimationController _titleFade;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    // Eager: dispose must never be the first access.
    _titleFade = AnimationController(vsync: this);
    _scroll.addListener(_onScroll);
    _inline.addListener(_onInline);
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    _inline
      ..removeListener(_onInline)
      ..dispose();
    _titleFade.dispose();
    super.dispose();
  }

  void _onScroll() {
    final show = _scroll.hasClients && _scroll.offset > _threshold;
    if (_inline.value != show) _inline.value = show;
  }

  void _onInline() {
    final target = _inline.value ? 1.0 : 0.0;
    if (_reduceMotion) {
      _titleFade
        ..stop()
        ..value = target;
      return;
    }
    unawaited(
      _titleFade.animateWith(
        SpringSimulation(
          AvoMotion.standard,
          _titleFade.value,
          target,
          _titleFade.velocity,
          snapToEnd: true,
        ),
      ),
    );
  }

  Future<void> _back() => libraryBack(context);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    _reduceMotion = context.reduceMotion;
    final background = widget.plain
        ? colors.backgroundPlain
        : colors.background;
    _threshold =
        widget.collapseAfter ??
        context.typography.lineHeightOf(AvoTextStyle.largeTitle);

    final refresh = widget.onRefresh;
    final subtitle = widget.subtitle;
    final head =
        widget.header ??
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.screen),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                header: true,
                child: Text(
                  widget.title,
                  style: context.text(AvoTextStyle.largeTitle),
                ),
              ),
              if (subtitle != null && subtitle.isNotEmpty) ...[
                const SizedBox(height: _kMetaTop),
                Text(
                  subtitle,
                  style: context.text(
                    AvoTextStyle.subhead,
                    color: colors.secondaryLabel,
                    tabular: true,
                  ),
                ),
              ],
            ],
          ),
        );

    return ColoredBox(
      color: background,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomScrollView(
              controller: _scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              slivers: [
                if (refresh != null)
                  CupertinoSliverRefreshControl(onRefresh: refresh),
                SliverPadding(
                  padding: EdgeInsets.only(
                    top:
                        GlassToolbar.topOffset(context) +
                        AvoSizes.toolbarButton +
                        _kTitleTop,
                  ),
                  sliver: SliverToBoxAdapter(child: head),
                ),
                ...widget.slivers,
                SliverToBoxAdapter(
                  child: SizedBox(height: ShellInsets.bottom(context)),
                ),
              ],
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ScrollEdgeFade(color: background),
          ),
          Positioned(
            top: GlassToolbar.topOffset(context),
            left: 0,
            right: 0,
            child: _FadingTitleToolbar(
              fade: _titleFade,
              title: widget.title,
              leading: GlassIconButton(
                icon: const AvoIcon(AvoIcons.chevronBack),
                semanticLabel: context.tr('back'),
                onPressed: _back,
              ),
              trailing: widget.trailing,
            ),
          ),
        ],
      ),
    );
  }
}

/// A [GlassToolbar] whose inline title fades in and out with [fade]
/// instead of appearing in one frame. The buttons stay in the bottom
/// layer; while the title shows, a second, untouchable toolbar with the
/// title and invisible stand-ins of the buttons (so it lays out the same)
/// sits on top at the fade's opacity. VoiceOver finds the title only
/// while it is fully shown.
class _FadingTitleToolbar extends StatelessWidget {
  const _FadingTitleToolbar({
    required this.fade,
    required this.title,
    required this.leading,
    required this.trailing,
  });

  final Animation<double> fade;
  final String title;
  final Widget leading;
  final List<Widget> trailing;

  static Widget _standIn(Widget child) => Visibility(
    visible: false,
    maintainSize: true,
    maintainAnimation: true,
    maintainState: true,
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final buttons = GlassToolbar(leading: leading, trailing: trailing);
    return AnimatedBuilder(
      animation: fade,
      child: buttons,
      builder: (context, buttons) {
        final t = fade.value.clamp(0.0, 1.0);
        // The same tree shape at every opacity, so the buttons keep their
        // state while the title comes and goes.
        final titleLayer = t <= 0
            ? const SizedBox.shrink()
            : IgnorePointer(
                child: ExcludeSemantics(
                  excluding: t < 1,
                  child: Opacity(
                    opacity: t,
                    child: GlassToolbar(
                      leading: _standIn(leading),
                      title: title,
                      trailing: [for (final w in trailing) _standIn(w)],
                    ),
                  ),
                ),
              );
        // Both unpositioned: at large text sizes the title takes its own
        // line below the buttons and the layer is taller.
        return Stack(children: [buttons!, titleLayer]);
      },
    );
  }
}

/// The one status line under the title: offline, or loading failed with
/// "Erneut versuchen". Renders nothing when neither applies.
class LibraryStatus extends StatelessWidget {
  const LibraryStatus({
    super.key,
    this.offline = false,
    this.failed = false,
    this.hasContent = true,
    this.onRetry,
    this.failedKey = 'recipe_lib_load_failed',
  });

  final bool offline;

  /// Text key of the failed row ("Entwürfe konnten nicht geladen werden.").
  final String failedKey;

  /// The last load failed.
  final bool failed;

  /// Something (cached) is on screen.
  final bool hasContent;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    if (!offline && !failed) return const SizedBox.shrink();
    final Widget row;
    if (offline) {
      row = StatusRow(
        kind: StatusKind.offline,
        text: context.tr(
          hasContent ? 'recipe_lib_offline' : 'recipe_lib_offline_empty',
        ),
      );
    } else {
      row = StatusRow(
        kind: StatusKind.sectionError,
        text: context.tr(failedKey),
        actionLabel: onRetry == null ? null : context.tr('common_try_again'),
        onAction: onRetry,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: AvoSpacing.m),
      child: row,
    );
  }
}

/// A recipe photo for a row: the [ItemThumb] frame with the photo decoded
/// at the size it is shown, the neutral square while there is none.
class LibraryRecipeThumb extends StatelessWidget {
  const LibraryRecipeThumb({super.key, required this.url, this.file});

  /// Network photo; empty shows the neutral square.
  final String url;

  /// Local photo (drafts), used instead of [url].
  final ImageProvider? file;

  @override
  Widget build(BuildContext context) {
    final px = (AvoSizes.thumbSmall * MediaQuery.devicePixelRatioOf(context))
        .round();
    ImageProvider? image;
    final local = file;
    if (local != null) {
      image = ResizeImage(local, width: px, allowUpscaling: false);
    } else if (url.isNotEmpty) {
      image = ResizeImage(
        CachedNetworkImageProvider(url),
        width: px,
        allowUpscaling: false,
      );
    }
    return ItemThumb(
      image: image,
      placeholder: AvoIcon(
        AvoIcons.forkKnife,
        size: _thumbGlyph(context),
        color: context.colors.secondaryLabel,
      ),
    );
  }
}

/// Swipe to the start to act on a row (Konzept 13 §7.3, §9.3, §10.3,
/// §11.3), on the shared [SwipeActions]: the row follows the finger, opens
/// to show the action (tap it) or runs it on a full swipe past 60 %, and
/// settles on a spring from the release velocity. "Entfernen" for things
/// that only leave this list, red for deleting. With [confirm] the action
/// waits for the answer of the confirmation dialog first; the row springs
/// back meanwhile. The row's own semantic actions already offer the same
/// action, so the swipe adds none for VoiceOver.
class LibrarySwipe extends StatelessWidget {
  const LibrarySwipe({
    super.key,
    required this.id,
    required this.label,
    required this.icon,
    required this.onSwiped,
    required this.child,
    this.destructive = false,
    this.confirm,
    this.enabled = true,
  });

  /// Stable id of the row.
  final String id;
  final String label;
  final AvoIconData icon;
  final VoidCallback onSwiped;
  final Widget child;

  /// Red surface (final actions) instead of the tint.
  final bool destructive;

  /// Asked before the action runs; false leaves the row as it was.
  final Future<bool> Function()? confirm;

  /// False shows the row without the swipe (offline deletes).
  final bool enabled;

  Future<void> _act() async {
    final ask = confirm;
    if (ask != null && !await ask()) return;
    onSwiped();
  }

  @override
  Widget build(BuildContext context) {
    final row = ColoredBox(color: context.colors.surface, child: child);
    if (!enabled) return row;
    return SwipeActions(
      key: ValueKey<String>('library-swipe-$id'),
      exposeSemantics: false,
      trailingActions: [
        SwipeAction(
          label: label,
          icon: icon,
          destructive: destructive,
          onPressed: () => unawaited(_act()),
        ),
      ],
      child: row,
    );
  }
}

/// Long press opens [items] as a context menu (Konzept 13 §9.3, §10.3):
/// a light haptic on the press, the row lifted as the preview over the
/// dimmed screen and the menu next to it. VoiceOver gets the same entries
/// as custom actions on the row itself (the row adds them).
class LibraryPressMenu extends StatelessWidget {
  const LibraryPressMenu({
    super.key,
    required this.items,
    required this.child,
    this.semanticLabel,
  });

  final List<AvoMenuEntry> Function() items;
  final Widget child;
  final String? semanticLabel;

  void _open(BuildContext context) {
    final entries = items();
    if (!entries.any(
      (e) => (e is AvoMenuItem && e.enabled) || (e is AvoSubmenu && e.enabled),
    )) {
      return;
    }
    unawaited(AvoHaptics.light());
    unawaited(
      showAvoMenu(
        context,
        items: entries,
        semanticLabel: semanticLabel,
        // A copy of the row, drawn where the row is.
        preview: ColoredBox(
          color: context.colors.surface,
          child: IgnorePointer(child: child),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      onLongPress: () => _open(context),
      child: child,
    );
  }
}

// ------------------------------------------------------------- row groups

/// An inset group of rows (as [InsetSection]) that [libraryBody] builds
/// lazily, row by row, when it renders slivers.
@immutable
class LibraryRowGroup {
  const LibraryRowGroup({
    required this.count,
    required this.idOf,
    required this.rowBuilder,
    this.header,
    this.footer,
    this.topGap = 0,
    this.separatorIndent = AvoSpacing.l,
  });

  /// Number of rows.
  final int count;

  /// Stable id of row [index] (keeps a row's state when others leave).
  final String Function(int index) idOf;
  final Widget Function(BuildContext context, int index) rowBuilder;
  final String? header;
  final String? footer;

  /// Space above the group when it has no [header].
  final double topGap;
  final double separatorIndent;
}

/// The content of a library page from [parts] (widgets and
/// [LibraryRowGroup]s, top to bottom): a [Column] for a box, or with
/// [sliver] a [SliverMainAxisGroup] whose row groups build only the rows
/// on screen. Both look the same.
Widget libraryBody(
  BuildContext context,
  List<Object> parts, {
  required bool sliver,
}) {
  if (!sliver) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final part in parts)
          if (part is LibraryRowGroup)
            Padding(
              padding: EdgeInsets.only(top: part.topGap),
              child: InsetSection(
                header: part.header,
                footer: part.footer,
                separatorIndent: part.separatorIndent,
                children: [
                  for (var i = 0; i < part.count; i++)
                    KeyedSubtree(
                      key: ValueKey<String>(part.idOf(i)),
                      child: part.rowBuilder(context, i),
                    ),
                ],
              ),
            )
          else
            part as Widget,
      ],
    );
  }
  return SliverMainAxisGroup(
    slivers: [
      for (final part in parts)
        if (part is LibraryRowGroup)
          _LibraryGroupSliver(group: part)
        else
          SliverToBoxAdapter(child: part as Widget),
    ],
  );
}

/// [LibraryRowGroup] as slivers: heading, the rows on a white group with
/// rounded corners (each row clips its own corners, so swiped rows stay
/// inside the group), footer. From AX1 on edge to edge, like
/// [InsetSection].
class _LibraryGroupSliver extends StatelessWidget {
  const _LibraryGroupSliver({required this.group});

  final LibraryRowGroup group;

  @override
  Widget build(BuildContext context) {
    final g = group;
    if (g.count == 0) return const SliverToBoxAdapter();
    final colors = context.colors;
    final plain = context.isAccessibilityText;
    final header = g.header;
    final footer = g.footer;
    final textInset = plain ? AvoSpacing.l : AvoSpacing.xxxl;
    const radius = Radius.circular(AvoRadii.group);
    final ids = <String, int>{for (var i = 0; i < g.count; i++) g.idOf(i): i};

    Widget row(BuildContext context, int i) {
      final last = i == g.count - 1;
      Widget item = ColoredBox(
        color: colors.surface,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            g.rowBuilder(context, i),
            if (!last)
              Padding(
                padding: EdgeInsetsDirectional.only(start: g.separatorIndent),
                child: SizedBox(
                  height: AvoSizes.hairline,
                  width: double.infinity,
                  child: ColoredBox(color: colors.separator),
                ),
              ),
          ],
        ),
      );
      if (!plain && (i == 0 || last)) {
        item = ClipRRect(
          borderRadius: BorderRadius.vertical(
            top: i == 0 ? radius : Radius.zero,
            bottom: last ? radius : Radius.zero,
          ),
          child: item,
        );
      }
      return KeyedSubtree(key: ValueKey<String>(g.idOf(i)), child: item);
    }

    return SliverMainAxisGroup(
      slivers: [
        if (header != null)
          SliverToBoxAdapter(
            child: SectionCaps(
              header,
              padding: plain
                  ? SectionCaps.plainPadding
                  : SectionCaps.insetPadding,
            ),
          )
        else if (g.topGap > 0)
          SliverToBoxAdapter(child: SizedBox(height: g.topGap)),
        SliverPadding(
          padding: EdgeInsets.symmetric(
            horizontal: plain ? 0 : AvoSpacing.screen,
          ),
          sliver: SliverList.builder(
            itemCount: g.count,
            itemBuilder: row,
            findChildIndexCallback: (key) =>
                key is ValueKey<String> ? ids[key.value] : null,
          ),
        ),
        if (footer != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                textInset,
                AvoSpacing.s,
                textInset,
                0,
              ),
              child: Text(
                footer,
                style: context.text(
                  AvoTextStyle.footnote,
                  color: colors.secondaryLabel,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Offline with nothing loaded yet (no cache): says so instead of an
/// endless skeleton, with "Erneut versuchen". Coming back online loads by
/// itself as well (the screens listen).
class LibraryOfflineEmpty extends StatelessWidget {
  const LibraryOfflineEmpty({super.key, this.onRetry});

  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      title: context.tr('recipe_lib_offline_empty_title'),
      message: context.tr('recipe_lib_offline_empty_text'),
      actionLabel: onRetry == null ? null : context.tr('common_try_again'),
      onAction: onRetry,
    );
  }
}

// --------------------------------------------------------------- allergens

/// Names of the person's allergies found in [recipe] (Konzept 13 §2.3:
/// shown on every card, never hidden). Matches the ingredient names with
/// word boundaries and compounds; empty without allergies.
List<String> libraryAllergenNames(
  BuildContext context,
  Recipe recipe,
  List<String> allergies,
) {
  if (allergies.isEmpty || recipe.ingredients.isEmpty) return const [];
  final matches = libraryAllergenMatcher(
    allergies,
  ).matchesAll(recipe.ingredients.map((i) => i.name));
  return [
    for (final m in matches)
      if (m.type case final AllergyType type)
        context.tr('recipe_lib_allergen_${type.name}')
      else
        m.allergy.trim(),
  ];
}

List<String>? _matcherAllergies;
AllergenMatcher? _matcher;

/// The [AllergenMatcher] for [allergies], made once per allergy list
/// instead of once per recipe and build (the person's list rarely changes).
AllergenMatcher libraryAllergenMatcher(List<String> allergies) {
  final cached = _matcher;
  final key = _matcherAllergies;
  if (cached != null &&
      key != null &&
      (identical(key, allergies) || listEquals(key, allergies))) {
    return cached;
  }
  _matcherAllergies = List.unmodifiable(allergies);
  return _matcher = AllergenMatcher(_matcherAllergies!);
}

/// "Enthält Erdnüsse" with the warning symbol, in label colour (never
/// shortened). Renders nothing without [names].
class LibraryAllergenBadge extends StatelessWidget {
  const LibraryAllergenBadge({super.key, required this.names});

  final List<String> names;

  @override
  Widget build(BuildContext context) {
    if (names.isEmpty) return const SizedBox.shrink();
    final colors = context.colors;
    final text = context.tr(
      'recipe_lib_contains',
      params: {'names': names.join(', ')},
    );
    final style = context.text(AvoTextStyle.footnote);
    final size = context.typography.sizeOf(AvoTextStyle.footnote);
    return Semantics(
      label: text,
      child: ExcludeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: context.typography.lineHeightOf(AvoTextStyle.footnote),
              child: Center(
                widthFactor: 1,
                child: AvoIcon(
                  AvoIcons.exclamationmarkTriangleFill,
                  size: size,
                  color: colors.destructive,
                ),
              ),
            ),
            const SizedBox(width: AvoSpacing.xs),
            Flexible(child: Text(text, style: style)),
          ],
        ),
      ),
    );
  }
}
