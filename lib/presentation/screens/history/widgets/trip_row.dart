import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/data/models/shopping_history.dart';
import 'package:shoply/data/services/trip_money_format.dart';
import 'package:shoply/presentation/screens/history/history_format.dart';
import 'package:shoply/presentation/screens/history/widgets/store_badge.dart';
import 'package:shoply/presentation/state/auth_provider.dart';
import 'package:shoply/presentation/state/history_view_provider.dart';
import 'package:shoply/presentation/state/trip_history_provider.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/press_highlight.dart';
import 'package:shoply/presentation/widgets/design/row_actions.dart';

// D2-FuerDich `.row`: min 64, padding 10 × 16, gap 12, chevron 8 × 14.
const double _kRowMin = 64; // D2
const double _kPadV = 10; // D2
const double _kGap = AvoSpacing.m; // D2 12
const double _kSyncIcon = 10; // D2 sync mark behind the amount
const double _kFailIcon = 15; // D2

/// The amount column moves under the text once it is wider than this share
/// of the text area (large text, 320 pt).
const double _kTrailingShare = 0.45;

/// Which [TripRow] (verlauf-kosten.md V4, V11).
enum TripRowVariant {
  /// The history: list · date · items, debt line, actions.
  full,

  /// Home "Letzte Einkäufe": the date only, no actions.
  compact,
}

/// "Wocheneinkauf · Heute, 18:40" and the VoiceOver date ("heute, 18:40").
({String shown, String spoken}) tripDateTexts(
  BuildContext context,
  DateTime date,
  DateTime now,
) {
  final lang = Localizations.localeOf(context).languageCode;
  final shown = tripDate(
    date,
    lang,
    now,
    today: context.tr('hist_date_today'),
    yesterday: context.tr('hist_date_yesterday'),
  );
  final day = DateTime(date.year, date.month, date.day);
  final recent = DateTime(now.year, now.month, now.day).difference(day).inDays <= 1;
  return (shown: shown, spoken: recent ? shown : spokenDate(date, lang));
}

/// "9 Artikel" / "1 Artikel".
String itemCount(BuildContext context, int n) => n == 1
    ? context.tr('hist_items_one')
    : context.tr('hist_items', params: {'n': '$n'});

/// One trip like a Wallet transaction (V4 `TripRow`): market as title,
/// list · date · items below, the amount right (or nothing), "ca. … gespart"
/// under it with offers. From AX1 on the tile goes and the amount moves
/// under the text.
class TripRow extends ConsumerWidget {
  const TripRow({
    super.key,
    required this.trip,
    required this.onTap,
    this.variant = TripRowVariant.full,
    this.showList = true,
    this.swipeActions = const [],
    this.menuItems = const [],
    this.onRetry,
  });

  final ShoppingHistory trip;
  final VoidCallback onTap;
  final TripRowVariant variant;

  /// Compact rows name the list only when trips come from several lists.
  final bool showList;

  /// Swipe towards the start ("Löschen"); also VoiceOver actions.
  final List<SwipeAction> swipeActions;

  /// Long press context menu (and VoiceOver actions).
  final List<AvoMenuEntry> menuItems;

  /// Tap on a "Nicht gespeichert" row.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final lang = Localizations.localeOf(context).languageCode;
    final now = ref.watch(historyClockProvider)();
    final me = ref.watch(authUserIdProvider);
    final status = ref.watch(
      tripHistoryProvider.select(
        (s) => s.failed.contains(trip.id)
            ? 1
            : (s.sending.contains(trip.id) ? 2 : 0),
      ),
    );
    final failed = status == 1;
    final sending = status == 2;
    final savings = ref.watch(tripSavingsCentsProvider(trip.id));
    final debt = variant == TripRowVariant.full
        ? ref.watch(tripDebtProvider(trip.id))
        : null;

