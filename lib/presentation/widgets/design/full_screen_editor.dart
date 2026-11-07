import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/confirm_dialog.dart';
import 'package:shoply/presentation/widgets/design/glass_icon_button.dart';
import 'package:shoply/presentation/widgets/design/glass_toolbar.dart';

/// D2-Artikel: content starts 12 pt below the toolbar (110 = 54 + 44 + 12).
const double _contentGap = AvoSpacing.m; // D2

/// [GlassToolbar] spacing between items (D2 `gap: 8px`).
const double _toolbarGap = AvoSpacing.s; // D2

// `AppButton.primary` (regular): 15/20 label, 12 pt above and below, 18 pt
// at the sides. Used to predict the toolbar height before layout.
const double _buttonVertical = 12; // D2 (44 - 20) / 2
const double _buttonSide = 18; // D2

/// The full-screen editing scaffold that replaces sheets (D2-Artikel,
/// Konzept 00 §12.23): the screen background, a floating toolbar with back
/// (or close) on the left, the title in the middle and the green done
/// capsule on the right, and [body] scrolling underneath behind the D2
/// scroll edge fade.
///
/// Leaving with unsaved changes ([dirty]) asks first ("Änderungen
/// verwerfen?" with "Verwerfen" / "Weiter bearbeiten"). The iOS back swipe
/// is blocked while [dirty] (Flutter's [PopScope]); the toolbar button and
/// Android back ask instead. [onDone] does not close the screen: save, then
/// pop. Never triggers haptics.
///
/// [body] is placed in a [SingleChildScrollView]; give it a `Column`, not
/// another scroll view. It sits inside a [Material], so text fields work.
class FullScreenEditor extends StatelessWidget {
  /// Creates the editor scaffold.
  const FullScreenEditor({
    super.key,
    required this.title,
    required this.body,
    required this.onDone,
    this.doneLabel,
    this.dirty = false,
    this.closeIcon = false,
    this.onCancel,
    this.doneEnabled = true,
  });

  /// Inline title in the toolbar ("Artikel"), 17/22 semibold, one line.
  final String title;

  /// The form. Scrolls under the toolbar; bring your own side margins
  /// (sections usually use `InsetSection`).
  final Widget body;

  /// Saves. The caller closes the screen afterwards.
  final VoidCallback onDone;

  /// Label of the done capsule; defaults to `done` ("Fertig").
  final String? doneLabel;

  /// There are unsaved changes: leaving asks for confirmation.
  final bool dirty;

  /// An xmark ("Schließen") instead of the back chevron ("Zurück"), for
  /// screens that came up from below.
  final bool closeIcon;

  /// Runs instead of `Navigator.pop` when the user leaves without saving
  /// (after confirming when [dirty]). Not called when the system back
  /// gesture pops a clean screen by itself.
  final VoidCallback? onCancel;

  /// False dims the done capsule (nothing valid to save yet).
  final bool doneEnabled;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final done = doneLabel ?? context.tr('done');
    final top = GlassToolbar.topOffset(context);
    final contentTop = top + _toolbarHeight(context, done) + _contentGap;
    final bottom = math.max(
      ShellInsets.bottom(context),
      MediaQuery.viewInsetsOf(context).bottom + AvoSpacing.section,
    );

    return PopScope(
      canPop: !dirty,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) unawaited(_leave(context));
      },
      child: Material(
        color: colors.background,
        child: Stack(
          children: [
            Positioned.fill(
              child: Semantics(
                sortKey: const OrdinalSortKey(1),
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.only(top: contentTop, bottom: bottom),
                  child: body,
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: ScrollEdgeFade(height: contentTop),
            ),
            Positioned(
              top: top,
              left: 0,
              right: 0,
              child: Semantics(
                sortKey: const OrdinalSortKey(0),
                explicitChildNodes: true,
                child: GlassToolbar(
                  leading: GlassIconButton(
                    icon: AvoIcon(
                      closeIcon ? AvoIcons.xmark : AvoIcons.chevronBack,
                      color: colors.label,
                    ),
                    semanticLabel: context.tr(
                      closeIcon ? 'common_close' : 'back',
                    ),
                    onPressed: () => unawaited(_leave(context)),
                  ),
                  title: title,
                  trailing: [
                    AppButton.primary(
                      label: done,
                      onPressed: doneEnabled ? onDone : null,
                      floating: true,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Back, close, Android back: confirm when [dirty], then cancel or pop.
  Future<void> _leave(BuildContext context) async {
    if (dirty) {
      final discard = await showAvoConfirm(
        context,
        title: context.tr('common_discard_changes_title'),
        confirmLabel: context.tr('common_discard'),
        cancelLabel: context.tr('common_keep_editing'),
      );
      if (!discard || !context.mounted) return;
    }
    final cancel = onCancel;
    if (cancel != null) {
      cancel();
      return;
    }
    final navigator = Navigator.of(context);
    // pop() rather than maybePop(): our own PopScope blocks the latter while
    // dirty, and the user has just confirmed.
    if (navigator.canPop()) navigator.pop();
  }

  /// Height of the toolbar row before layout, so the content can start right
  /// below it at every text size: the 44 pt buttons, the one-line title, or
  /// the done capsule with its (possibly wrapped) label, whichever is
  /// tallest.
  static double _toolbarHeight(BuildContext context, String doneLabel) {
    final typography = context.typography;
    final bold = MediaQuery.boldTextOf(context);
    final style = context.text(
      AvoTextStyle.subhead,
      weight: bold ? FontWeight.w700 : FontWeight.w600,
    );
    final available =
        MediaQuery.sizeOf(context).width -
        2 * AvoSpacing.screen -
        AvoSizes.toolbarButton -
        _toolbarGap -
        2 * _buttonSide;
    final painter = TextPainter(
      text: TextSpan(text: doneLabel, style: style),
      textAlign: TextAlign.center,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: math.max(0, available));
    final button = painter.height + 2 * _buttonVertical;
    painter.dispose();
    return [
      AvoSizes.toolbarButton,
      typography.lineHeightOf(AvoTextStyle.headline),
      button,
    ].reduce(math.max);
  }
}
