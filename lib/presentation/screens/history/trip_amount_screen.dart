import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/data/models/expense_split.dart';
import 'package:shoply/data/models/shopping_history.dart';
import 'package:shoply/data/services/connectivity_service.dart';
import 'package:shoply/data/services/expense_split_service.dart';
import 'package:shoply/data/services/trip_split_math.dart';
import 'package:shoply/presentation/screens/history/history_actions.dart';
import 'package:shoply/presentation/screens/history/history_format.dart';
import 'package:shoply/presentation/screens/history/widgets/trip_total_group.dart';
import 'package:shoply/presentation/state/expense_split_provider.dart';
import 'package:shoply/presentation/state/shopping_history_provider.dart';
import 'package:shoply/presentation/state/trip_history_provider.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/full_screen_editor.dart';
import 'package:shoply/presentation/widgets/design/skeleton.dart';
import 'package:shoply/presentation/widgets/design/status_row.dart';
import 'package:shoply/presentation/widgets/design/undo_toast.dart';
import 'package:shoply/routes/app_branch.dart';

/// "Wocheneinkauf · Lidl · Sa., 7. Nov." under the amount (V6, V7).
String tripContextLine(BuildContext context, ShoppingHistory trip, DateTime now) {
  final lang = Localizations.localeOf(context).languageCode;
  final store = tripStoreName(trip);
  final date = shortDate(trip.completedAt, lang, now);
  return store == null
      ? '${trip.listName} · $date'
      : context.tr(
          'hist_trip_context',
          params: {'list': trip.listName, 'store': store, 'date': date},
        );
}

/// A trip or its split could not be read (no connection, server error):
/// "Das lässt sich gerade nicht laden. · Erneut versuchen" in the screen's
/// own frame (V5–V7, G10). Never the "gelöscht" path: that is only for a
/// trip the server says is gone. Offline it shows the offline symbol.
class TripLoadErrorRow extends ConsumerWidget {
  /// Creates the row; [onRetry] reads again (`ref.invalidate`).
  const TripLoadErrorRow({super.key, required this.onRetry});

  /// Reads the trip (or its split) again.
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) => StatusRow(
    kind: ref.watch(isOfflineProvider)
        ? StatusKind.offline
        : StatusKind.sectionError,
    text: context.tr('common_section_error'),
    actionLabel: context.tr('common_try_again'),
    onAction: onRetry,
  );
}

/// Saves the amount of [trip] (V6): optimistic, with "Betrag gespeichert ·
/// Widerrufen"; on the fallback without L6 an equal split is recomputed
/// here. A later failure brings the old amount back with "Betrag nicht
/// gespeichert · Erneut versuchen" and the error haptic.
/// [ref] is the app's container: V6 has already closed when this runs.
Future<void> saveTripAmount(
  ProviderContainer ref,
  ShoppingHistory trip,
  int? cents, {
  bool showToast = true,
}) async {
  final controller = ref.read(tripHistoryProvider.notifier);
  final before = trip;
  controller.upsert(
    cents == null
        ? trip.copyWith(clearTotalCost: true)
        : trip.copyWith(totalCost: centsToEuros(cents), totalCostSource: 'user'),
  );
  BuildContext? host() => rootNavigatorKey.currentContext;
  try {
    final onServer = await ref
        .read(shoppingHistoryServiceProvider)
        .setTripAmount(trip.id, cents);
    if (!onServer && cents != null) {
      await _recomputeEqual(ref, trip, cents);
    }
    ref.invalidate(tripSplitsProvider(trip.id));
    unawaited(ref.read(openSharesProvider.notifier).refresh());
    final c = host();
    if (!showToast || c == null || !c.mounted) return;
    AvoToast.show(
      c,
      message: c.tr('hist_amount_saved'),
      actionLabel: c.tr('common_undo'),
      onAction: () => unawaited(
        saveTripAmount(ref, trip.copyWith(), before.totalCostCents, showToast: false),
      ),
    );
  } catch (e) {
    debugPrint('❌ [HISTORY] Amount not saved: ${e.runtimeType}');
    controller.upsert(before);
    unawaited(AvoHaptics.error());
    final c = host();
    if (c == null || !c.mounted) return;
    AvoToast.show(
      c,
      message: c.tr('hist_amount_save_failed'),
      actionLabel: c.tr('common_try_again'),
      onAction: () => unawaited(saveTripAmount(ref, before, cents)),
    );
  }
}

/// Fallback of L6: new equal shares in the stored order.
Future<void> _recomputeEqual(ProviderContainer ref, ShoppingHistory trip, int cents) async {
  final service = ref.read(expenseSplitServiceProvider);
  final List<ExpenseSplit> splits = await service.getSplitsForHistory(trip.id);
  if (splits.isEmpty || splits.any((s) => s.splitMode != 'equal')) return;
  await service.saveSplit(
    historyId: trip.id,
    totalCents: cents,
    participants: [
      for (final s in splits)
        SplitShare(userId: s.userId, participantName: s.participantName, amount: 0),
    ],
    shareCents: equalShareCents(cents, splits.length),
    equal: true,
    paidByUserId: trip.paidByUserId,
    paidByName: trip.paidByName,
  );
}