    final store = tripStoreName(trip);
    final title = store ?? trip.listName;
    final date = tripDateTexts(context, trip.completedAt, now);
    final count = itemCount(context, trip.totalItems);
    final byOther = trip.completedBy != null && me != null && trip.completedBy != me;
    final otherName = trip.completedByName?.trim();
    final byLine = byOther
        ? context.tr(
            'hist_trip_by',
            params: {
              'name': otherName == null || otherName.isEmpty
                  ? context.tr('hist_member_unknown')
                  : otherName,
            },
          )
        : null;
    final String sub;
    final String spokenSub;
    if (variant == TripRowVariant.compact) {
      sub = showList ? '${date.shown} · ${trip.listName}' : date.shown;
      spokenSub = showList ? '${date.spoken}, ${trip.listName}' : date.spoken;
    } else {
      final parts = [if (store != null) trip.listName, date.shown, count, ?byLine];
      sub = parts.join(' · ');
      spokenSub = [
        if (store != null) trip.listName,
        date.spoken,
        count,
        ?byLine,
      ].join(', ');
    }
    final cents = trip.totalCostCents;
    final amount = cents == null || cents <= 0 ? null : formatEuroCents(cents, lang);
    final savingsText = savings == null
        ? null
        : context.tr(
            'hist_trip_savings',
            params: {'amount': formatEuroCents(savings, lang)},
          );
    final debtText = debt == null ? null : debtLine(context, debt);

    // VoiceOver: one sentence (§3.10).
    final spoken = [
      title,
      spokenSub,
      if (cents != null && cents > 0) spokenEuroCents(cents, lang),
      if (savings != null)
        context.tr(
          'hist_trip_savings_a11y',
          params: {'amount': spokenEuroCents(savings, lang)},
        ),
      if (debt != null) debtLine(context, debt, spoken: true),
      if (sending) context.tr('hist_row_sending_a11y'),
      if (failed) context.tr('hist_row_not_saved_a11y'),
    ].join(', ');

    final stacked = context.isAccessibilityText;
    final secondary = context.text(
      AvoTextStyle.subhead,
      color: colors.secondaryLabel,
    );
    // A row that can be sent again says so in words, not only to VoiceOver.
    final retryLine = failed && onRetry != null;
    final texts = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: context.text(AvoTextStyle.headline)),
        Text(sub, style: secondary),
        if (debtText != null)
          Text(debtText, style: context.text(AvoTextStyle.subhead)),
        if (retryLine)
          Text(
            context.tr('hist_row_retry'),
            style: context.text(
              AvoTextStyle.subhead,
              color: colors.destructive,
            ),
          ),
      ],
    );
    // The lines at the end, top to bottom: [TripRowLayout] aligns them to
    // the end beside the text and to the start below it.
    final lines = <Widget>[
      if (failed) ...[
        AvoIcon(
          AvoIcons.exclamationmarkCircle,
          size: _kFailIcon,
          color: colors.destructive,
        ),
        if (!retryLine)
          Text(
            context.tr('common_not_saved'),
            style: context.text(
              AvoTextStyle.footnote,
              color: colors.destructive,
            ),
          ),
      ] else if (amount != null || sending)
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (amount != null)
              Text(
                amount,
                style: context.text(AvoTextStyle.headline, tabular: true),
              ),
            if (sending) ...[
              const SizedBox(width: AvoSpacing.xs),
              AvoIcon(
                AvoIcons.sync,
                size: _kSyncIcon,
                color: colors.secondaryLabel,
              ),
            ],
          ],
        ),
      if (savingsText != null && !failed)
        Text(
          savingsText,
          style: context.text(
            AvoTextStyle.footnote,
            color: colors.tint,
            weight: FontWeight.w600,
          ),
        ),
    ];

    final body = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _kRowMin),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AvoSpacing.l,
          vertical: _kPadV,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!stacked) ...[
              StoreBadge(chainId: trip.storeChainId),
              const SizedBox(width: _kGap),
            ],
            // One layout pass places the amount; no text is measured in
            // build.
            Expanded(
              child: TripRowLayout(
                stacked: stacked,
                lines: lines,
                child: texts,
              ),
            ),
            const SizedBox(width: AvoSpacing.s),
            Padding(
              padding: const EdgeInsets.only(top: AvoSpacing.xs),
              child: AvoIcon(
                AvoIcons.chevronRight,
                size: AvoSpacing.l,
                color: colors.tertiaryLabel,
              ),
            ),
          ],
        ),
      ),
    );

    final tap = failed && onRetry != null ? onRetry! : onTap;
    // "Löschen" is in the menu too: VoiceOver lists it once.
    final actions = RowActions.semanticActionsOf(
      trailingActions: swipeActions,
      menuItems: menuItems,
    );
    // The pressed fill sits inside the swipe, so it runs edge to edge and
    // moves with the row.
    final row = RowActions(
      exposeSemantics: false,
      trailingActions: swipeActions,
      menuItems: menuItems,
      child: PressHighlight(
        onTap: tap,
        child: ExcludeSemantics(child: body),
      ),
    );
    return Semantics(
      container: true,
      button: true,
      label: spoken,
      hint: variant == TripRowVariant.compact
          ? context.tr('hist_open_trip_hint')
          : null,
      onTap: tap,
      customSemanticsActions: actions.isEmpty ? null : actions,
      child: row,
    );
  }
}

