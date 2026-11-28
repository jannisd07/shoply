import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/app_translations.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/presentation/screens/recipes/widgets/cooking_mode_logic.dart';
import 'package:shoply/presentation/screens/recipes/widgets/recipe_editor_fields.dart';
import 'package:shoply/presentation/screens/recipes/widgets/recipe_editor_form.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/inset_section.dart';
import 'package:shoply/presentation/widgets/design/picker_row.dart';
import 'package:shoply/presentation/widgets/design/segmented_control.dart';
import 'package:shoply/presentation/widgets/design/settings_rows.dart';
import 'package:shoply/presentation/widgets/design/swipe_actions.dart';
import 'package:shoply/presentation/widgets/design/value_stepper.dart';

/// Glyph of the empty photo area (Konzept 13 §17.3: 48 pt light).
const double _cameraGlyph = 48;

/// Width of the step number column ("12").
const double _numberWidth = 28;

const double _photoAspect = 4 / 3;

/// Space between the sections of a step.
const double _sectionGap = AvoSpacing.section;

EdgeInsets get _rowPadding => const EdgeInsets.symmetric(
  horizontal: AvoSpacing.l,
  vertical: kEditorRowVertical,
);

Widget _errorBelow(String text) => Padding(
  padding: const EdgeInsets.fromLTRB(
    AvoSpacing.xxxl,
    AvoSpacing.s,
    AvoSpacing.xxxl,
    0,
  ),
  child: RecipeEditorError(text),
);

// --------------------------------------------------------------- step 1

/// Step 1 "Foto und Name": an optional 4:3 photo (tap opens a menu), the
/// name (required) and a short description.
class RecipeEditorPhotoNameStep extends StatelessWidget {
  const RecipeEditorPhotoNameStep({
    super.key,
    required this.form,
    required this.onPhotoTap,
    this.nameError,
  });

  final RecipeEditorForm form;

  /// Opens the photo menu, anchored at the photo area's context.
  final ValueChanged<BuildContext> onPhotoTap;

  /// The sentence under the name, or null.
  final String? nameError;

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: form.structure, builder: _build);

  Widget _build(BuildContext context, Widget? _) {
    final error = nameError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InsetSection(
          footer: form.hasPhoto
              ? null
              : context.tr('recipe_editor_photo_optional'),
          children: [
            Builder(
              builder: (anchor) =>
                  _PhotoArea(form: form, onTap: () => onPhotoTap(anchor)),
            ),
            Padding(
              padding: _rowPadding,
              child: RecipeEditorTextField(
                controller: form.name,
                focusNode: form.nameFocus,
                style: context.text(AvoTextStyle.title3),
                placeholder: context.tr('recipe_editor_name_hint'),
                semanticLabel: context.tr('recipe_editor_name_label'),
                onSubmitted: (_) => form.descriptionFocus.requestFocus(),
              ),
            ),
            Padding(
              padding: _rowPadding,
              child: RecipeEditorTextField(
                controller: form.description,
                focusNode: form.descriptionFocus,
                style: context.text(AvoTextStyle.body),
                placeholder: context.tr('recipe_editor_description_hint'),
                semanticLabel: context.tr('recipe_editor_description_label'),
                textInputAction: TextInputAction.newline,
              ),
            ),
          ],
        ),
        if (error != null) _errorBelow(error),
      ],
    );
  }
}

class _PhotoArea extends StatelessWidget {
  const _PhotoArea({required this.form, required this.onTap});

