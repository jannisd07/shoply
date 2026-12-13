import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/data/services/avo_assistant_service.dart';
import 'package:shoply/presentation/screens/avo/avo_card_format.dart';
import 'package:shoply/presentation/screens/avo/avo_chat.dart';
import 'package:shoply/presentation/screens/avo/avo_l10n.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_card_scope.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_choice_card.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_list_sections.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_record_sections.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_result_card.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_sign_in_again.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/check_circle.dart';
import 'package:shoply/routes/app_destinations.dart';

// Kap. 7: a photo for Avo, its choice, the shopping note, what went wrong.
const double _rowMinHeight = 52; // D2 selectable row

/// "Was soll ich mit dem Foto machen?" with "Als Essen eintragen" (only
/// with the calories module) and "Artikel auf eine Liste" (Kap. 7.1).
class AvoPhotoChoice extends StatelessWidget {
  const AvoPhotoChoice({
    super.key,
    required this.payload,
    required this.scope,
    required this.card,
  });

  final AvoWidgetPayload payload;
  final AvoCardScope scope;
  final AvoPhotoChoiceCard card;

  @override
  Widget build(BuildContext context) {
    final chat = scope.chat;
    final chosen = chat.photoChoiceOf(payload);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        AvoQuestionText(text: context.tr('avo_photo_question')),
        const SizedBox(height: AvoSpacing.s),
        AvoChoiceCard(
          options: [
            if (card.caloriesOn)
              AvoChoiceOption(
                id: AvoPhotoIntent.meal.name,
                title: context.tr('avo_photo_as_meal'),
                leading: const AvoSymbolTile(icon: AvoIcon(AvoIcons.flame)),
              ),
            AvoChoiceOption(
              id: AvoPhotoIntent.list.name,
              title: context.tr('avo_photo_to_list'),
              leading: const AvoSymbolTile(
                icon: AvoIcon(AvoIcons.docTextViewfinder),
              ),
            ),
          ],
          selectedId: chosen?.name,
          stale: chosen == null && !identical(scope.turn, chat.latest),
          enabled: !scope.offline,
          onSelect: (id) => chat.choosePhoto(
            payload,
            AvoPhotoIntent.values.byName(id),
            offline: scope.offline,
          ),
        ),
      ],
    );
  }
}

/// A photographed shopping note (Kap. 7.3): "14 Artikel erkannt" with rows
/// to leave out, "Nicht erkannt", "{n} hinzufügen"; without a list from the
/// context first "Auf welche Liste?". Afterwards the result with
/// "Widerrufen".
class AvoListImport extends ConsumerWidget {
  const AvoListImport({
    super.key,
    required this.payload,
    required this.scope,
    required this.card,
  });

  final AvoWidgetPayload payload;
  final AvoCardScope scope;
  final AvoListImportCard card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chat = scope.chat;
    if (chat.recordOf(payload) != null) {
      return AvoResultCard(
        sections: [AvoRecordSection(payload: payload, scope: scope)],
      );
    }
    final off = chat.deselectedOf(payload);
    final chosen = card.items.length - off.length;
    final listId = chat.importListOf(payload);
    final lists = [...ref.watch(avoListsProvider)]
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final listName = lists.where((l) => l.id == listId).firstOrNull?.name;
    final working = chat.isCardWorking(payload);
    final colors = context.colors;