/// "Lena schuldet dir 21,40 €", "Du schuldest Lena 11,58 €", "2 schulden dir
/// 34,60 €"; [spoken] reads the amount as words.
String debtLine(BuildContext context, TripDebt debt, {bool spoken = false}) {
  final lang = Localizations.localeOf(context).languageCode;
  final amount = spoken
      ? spokenEuroCents(debt.cents, lang)
      : formatEuroCents(debt.cents, lang);
  final name = (debt.name ?? '').trim().isEmpty
      ? context.tr('hist_member_unknown')
      : debt.name!.trim();
  if (debt.owedToMe && debt.people > 1) {
    return context.tr(
      'hist_trip_owe_you_many',
      params: {'n': '${debt.people}', 'amount': amount},
    );
  }
  return context.tr(
    debt.owedToMe ? 'hist_trip_owes_you' : 'hist_trip_you_owe',
    params: {'name': name, 'amount': amount},
  );
}

/// The text column of a [TripRow] with its [lines] at the end (amount,
/// "ca. … gespart", the sync or error mark): beside the text, top aligned
/// and each line flush with the end, while the widest line takes at most
/// 45 % of the width; otherwise, and always when [stacked], below the text
/// and flush with the start. It decides from the laid-out lines, so no
/// build ever measures text.
class TripRowLayout extends MultiChildRenderObjectWidget {
  TripRowLayout({
    super.key,
    required Widget child,
    List<Widget> lines = const [],
    this.stacked = false,
  }) : super(children: [child, ...lines]);

  /// Always put the lines below (accessibility text sizes).
  final bool stacked;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderTripRowLayout(
    stacked: stacked,
    textDirection: Directionality.of(context),
  );

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderTripRowLayout)
      ..stacked = stacked
      ..textDirection = Directionality.of(context);
  }
}

class _TripRowParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderTripRowLayout extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _TripRowParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _TripRowParentData> {
  _RenderTripRowLayout({
    required bool stacked,
    required TextDirection textDirection,
  }) : _stacked = stacked,
       _textDirection = textDirection;

  // The gaps of the former Row and Column: 8 beside the text, 2 below it.
  static const double _gap = AvoSpacing.s;
  static const double _runGap = AvoSpacing.xxs;