  final RecipeEditorForm form;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final file = form.photo;
    final url = form.photoUrl;
    final has = form.hasPhoto;
    return Semantics(
      button: true,
      label: context.tr(
        has ? 'recipe_editor_photo_change' : 'recipe_editor_photo_add',
      ),
      excludeSemantics: true,
      onTap: onTap,
      child: PressableScale(
        onPressed: onTap,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final minHeight = constraints.maxWidth / _photoAspect;
            if (has) {
              // Decoded at the drawn size, not the camera's 12 MP.
              final width = constraints.maxWidth;
              final cacheWidth = width.isFinite
                  ? (width * MediaQuery.devicePixelRatioOf(context)).round()
                  : null;
              final image = file != null
                  ? Image.file(file, fit: BoxFit.cover, cacheWidth: cacheWidth)
                  : Image(
                      image: ResizeImage.resizeIfNeeded(
                        cacheWidth,
                        null,
                        CachedNetworkImageProvider(url!),
                      ),
                      fit: BoxFit.cover,
                    );
              return AspectRatio(aspectRatio: _photoAspect, child: image);
            }
            return ConstrainedBox(
              constraints: BoxConstraints(minHeight: minHeight),
              child: ColoredBox(
                color: colors.fill,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AvoSpacing.l),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AvoIcon(
                          AvoIcons.camera,
                          size: _cameraGlyph,
                          color: colors.secondaryLabel,
                        ),
                        const SizedBox(height: AvoSpacing.s),
                        Text(
                          context.tr('recipe_editor_photo_add'),
                          textAlign: TextAlign.center,
                          style: context.text(
                            AvoTextStyle.body,
                            color: colors.secondaryLabel,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

// --------------------------------------------------------------- step 2

/// Step 2 "Zeiten und Portionen": the two times as inline duration wheels
/// (hours and minutes, like the iOS timer; tapping the row unfolds them,
/// never a sheet or a slider), the servings as a stepper, the total in the
/// footnote, the difficulty as a segmented control (it becomes a pull-down
/// by itself when the labels do not fit).
class RecipeEditorTimesStep extends StatefulWidget {
  const RecipeEditorTimesStep({super.key, required this.form});

  final RecipeEditorForm form;

  @override
  State<RecipeEditorTimesStep> createState() => _RecipeEditorTimesStepState();
}

enum _TimeRow { prep, cook }

class _RecipeEditorTimesStepState extends State<RecipeEditorTimesStep> {
  /// The time row whose wheels are open; one at a time.
  _TimeRow? _open;

  void _toggle(_TimeRow row, bool open) =>
      setState(() => _open = open ? row : null);

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: widget.form.structure, builder: _build);

  Widget _build(BuildContext context, Widget? _) {
    final form = widget.form;
    final lang = Localizations.localeOf(context).languageCode;
    final total = form.prepMinutes + form.cookMinutes;
    return InsetSection(
      footer: context.tr(
        'recipe_editor_total_time',
        params: {'time': editorMinutesLabel(total, lang)},
      ),
      children: [
        _durationRow(
          context,
          row: _TimeRow.prep,
          title: context.tr('recipe_editor_prep_time'),
          minutes: form.prepMinutes,
          onChanged: (v) => form.prepMinutes = v,
        ),
        _durationRow(
          context,
          row: _TimeRow.cook,
          title: context.tr('recipe_editor_cook_time'),
          minutes: form.cookMinutes,
          onChanged: (v) => form.cookMinutes = v,
        ),
        _StepperRow(
          title: context.tr('recipe_editor_servings'),
          value: form.servings,
          min: kEditorMinServings,
          max: kEditorMaxServings,
          onChanged: (v) => form.servings = v,
        ),
        Padding(
          padding: _rowPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                context.tr('recipe_editor_difficulty'),
                style: context.text(AvoTextStyle.body),
              ),
              const SizedBox(height: AvoSpacing.s),
              AppSegmentedControl<String>(
                semanticLabel: context.tr('recipe_editor_difficulty'),
                selected: form.difficulty,
                onChanged: (v) => form.difficulty = v,
                segments: [
                  for (final id in kEditorDifficulties)
                    SegmentItem(
                      value: id,
                      label: context.tr('recipe_editor_difficulty_$id'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _durationRow(
    BuildContext context, {
    required _TimeRow row,
    required String title,
    required int minutes,
    required ValueChanged<int> onChanged,
  }) {
    final lang = Localizations.localeOf(context).languageCode;
    return PickerRow(
      title: title,
      value: editorMinutesLabel(minutes, lang),
      expanded: _open == row,
      onExpandedChanged: (open) => _toggle(row, open),
      picker: RecipeEditorDurationPicker(
        minutes: minutes,
        semanticLabel: title,
        onChanged: onChanged,
      ),
    );
  }
}

/// "0 Min", "45 Min", "1 Std. 15 Min".
String editorMinutesLabel(int minutes, String languageCode) => minutes <= 0
    ? AppTranslations.get(
        'recipe_cook_minutes_short',
        languageCode,
        params: {'n': '0'},
      )
    : formatDurationLabel(Duration(minutes: minutes), languageCode);

/// A duration from 0 to [kEditorMaxMinutes] as an hours wheel and a minutes
/// wheel (iOS timer); from AX3 on a number field in minutes with the digit
/// keypad, because the wheels would be too small to read.
class RecipeEditorDurationPicker extends StatelessWidget {
  const RecipeEditorDurationPicker({
    super.key,
    required this.minutes,
    required this.onChanged,
    required this.semanticLabel,
  });

  final int minutes;
  final ValueChanged<int> onChanged;

  /// What VoiceOver calls the field at AX sizes ("Vorbereitung").
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final value = minutes.clamp(0, kEditorMaxMinutes);
    if (pickerUsesField(context)) {
      return PickerNumberField(
        value: value,
        min: 0,
        max: kEditorMaxMinutes,
        unit: context.tr('recipe_editor_minutes_unit'),
        semanticLabel: semanticLabel,
        onChanged: onChanged,
      );
    }
    final hours = value ~/ 60;
    final rest = value % 60;
    void set(int h, int m) =>
        onChanged((h * 60 + m).clamp(0, kEditorMaxMinutes));
    return PickerWheel(
      columns: [
        WheelColumn(
          labels: [
            for (var h = 0; h <= kEditorMaxMinutes ~/ 60; h++)
              context.tr('recipe_cook_hours_short', params: {'n': '$h'}),
          ],
          selectedIndex: hours,
          onSelected: (h) => set(h, rest),
          semanticLabel: context.tr('setp_picker_hours'),
        ),
        WheelColumn(
          labels: [
            for (var m = 0; m < 60; m++)
              context.tr('recipe_cook_minutes_short', params: {'n': '$m'}),
          ],
          selectedIndex: rest,
          onSelected: (m) => set(hours, m),
          semanticLabel: context.tr('setp_picker_minutes'),
        ),
      ],
    );
  }
}

class _StepperRow extends StatelessWidget {
  const _StepperRow({
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final String title;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final label = Text(title, style: context.text(AvoTextStyle.body));
    final stepper = ValueStepper(
      value: value,
      min: min,
      max: max,
      semanticLabel: title,
      onChanged: onChanged,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AvoSpacing.l,
        vertical: AvoSpacing.s,
      ),
      child: context.isAccessibilityText
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                label,
                const SizedBox(height: AvoSpacing.s),
                stepper,
              ],
            )
          : Row(
              children: [
                Expanded(child: label),
                const SizedBox(width: AvoSpacing.m),
                stepper,
              ],
            ),
    );
  }
}

// --------------------------------------------------------------- step 3

/// Step 3 "Zutaten": one field per ingredient, read by the add-item parser
/// ("200 g Feta" → "200 g · Feta"); Return adds the next row, a swipe to
/// the left reveals "Löschen" (a full swipe deletes at once), with undo.
class RecipeEditorIngredientsStep extends StatelessWidget {
  const RecipeEditorIngredientsStep({
    super.key,
    required this.form,
    required this.onSubmitted,
    required this.onChanged,
    required this.onDelete,
    required this.onAdd,
    this.error,
  });

  final RecipeEditorForm form;
  final ValueChanged<RecipeEditorLine> onSubmitted;
  final ValueChanged<RecipeEditorLine> onChanged;
  final ValueChanged<RecipeEditorLine> onDelete;
  final VoidCallback onAdd;
  final String? error;

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: form.structure, builder: _build);

  Widget _build(BuildContext context, Widget? _) {
    final error = this.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InsetSection(
          header: context.tr('recipe_editor_ingredients'),
          children: [
            for (final line in form.ingredients)
              _Deletable(
                key: ValueKey('ingredient-${line.id}'),
                line: line,
                onDelete: onDelete,
                child: _IngredientRow(
                  line: line,
                  onSubmitted: () => onSubmitted(line),
                  onChanged: () => onChanged(line),
                ),
              ),
            _AddRow(
              label: context.tr('recipe_editor_add_ingredient'),
              onAdd: onAdd,
            ),
          ],
        ),
        if (error != null) _errorBelow(error),
      ],
    );
  }
}

/// A row with the iOS swipe action "Löschen" (destructive, a full swipe
/// runs it); also a VoiceOver custom action.
class _Deletable extends StatelessWidget {
  const _Deletable({
    super.key,
    required this.line,
    required this.onDelete,
    required this.child,
  });

  final RecipeEditorLine line;
  final ValueChanged<RecipeEditorLine> onDelete;
  final Widget child;

  @override
  Widget build(BuildContext context) => SwipeActions(
    trailingActions: [
      SwipeAction(
        label: context.tr('recipe_editor_delete'),
        icon: AvoIcons.trash,
        destructive: true,
        onPressed: () => onDelete(line),
      ),
    ],
    child: ColoredBox(color: context.colors.surface, child: child),
  );
}

class _IngredientRow extends StatelessWidget {
  const _IngredientRow({
    required this.line,
    required this.onSubmitted,
    required this.onChanged,
  });

  final RecipeEditorLine line;
  final VoidCallback onSubmitted;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: _rowPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RecipeEditorTextField(
            controller: line.controller,
            focusNode: line.focus,
            style: context.text(AvoTextStyle.body),
            placeholder: context.tr('recipe_editor_ingredient_hint'),
            semanticLabel: context.tr('recipe_editor_ingredient_label'),
            onSubmitted: (_) => onSubmitted(),
            onChanged: (_) => onChanged(),
          ),
          // Only the line under the field follows the typing.
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: line.controller,
            builder: (context, value, _) => _summary(context, value.text),
          ),
        ],
      ),
    );
  }

  Widget _summary(BuildContext context, String text) {
    final colors = context.colors;
    final lang = Localizations.localeOf(context).languageCode;
    final parsed = parseIngredientLine(text, lang);
    if (parsed == null) return const SizedBox.shrink();
    final secondary = context.text(
      AvoTextStyle.subhead,
      color: colors.secondaryLabel,
    );
    final Widget summary = parsed.hasName
        ? Text(ingredientSummary(parsed, lang), style: secondary)
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: AvoSpacing.xxs),
                child: AvoIcon(
                  AvoIcons.questionmarkCircle,
                  size: context.typography.sizeOf(AvoTextStyle.subhead),
                  color: colors.secondaryLabel,
                ),
              ),
              const SizedBox(width: AvoSpacing.xs),
              Expanded(
                child: Text(
                  context.tr('recipe_editor_name_missing'),
                  style: secondary,
                ),
              ),
            ],
          );
    return Padding(
      padding: const EdgeInsets.only(top: AvoSpacing.xxs),
      child: ExcludeSemantics(child: summary),
    );
  }
}

