import 'package:flutter/widgets.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/data/models/recipe.dart';
import 'package:shoply/presentation/screens/recipes/recipes_home_data.dart';
import 'package:shoply/presentation/screens/recipes/widgets/author_avatar.dart';
import 'package:shoply/presentation/screens/recipes/widgets/recipes_browse_cards.dart';
import 'package:shoply/presentation/screens/recipes/widgets/recipes_library_data.dart';
import 'package:shoply/presentation/screens/recipes/widgets/recipes_library_scaffold.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/avo_menu.dart';
import 'package:shoply/presentation/widgets/design/empty_state.dart';
import 'package:shoply/presentation/widgets/design/skeleton.dart';

/// Profile head (E-17): avatar 64, name 22/28 bold, meta line.
const double _kAvatar = 64;
const double _kNameTop = AvoSpacing.m;
const double _kMetaTop = AvoSpacing.xxs;
const double _kButtonTop = AvoSpacing.l;

/// D2-Rezepte: the section title above the grid and 10 below it.
const double _kSectionTop = AvoSpacing.xxxl;
const double _kGridTop = 10; // D2

/// The sort button's chevron next to its body label: footnote size (13 at
/// the default text size), so it grows with Dynamic Type.
double _sortChevron(BuildContext context) =>
    context.typography.sizeOf(AvoTextStyle.footnote);

/// Order of a creator's recipes (Konzept 13 §8.1 item 5).
enum CreatorSort { newest, popular }

/// Sorts [recipes] by [sort]: newest first, or best rated (then most
/// rated, then newest).
List<Recipe> sortCreatorRecipes(List<Recipe> recipes, CreatorSort sort) {
  final list = [...recipes];
  switch (sort) {
    case CreatorSort.newest:
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    case CreatorSort.popular:
      list.sort((a, b) {
        final byRating = b.averageRating.compareTo(a.averageRating);
        if (byRating != 0) return byRating;
        final byCount = b.ratingCount.compareTo(a.ratingCount);
        if (byCount != 0) return byCount;
        return b.createdAt.compareTo(a.createdAt);
      });
  }
  return list;
}

/// "24 Rezepte · Ø 4,6" for a creator's recipes, or null without any.
String? creatorMeta(BuildContext context, List<Recipe> recipes) {
  if (recipes.isEmpty) return null;
  final rated = [
    for (final r in recipes)
      if (r.ratingCount > 0) r,
  ];
  final average = rated.isEmpty
      ? 0.0
      : rated.map((r) => r.averageRating).reduce((a, b) => a + b) /
            rated.length;
  return joinMeta([
    formatRecipeCount(context, recipes.length),
    if (average > 0)
      context.tr(
        'recipe_lib_average',
        params: {'rating': formatRating(context, average)},
      ),
  ]);
}

/// The head of a creator page (R-06, Konzept 13 §8.1): avatar, name, the
/// numbers and the one action, "Folgen" (tinted) or "Folge ich" (glass);
/// on the person's own page "Profil bearbeiten" instead.
class CreatorHeader extends StatelessWidget {
  const CreatorHeader({
    super.key,
    required this.name,
    this.avatarUrl,
    this.meta,
    this.isSelf = false,
    this.following = false,
    this.onFollow,
    this.onUnfollow,
    this.onEditProfile,
  });

  final String name;
  final String? avatarUrl;

  /// "24 Rezepte · Ø 4,6".
  final String? meta;

  /// The signed-in person's own page.
  final bool isSelf;
  final bool following;
  final VoidCallback? onFollow;
  final VoidCallback? onUnfollow;
  final VoidCallback? onEditProfile;

  /// Scroll offset after which the name moves into the toolbar.
  static double collapseAfter(BuildContext context) =>
      _kAvatar +
      _kNameTop +
      context.typography.lineHeightOf(AvoTextStyle.title2);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final text = meta;
    final Widget action;
    if (isSelf) {
      action = AppButton.secondary(
        key: const ValueKey('edit-profile'),
        label: context.tr('recipe_lib_edit_profile'),
        expand: true,
        onPressed: onEditProfile,
      );
    } else if (following) {
      action = AppButton.secondary(
        key: const ValueKey('following'),
        label: context.tr('recipe_lib_following_button'),
        icon: const AvoIcon(AvoIcons.check),
        expand: true,
        onPressed: onUnfollow,
      );
    } else {
      action = AppButton.primary(
        key: const ValueKey('follow'),
        label: context.tr('recipe_lib_follow'),
        icon: const AvoIcon(AvoIcons.plus),
        expand: true,
        onPressed: onFollow,
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.screen),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AuthorAvatar(name: name, avatarUrl: avatarUrl, size: _kAvatar),
          const SizedBox(height: _kNameTop),
          Semantics(
            header: true,
            child: Text(
              name,
              textAlign: TextAlign.center,
              style: context.text(AvoTextStyle.title2),
            ),
          ),
          if (text != null) ...[
            const SizedBox(height: _kMetaTop),
            Text(
              text,
              textAlign: TextAlign.center,
              style: context.text(
                AvoTextStyle.subhead,
                color: colors.secondaryLabel,
                tabular: true,
              ),
            ),
          ],
          const SizedBox(height: _kButtonTop),
          SizedBox(
            width: double.infinity,
            child: AnimatedSwitcher(
              duration: AvoMotion.fadeReduced,
              child: action,
            ),
          ),
        ],
      ),
    );
  }
}