  bool _stacked;
  set stacked(bool value) {
    if (value == _stacked) return;
    _stacked = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _TripRowParentData) {
      child.parentData = _TripRowParentData();
    }
  }

  List<RenderBox> get _lines {
    final out = <RenderBox>[];
    var child = firstChild == null ? null : childAfter(firstChild!);
    while (child != null) {
      out.add(child);
      child = childAfter(child);
    }
    return out;
  }

  bool _beside(double width, double linesWidth) =>
      !_stacked && linesWidth <= width * _kTrailingShare;

  /// The size and, in child order, the offset of every child.
  ({Size size, List<Offset> offsets}) _place(
    BoxConstraints constraints,
    ChildLayouter layoutChild,
  ) {
    final main = firstChild;
    if (main == null) return (size: constraints.smallest, offsets: const []);
    final width = constraints.maxWidth.isFinite
        ? constraints.maxWidth
        : computeMaxIntrinsicWidth(double.infinity);
    final rtl = _textDirection == TextDirection.rtl;
    final lineSizes = [
      for (final line in _lines)
        layoutChild(line, BoxConstraints(maxWidth: width)),
    ];
    final linesWidth = lineSizes.fold<double>(
      0,
      (a, s) => math.max(a, s.width),
    );
    final linesHeight = lineSizes.fold<double>(0, (a, s) => a + s.height);
    final offsets = <Offset>[];
    if (lineSizes.isEmpty || _beside(width, linesWidth)) {
      final gap = lineSizes.isEmpty ? 0.0 : _gap + linesWidth;
      final s = layoutChild(
        main,
        BoxConstraints(maxWidth: math.max(0, width - gap)),
      );
      final size = constraints.constrain(
        Size(width, math.max(s.height, linesHeight)),
      );
      offsets.add(Offset(rtl ? size.width - s.width : 0, 0));
      var y = 0.0;
      for (final l in lineSizes) {
        offsets.add(Offset(rtl ? 0 : size.width - l.width, y));
        y += l.height;
      }
      return (size: size, offsets: offsets);
    }
    final s = layoutChild(main, BoxConstraints(maxWidth: width));
    final size = constraints.constrain(
      Size(width, s.height + _runGap + linesHeight),
    );
    offsets.add(Offset(rtl ? size.width - s.width : 0, 0));
    var y = s.height + _runGap;
    for (final l in lineSizes) {
      offsets.add(Offset(rtl ? size.width - l.width : 0, y));
      y += l.height;
    }
    return (size: size, offsets: offsets);
  }

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      _place(constraints, ChildLayoutHelper.dryLayoutChild).size;

  @override
  void performLayout() {
    final placed = _place(constraints, ChildLayoutHelper.layoutChild);
    size = placed.size;
    var child = firstChild;
    var i = 0;
    while (child != null && i < placed.offsets.length) {
      (child.parentData! as _TripRowParentData).offset = placed.offsets[i];
      child = childAfter(child);
      i++;
    }
  }

  double _linesMaxWidth() => _lines.fold<double>(
    0,
    (a, l) => math.max(a, l.getMaxIntrinsicWidth(double.infinity)),
  );

  @override
  double computeMinIntrinsicWidth(double height) {
    var w = firstChild?.getMinIntrinsicWidth(height) ?? 0;
    for (final l in _lines) {
      w = math.max(w, l.getMinIntrinsicWidth(height));
    }
    return w;
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    final main = firstChild?.getMaxIntrinsicWidth(height) ?? 0;
    final lines = _linesMaxWidth();
    if (lines == 0) return main;
    // Stacked, the lines sit below the text: the wider of the two.
    return _stacked ? math.max(main, lines) : main + _gap + lines;
  }

  double _intrinsicHeight(
    double width,
    double Function(RenderBox box, double width) height,
  ) {
    final main = firstChild;
    if (main == null) return 0;
    final lines = _lines;
    if (lines.isEmpty) return height(main, width);
    final lw = math.min(_linesMaxWidth(), width);
    if (_beside(width, lw)) {
      final lh = lines.fold<double>(0, (a, l) => a + height(l, lw));
      return math.max(height(main, math.max(0, width - _gap - lw)), lh);
    }
    final lh = lines.fold<double>(0, (a, l) => a + height(l, width));
    return height(main, width) + _runGap + lh;
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      _intrinsicHeight(width, (box, w) => box.getMinIntrinsicHeight(w));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _intrinsicHeight(width, (box, w) => box.getMaxIntrinsicHeight(w));

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