class _AddRow extends StatelessWidget {
  const _AddRow({required this.label, required this.onAdd});

  final String label;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.l),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: AppButton.plain(
        icon: const AvoIcon(AvoIcons.plus),
        label: label,
        onPressed: onAdd,
      ),
    ),
  );
}

// --------------------------------------------------------------- step 4

/// Step 4 "Zubereitung und Sichtbarkeit": numbered steps that grow without
/// limit (a found time shows "Timer 15 Min im Kochmodus"), and who sees the
/// recipe.
class RecipeEditorInstructionsStep extends StatelessWidget {
  const RecipeEditorInstructionsStep({
    super.key,
    required this.form,
    required this.onDelete,
    required this.onAdd,
    required this.authorName,
    required this.onSetName,
    this.stepsError,
    this.authorError,
  });

  final RecipeEditorForm form;
  final ValueChanged<RecipeEditorLine> onDelete;
  final VoidCallback onAdd;

  /// The display name a published recipe shows; null asks for one.
  final String? authorName;
  final VoidCallback onSetName;
  final String? stepsError;
  final String? authorError;

  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: form.structure, builder: _build);

  Widget _build(BuildContext context, Widget? _) {
    final colors = context.colors;
    final stepsError = this.stepsError;
    final authorError = this.authorError;
    final name = authorName;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InsetSection(
          header: context.tr('recipe_editor_steps'),
          children: [
            for (var i = 0; i < form.steps.length; i++)
              _Deletable(
                key: ValueKey('step-${form.steps[i].id}'),
                line: form.steps[i],
                onDelete: onDelete,
                child: _StepRow(number: i + 1, line: form.steps[i]),
              ),
            _AddRow(label: context.tr('recipe_editor_add_step'), onAdd: onAdd),
          ],
        ),
        if (stepsError != null) _errorBelow(stepsError),
        const SizedBox(height: _sectionGap),
        InsetSection(
          header: context.tr('recipe_editor_visibility'),
          children: [
            Padding(
              padding: _rowPadding,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: AvoSpacing.xxs),
                    child: AvoIcon(
                      AvoIcons.check,
                      size: context.typography.sizeOf(AvoTextStyle.body),
                      color: colors.tint,
                    ),
                  ),
                  const SizedBox(width: AvoSpacing.m),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.tr('recipe_editor_visibility_all'),
                          style: context.text(AvoTextStyle.body),
                        ),
                        Text(
                          name == null
                              ? context.tr('recipe_editor_visibility_no_name')
                              : context.tr(
                                  'recipe_editor_visibility_as',
                                  params: {'name': name},
                                ),
                          style: context.text(
                            AvoTextStyle.subhead,
                            color: colors.secondaryLabel,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            NavRow(
              title: context.tr(
                name == null
                    ? 'recipe_editor_set_name'
                    : 'recipe_editor_change_name',
              ),
              onTap: onSetName,
            ),
          ],
        ),
        if (authorError != null) _errorBelow(authorError),
      ],
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.number, required this.line});

  final int number;
  final RecipeEditorLine line;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final lang = Localizations.localeOf(context).languageCode;
    final number = Text(
      '${this.number}',
      style: context.text(
        AvoTextStyle.body,
        color: colors.secondaryLabel,
        tabular: true,
      ),
    );
    final field = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RecipeEditorTextField(
          controller: line.controller,
          focusNode: line.focus,
          style: context.text(AvoTextStyle.body),
          placeholder: context.tr('recipe_editor_step_hint'),
          semanticLabel: context.tr(
            'recipe_editor_step_label',
            params: {'n': '${this.number}'},
          ),
          textInputAction: TextInputAction.newline,
        ),
        // Only the timer hint follows the typing.
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: line.controller,
          builder: (context, value, _) {
            final times = detectStepTimes(value.text);
            if (times.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: AvoSpacing.xxs),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: AvoSpacing.xxs),
                    child: AvoIcon(
                      AvoIcons.clock,
                      size: context.typography.sizeOf(AvoTextStyle.subhead),
                      color: colors.secondaryLabel,
                    ),
                  ),
                  const SizedBox(width: AvoSpacing.xs),
                  Expanded(
                    child: Text(
                      context.tr(
                        'recipe_editor_step_timer',
                        params: {
                          'time': formatDurationLabel(
                            times.first.duration,
                            lang,
                          ),
                        },
                      ),
                      style: context.text(
                        AvoTextStyle.subhead,
                        color: colors.secondaryLabel,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
    return Padding(
      padding: _rowPadding,
      child: context.isAccessibilityText
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [number, field],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: _numberWidth, child: number),
                Expanded(child: field),
              ],
            ),
    );
  }
}