    final found = AvoResultSection(
      title: avoTrCount(context, 'avo_import_found', card.items.length),
      subtitle: listName,
      leading: const AvoSymbolTile(icon: AvoIcon(AvoIcons.docTextViewfinder)),
      maxCollapsed: card.items.length,
      maxExpanded: card.items.length,
      detailIndent: AvoSpacing.l + AvoSizes.hitTarget + AvoSpacing.xs,
      details: [
        for (var i = 0; i < card.items.length; i++)
          _ImportRow(
            name: card.items[i].name,
            amount: _amount(
              context,
              card.items[i].quantity,
              card.items[i].unit,
            ),
            selected: !off.contains(i),
            onToggle: () => chat.toggleImportRow(payload, i),
          ),
      ],
      actions: [
        AvoCardAction(
          label: context.tr('avo_import_add', params: {'n': '$chosen'}),
          working: working,
          onPressed: listId == null || chosen == 0 || working || scope.offline
              ? null
              : () => chat.addImport(payload),
        ),
      ],
    );
    final unreadable = card.unreadable.isEmpty
        ? null
        : AvoResultSection(
            title: context.tr('avo_import_unreadable'),
            titleColor: colors.secondaryLabel,
            leading: AvoSymbolTile(
              neutral: true,
              icon: AvoIcon(AvoIcons.question, color: colors.secondaryLabel),
            ),
            details: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.l),
                child: Text(
                  card.unreadable.join(', '),
                  style: context.text(
                    AvoTextStyle.subhead,
                    color: colors.secondaryLabel,
                  ),
                ),
              ),
            ],
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        AvoResultCard(sections: [found, ?unreadable]),
        if (card.listId == null && lists.isNotEmpty) ...[
          const SizedBox(height: AvoSpacing.s),
          AvoQuestionText(text: context.tr('avo_import_which_list')),
          const SizedBox(height: AvoSpacing.s),
          AvoChoiceCard(
            options: [
              for (final l in lists)
                AvoChoiceOption(
                  id: l.id,
                  title: l.name,
                  leading: AvoListSquare(list: l),
                ),
            ],
            selectedId: listId,
            enabled: !scope.offline,
            onSelect: (id) => chat.pickImportList(payload, id),
          ),
        ],
      ],
    );
  }

  static String? _amount(BuildContext context, double? quantity, String? unit) {
    if (quantity == null) return unit;
    final n = avoDecimal(context, quantity, decimals: 2);
    return unit == null || unit.isEmpty ? n : '$n $unit';
  }
}

/// One recognised item; a tap leaves it out or takes it again.
class _ImportRow extends StatelessWidget {
  const _ImportRow({
    required this.name,
    required this.selected,
    required this.onToggle,
    this.amount,
  });

  final String name;
  final String? amount;
  final bool selected;
  final VoidCallback onToggle;