/// V6 "Betrag" (`/history/:tripId/amount`): type, change or remove the
/// amount of a trip. Only the person who shopped comes here.
class TripAmountScreen extends ConsumerStatefulWidget {
  const TripAmountScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<TripAmountScreen> createState() => _TripAmountScreenState();
}

class _TripAmountScreenState extends ConsumerState<TripAmountScreen> {
  bool _gone = false;
  AmountInput? _input;
  final FocusNode _focus = FocusNode(debugLabel: 'TripAmount');
  bool _bounced = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _bounce(ShoppingHistory trip) {
    if (_bounced) return;
    _bounced = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final name = (trip.completedByName ?? '').trim();
      Navigator.of(context).maybePop();
      final c = rootNavigatorKey.currentContext;
      if (c == null) return;
      AvoToast.show(
        c,
        message: c.tr(
          'hist_amount_not_yours',
          params: {'name': name.isEmpty ? c.tr('hist_member_unknown') : name},
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final trip = ref.watch(historyTripProvider(widget.tripId));
    final title = context.tr('hist_amount_title');
    if (trip == null) {
      // Not in the local history: read it once; gone → the history (§1.2).
      final lookup = ref.watch(tripLookupProvider(widget.tripId));
      // Not read (offline, server error) is not gone: say so, offer retry.
      final failed = !lookup.isLoading && lookup.hasError && !lookup.hasValue;
      if (!failed &&
          !_gone &&
          !lookup.isLoading &&
          lookup.valueOrNull == null) {
        _gone = true;
        leaveGoneTrip(context);
      }
      return FullScreenEditor(
        title: title,
        leading: EditorLeading.back,
        child: failed
            ? TripLoadErrorRow(
                onRetry: () =>
                    ref.invalidate(tripLookupProvider(widget.tripId)),
              )
            : const SkeletonSection(rows: 1, withImage: false),
      );
    }
    if (!isOwnTrip(ref, trip)) {
      // Keeps the loading frame until it has gone back (no empty flash).
      _bounce(trip);
      return FullScreenEditor(
        title: title,
        leading: EditorLeading.back,
        child: const SkeletonSection(rows: 1, withImage: false),
      );
    }
    final now = ref.watch(historyClockProvider)();
    final initial = trip.totalCostCents;
    final input = _input;
    final cents = input == null ? initial : input.cents;
    final invalid = input?.isInvalid ?? false;
    final changed = input != null && !invalid && cents != initial;
    final splits = ref.watch(tripSplitsProvider(trip.id)).valueOrNull ?? const [];
    final custom = splits.isNotEmpty && splits.any((s) => s.splitMode != 'equal');
    final colors = context.colors;

    return FullScreenEditor(
      title: title,
      // Pushed from the right (CupertinoPage): back, not a cover's X.
      leading: EditorLeading.back,
      dirty: changed,
      doneLabel: context.tr('hist_amount_save'),
      doneEnabled: changed,
      onDone: () {
        final container = ProviderScope.containerOf(context, listen: false);
        Navigator.of(context).pop();
        unawaited(saveTripAmount(container, trip, cents));
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          TripTotalGroup(
            label: context.tr('hist_amount_label'),
            footer: tripContextLine(context, trip, now),
            placeholder: context.tr('hist_checkout_amount_placeholder'),
            initialCents: initial,
            focusNode: _focus,
            errorText: invalid ? context.tr('hist_amount_invalid') : null,
            onInputChanged: (v) => setState(() => _input = v),
          ),
          if (!invalid && amountNeedsCheck(cents)) AmountCheckNote(cents: cents!),
          if (splits.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AvoSpacing.xxxl,
                AvoSpacing.l,
                AvoSpacing.xxxl,
                0,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: AvoIcon(
                      AvoIcons.exclamationmarkCircle,
                      size: 15, // D2
                      color: colors.secondaryLabel,
                    ),
                  ),
                  const SizedBox(width: AvoSpacing.xs + AvoSpacing.xxs),
                  Expanded(
                    child: Text(
                      context.tr(
                        custom
                            ? 'hist_amount_split_custom_note'
                            : 'hist_amount_split_note',
                      ),
                      style: context.text(AvoTextStyle.subhead),
                    ),
                  ),
                ],
              ),
            ),
          if (input != null && input.isEmpty && initial != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AvoSpacing.xxxl,
                AvoSpacing.m,
                AvoSpacing.xxxl,
                0,
              ),
              child: Text(
                context.tr('hist_amount_clear_note'),
                style: context.text(
                  AvoTextStyle.subhead,
                  color: colors.secondaryLabel,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