/// "Rezepte" with the sort menu and the D2-Rezepte grid of the Rezepte tab
/// ([RecipeGridSliver]: two columns, one from AX1, built lazily, long press
/// opens [onMenu]), or the states of the page. A sliver: put it straight
/// into the page's slivers.
class CreatorRecipesSection extends StatelessWidget {
  const CreatorRecipesSection({
    super.key,
    required this.phase,
    required this.recipes,
    required this.creatorName,
    required this.onOpen,
    this.sort = CreatorSort.newest,
    this.onSort,
    this.fits = const {},
    this.onMenu,
    this.offline = false,
    this.failed = false,
    this.onRetry,
  });

  final LibraryPhase phase;

  /// Already sorted by [sort].
  final List<Recipe> recipes;
  final String creatorName;
  final ValueChanged<Recipe> onOpen;
  final CreatorSort sort;
  final ValueChanged<CreatorSort>? onSort;

  /// How each recipe fits the person, by id (allergen warnings are never
  /// hidden), as on the cards of the Rezepte tab.
  final Map<String, RecipeFit> fits;

  /// The long-press menu of a card.
  final RecipeMenuOpener? onMenu;
  final bool offline;
  final bool failed;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    // Offline before anything arrived (no cache): say so, not a skeleton
    // that never ends.
    final offlineEmpty =
        recipes.isEmpty && offline && phase == LibraryPhase.loading;
    final head = <Widget>[
      if (!offlineEmpty)
        LibraryStatus(
          offline: offline,
          failed: failed,
          hasContent: recipes.isNotEmpty,
          onRetry: onRetry,
        ),
    ];
    if (recipes.isEmpty) {
      if (offlineEmpty) {
        head.add(LibraryOfflineEmpty(onRetry: onRetry));
      } else if (phase == LibraryPhase.loading) {
        head.add(
          Padding(
            padding: const EdgeInsets.only(top: _kSectionTop),
            child: SkeletonSection(
              rows: 3,
              loadingLabel: context.tr('recipe_lib_loading'),
            ),
          ),
        );
      } else if (phase == LibraryPhase.ready && !offline && !failed) {
        head.add(
          EmptyState(
            title: context.tr('recipe_lib_creator_empty_title'),
            message: context.tr(
              'recipe_lib_creator_empty_text',
              params: {'name': creatorName},
            ),
          ),
        );
      }
      return SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: head,
        ),
      );
    }
    head.add(
      Padding(
        padding: const EdgeInsets.fromLTRB(
          AvoSpacing.screen,
          _kSectionTop,
          AvoSpacing.screen,
          _kGridTop,
        ),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AvoSpacing.s,
          children: [
            Semantics(
              header: true,
              child: Text(
                context.tr('recipe_lib_creator_recipes'),
                style: context.text(AvoTextStyle.title3),
              ),
            ),
            if (onSort != null && recipes.length > 1)
              _SortButton(sort: sort, onSort: onSort!),
          ],
        ),
      ),
    );
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: head,
          ),
        ),
        RecipeGridSliver(
          recipes: recipes,
          fits: fits,
          onOpen: onOpen,
          onMenu: onMenu,
        ),
      ],
    );
  }
}

/// "Neu ⌄" in the tint colour: opens the sort menu (44 pt target).
class _SortButton extends StatelessWidget {
  const _SortButton({required this.sort, required this.onSort});

  final CreatorSort sort;
  final ValueChanged<CreatorSort> onSort;

  String _label(BuildContext context, CreatorSort s) => context.tr(
    s == CreatorSort.newest ? 'recipe_lib_sort_new' : 'recipe_lib_sort_popular',
  );

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final label = _label(context, sort);
    return Builder(
      builder: (anchor) => Semantics(
        button: true,
        label: context.tr('recipe_lib_sort_voice', params: {'order': label}),
        excludeSemantics: true,
        onTap: () => _open(anchor),
        child: PressableScale(
          onPressed: () => _open(anchor),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AvoSizes.hitTarget,
              minWidth: AvoSizes.hitTarget,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    label,
                    style: context.text(AvoTextStyle.body, color: colors.tint),
                  ),
                ),
                const SizedBox(width: AvoSpacing.xs),
                AvoIcon(
                  AvoIcons.chevronDown,
                  size: _sortChevron(context),
                  color: colors.tint,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _open(BuildContext anchor) {
    showAvoMenu(
      anchor,
      items: [
        for (final s in CreatorSort.values)
          AvoMenuItem(
            label: _label(anchor, s),
            checked: s == sort,
            onSelected: () => onSort(s),
          ),
      ],
    );
  }
}