  void _toggle() {
    unawaited(AvoHaptics.selection());
    onToggle();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      container: true,
      checked: selected,
      label: amount == null ? name : '$name, $amount',
      onTap: _toggle,
      excludeSemantics: true,
      child: AvoPressRow(
        onTap: _toggle,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: _rowMinHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AvoSpacing.l),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: AvoSizes.hitTarget,
                  child: Center(
                    child: IgnorePointer(
                      child: CheckCircle(
                        checked: selected,
                        itemName: name,
                        onChanged: (_) {},
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AvoSpacing.xs),
                Expanded(
                  child: Text(
                    name,
                    style: context.text(
                      AvoTextStyle.body,
                      color: selected ? colors.label : colors.secondaryLabel,
                    ),
                  ),
                ),
                if (amount != null) ...[
                  const SizedBox(width: AvoSpacing.s),
                  Text(
                    amount!,
                    style: context.text(
                      AvoTextStyle.subhead,
                      color: colors.secondaryLabel,
                      tabular: true,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The words of the photo error card for [card]: its title and, for the
/// general error only, the line under it. The card ([avoPhotoErrorSection])
/// and what VoiceOver says (`avoPhotoErrorAnnouncement`) both use it, so
/// they never differ.
({String title, String? subtitle}) avoPhotoErrorTitle(
  BuildContext context,
  AvoPhotoErrorCard card,
) {
  String tr(String key) => context.tr(key);
  return switch (card.code) {
    'no_food_detected' => (title: tr('avo_photo_no_food'), subtitle: null),
    'no_items_found' => (title: tr('avo_photo_no_items'), subtitle: null),
    'unreadable_image' => (title: tr('avo_photo_unreadable'), subtitle: null),
    // A meal photo says the photo is the problem; a note never gets here
    // (the import reads a refusal as unreadable).
    'refused' => (
      title: tr(card.meal ? 'avo_photo_refused_meal' : 'avo_err_refused'),
      subtitle: null,
    ),
    'quota_exceeded' => (
      title: tr(card.meal ? 'avo_photo_limit_meal' : 'avo_photo_limit_list'),
      subtitle: null,
    ),
    'ai_disabled' => (title: tr('avo_unavailable'), subtitle: null),
    'not_signed_in' ||
    'unauthorized' => (title: tr('avo_err_session'), subtitle: null),
    'rate_limited' => (title: tr('avo_err_busy'), subtitle: null),
    'timeout' => (title: tr('avo_err_timeout'), subtitle: null),
    'network_error' => (title: tr('avo_err_unreachable'), subtitle: null),
    _ => (title: tr('avo_err_title'), subtitle: tr('avo_err_unreachable')),
  };
}

/// A photo Avo could not use (Kap. 7.4): what happened and the way on.
/// [onNewPhoto] opens the photo menu again ("Neues Foto"). The words come
/// from [avoPhotoErrorTitle].
///
/// A failure that may pass (Avo unreachable, busy, too slow) offers
/// "Erneut versuchen", which reads the same photo with the same note again;
/// after a rate limit only once [AvoTurn.retryAt] has passed. Today's limit
/// and a switched-off Avo offer no retry. A meal photo keeps "Manuell
/// eintragen" in reach whenever Avo cannot estimate it.
Widget avoPhotoErrorSection(
  BuildContext context,
  AvoCardScope s,
  AvoPhotoErrorCard card, {
  VoidCallback? onNewPhoto,
}) {
  final colors = context.colors;
  final meal = card.meal;
  final words = avoPhotoErrorTitle(context, card);
  final manual = AvoCardAction(
    label: context.tr('avo_photo_manual'),
    onPressed: () => openAppDestination(context, AppDestinations.calories),
  );
  final newPhoto = onNewPhoto == null
      ? null
      : AvoCardAction(
          label: context.tr('avo_photo_new'),
          onPressed: onNewPhoto,
        );

  AvoResultSection section({
    AvoIconData icon = AvoIcons.camera,
    bool error = false,
    List<AvoCardAction> actions = const [],
  }) => AvoResultSection(
    title: words.title,
    subtitle: words.subtitle,
    leading: AvoSymbolTile(
      neutral: true,
      icon: AvoIcon(
        error ? AvoIcons.exclamationmarkCircle : icon,
        color: error ? colors.destructive : colors.secondaryLabel,
      ),
    ),
    actions: actions,
  );

  // The same photo again, once a rate limit's wait is over.
  Widget again() => _PhotoRetryLater(
    retryAt: s.turn.retryAt,
    builder: (ready) => section(
      error: true,
      actions: [
        AvoCardAction(
          label: context.tr('avo_retry'),
          onPressed: ready
              ? () => s.chat.retry(
                  s.turn,
                  offline: s.offline,
                  proHintAllowed: s.proHintAllowed,
                )
              : null,
        ),
        if (meal) manual,
      ],
    ),
  );

  return switch (card.code) {
    'no_food_detected' => section(actions: [manual]),
    'no_items_found' => section(actions: [?newPhoto]),
    'unreadable_image' => section(actions: [?newPhoto, if (meal) manual]),
    'refused' => section(
      actions: [if (meal) manual else if (newPhoto != null) newPhoto],
    ),
    // Today's limit: back tomorrow, no retry (the Pro row may follow).
    'quota_exceeded' => section(
      icon: AvoIcons.clock,
      actions: [if (meal) manual],
    ),
    // Switched off: no retry, the manual way instead.
    'ai_disabled' => section(
      icon: AvoIcons.exclamationmarkTriangle,
      actions: [if (meal) manual],
    ),
    'not_signed_in' || 'unauthorized' => section(
      error: true,
      actions: [
        AvoCardAction(
          label: context.tr('avo_sign_in_again'),
          onPressed: () => avoSignInAgain(
            context,
            onAskAgain: () => s.chat.retry(
              s.turn,
              offline: s.offline,
              proHintAllowed: s.proHintAllowed,
            ),
          ),
        ),
      ],
    ),
    // rate_limited, timeout, network_error and anything unknown may pass.
    _ => again(),
  };
}

/// Rebuilds once when [retryAt] has passed: "Erneut versuchen" turns active
/// after `retry_after_s`.
class _PhotoRetryLater extends StatefulWidget {
  const _PhotoRetryLater({required this.retryAt, required this.builder});

  final DateTime? retryAt;
  final Widget Function(bool ready) builder;

  @override
  State<_PhotoRetryLater> createState() => _PhotoRetryLaterState();
}

class _PhotoRetryLaterState extends State<_PhotoRetryLater> {
  bool _ready = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(_PhotoRetryLater old) {
    super.didUpdateWidget(old);
    // A new failure of the same turn may bring a new wait.
    if (old.retryAt != widget.retryAt) _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    _timer = null;
    _ready = true;
    final at = widget.retryAt;
    if (at == null) return;
    final left = at.difference(DateTime.now());
    if (left > Duration.zero) {
      _ready = false;
      _timer = Timer(left, () {
        if (mounted) setState(() => _ready = true);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_ready);
}
