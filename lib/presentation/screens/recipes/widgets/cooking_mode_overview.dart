import 'package:flutter/widgets.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/presentation/screens/recipes/widgets/cooking_mode_theme.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/full_screen_editor.dart';
import 'package:shoply/presentation/widgets/design/inset_section.dart';
import 'package:shoply/presentation/widgets/design/settings_rows.dart';

/// Longest step preview in the overview before it is shortened.
const int _previewLength = 80;

/// Servings in the cooking mode (the stepper on "Zutaten"), the same
/// limits as in the detail.
const int kCookingMinServings = 1;
const int kCookingMaxServings = 20;

const double _checkSize = 20;

/// Full-screen overview of the cooking mode (`list.bullet`; Konzept 13
/// §16.3, a sheet there): "Zutaten", every step, "Fertig", with a tick at
/// pages already seen. Tapping a row closes it with that page index.
class CookingOverviewScreen extends StatelessWidget {
  const CookingOverviewScreen({
    super.key,
    required this.steps,
    required this.current,
    required this.visited,
  });

  final List<String> steps;

  /// The page open in the cooking mode.
  final int current;
  final Set<int> visited;

  String _preview(String text) {
    final line = text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (line.length <= _previewLength) return line;
    return '${line.substring(0, _previewLength).trimRight()}…';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final pages = <({String title, String? subtitle})>[
      (title: context.tr('recipe_cook_page_ingredients'), subtitle: null),
      for (var i = 0; i < steps.length; i++)
        (
          title: context.tr(
            'recipe_cook_step_label',
            params: {'n': '${i + 1}'},
          ),
          subtitle: _preview(steps[i]),
        ),
      (title: context.tr('recipe_cook_page_done'), subtitle: null),
    ];
    return FullScreenEditor(
      title: context.tr('recipe_cook_overview'),
      child: Padding(
        padding: const EdgeInsets.only(top: AvoSpacing.s),
        child: InsetSection(
          separatorIndent: AvoSpacing.l + _checkSize + AvoSpacing.m,
          children: [
            for (var i = 0; i < pages.length; i++)
              NavRow(
                title: pages[i].title,
                subtitle: pages[i].subtitle,
                value: i == current ? context.tr('recipe_cook_here') : null,
                leading: SizedBox.square(
                  dimension: _checkSize,
                  child: visited.contains(i) && i != current
                      ? AvoIcon(
                          AvoIcons.check,
                          size: _checkSize,
                          color: colors.tint,
                          semanticLabel: context.tr('recipe_cook_seen'),
                        )
                      : null,
                ),
                onTap: () => Navigator.of(context).pop(i),
              ),
          ],
        ),
      ),
    );
  }
}

/// Opens the overview above the cooking mode; resolves to the page index
/// to jump to, or null.
Future<int?> openCookingOverview(
  BuildContext context, {
  required List<String> steps,
  required int current,
  required Set<int> visited,
}) => pushFullScreenEditor<int>(
  context,
  (_) => CookingModeTheme(
    child: CookingOverviewScreen(
      steps: steps,
      current: current,
      visited: visited,
    ),
  ),
);
