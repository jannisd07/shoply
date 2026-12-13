import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/core/utils/item_input_parser.dart';
import 'package:shoply/presentation/screens/lists/widgets/add_suggestions.dart';
import 'package:shoply/presentation/screens/lists/widgets/list_maybe_also.dart'
    show maybeAlsoHiddenProvider;
import 'package:shoply/presentation/widgets/design/add_item_accessory.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/avo_menu.dart';
import 'package:shoply/presentation/widgets/design/suggestion_chips.dart';
import 'package:shoply/presentation/widgets/slots/b_slots.dart';

/// One item a chip adds, already split into its parts: the host adds it as
/// it is and never parses [name] again ("Zwiebel, fein gehackt" stays one
/// item). [quantity] is always > 0.
typedef ComposerItem = ({
  String name,
  double quantity,
  String? unit,
  String? note,
});

/// The field gets the focus back after a route only when it lost it this
/// shortly before the route opened (the postcode chip or a chip's menu
/// closes the keyboard first, A-C4).
const Duration _refocusWindow = Duration(seconds: 1);

/// The add field of the list (D2 "Bottom-Accessory", Konzept 11 §2): Teil
/// A's [AddItemAccessory] with the sum of the saved prices at the end and
/// one row of glass suggestion chips directly above it (G4, spec
/// 2026-12-13-artikel-hinzufuegen §4). No mic until B's speech service
/// exists (owner 07.11.2026).
///
/// The chips show only while the field has the keyboard:
/// - empty field: the start suggestions (`startSuggestionsFor`); a tap adds
///   the name, a long press offers "Nicht mehr vorschlagen" (30 days).
/// - typing: chip 1 is exactly the typed text (tinted, same as Return; with
///   the price of a matching offer as a badge), then the postcode chip once
///   per app session, then up to two local completions ("2 Mil" →
///   "2 Milchreis").
///
/// Return, the plus circle and the typed chip without an offer hand the
/// typed text to [onSubmitted]; the screen parses it ("2 Milch", "Milch,
/// Eier") and clears the field. A start chip and a completion are not
/// typed text: they go to [onAddItem] as one item (a start chip's name with
/// quantity 1; a completion's name with the quantity, unit and note of what
/// was typed: "2 Tom" + "Tomaten, passiert" is 2 × "Tomaten, passiert").
/// The typed chip with an offer is added by Teil B; the field empties at
/// once and gets its text back only when nothing was added. Every chip tap
/// gives a light haptic; the keyboard stays. After a tap the chip row holds
/// still (the tapped chip shows a check) until the taps rest or the person
/// types, so quick taps add what the finger was on (decision 11). When a
/// route opened while the field had the keyboard (offer, region setting, a
/// chip's menu), the field gets the focus back on return, unless
/// [refocusAllowed] says no (the person closed the keyboard on purpose).
/// Never a fixed height: the accessory grows with Dynamic Type (A3).
class ListDetailComposer extends ConsumerStatefulWidget {
  const ListDetailComposer({
    super.key,
    required this.listId,
    required this.controller,
    required this.focusNode,
    required this.onSubmitted,
    this.onAddItem,
    this.totalText,
    this.refocusAllowed,
  });

  final String listId;
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onSubmitted;

  /// A start chip or a completion, as one item that must not be parsed
  /// again; the host clears the field. Null: their label goes to
  /// [onSubmitted] like typed text.
  final ValueChanged<ComposerItem>? onAddItem;

  /// "≈ 23,80 €", or null to show nothing.
  final String? totalText;

  /// Asked when the list's route comes back; false keeps the keyboard
  /// closed. Null always allows it.
  final bool Function()? refocusAllowed;

  @override
  ConsumerState<ListDetailComposer> createState() => _ListDetailComposerState();
}

class _ListDetailComposerState extends ConsumerState<ListDetailComposer> {
  bool _blank = true;
  bool _focused = false;

  bool? _routeCurrent;
  DateTime? _focusLostAt;
  bool _refocusOnReturn = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onText);
    widget.focusNode.addListener(_onFocus);
    _blank = widget.controller.text.trim().isEmpty;
    _focused = widget.focusNode.hasFocus;
  }

  @override
  void didUpdateWidget(covariant ListDetailComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onText);
      widget.controller.addListener(_onText);
      _blank = widget.controller.text.trim().isEmpty;
    }
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_onFocus);
      widget.focusNode.addListener(_onFocus);
      _focused = widget.focusNode.hasFocus;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Rebuilt when the route stops or starts being the current one.
    final current = ModalRoute.isCurrentOf(context) ?? true;
    final was = _routeCurrent;
    _routeCurrent = current;
    if (was == null || was == current) return;
    if (!current) {
      final lost = _focusLostAt;
      _refocusOnReturn =
          widget.focusNode.hasFocus ||
          (lost != null && DateTime.now().difference(lost) < _refocusWindow);
      return;
    }
    if (!_refocusOnReturn) return;
    _refocusOnReturn = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !(ModalRoute.isCurrentOf(context) ?? true)) return;
      if (widget.refocusAllowed?.call() ?? true) {
        widget.focusNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    widget.focusNode.removeListener(_onFocus);
    super.dispose();
  }

  void _onFocus() {
    final focused = widget.focusNode.hasFocus;
    if (!focused) _focusLostAt = DateTime.now();
    if (focused != _focused && mounted) setState(() => _focused = focused);
  }

  /// Only the switch between start and typing chips rebuilds the composer;
  /// the chips themselves follow every key in [_SuggestionChips].
  void _onText() {
    final blank = widget.controller.text.trim().isEmpty;
    if (blank != _blank && mounted) setState(() => _blank = blank);
  }

  /// The typed chip without an offer: added like Return (the screen parses
  /// the text and clears the field).
  void _submit(String text) {
    unawaited(AvoHaptics.light());
    widget.onSubmitted(text);
  }

  /// A start chip or a completion: [item] as it is ([label], the chip's
  /// text, to [ListDetailComposer.onSubmitted] when the host takes no
  /// items).
  void _addItem(ComposerItem item, String label) {
    unawaited(AvoHaptics.light());
    final add = widget.onAddItem;
    if (add != null) {
      add(item);
    } else {
      widget.onSubmitted(label);
    }
  }

  /// The typed chip with an offer: the field empties at once (the keyboard
  /// stays) and Teil B adds it; when nothing was added the text comes back,
  /// unless the person typed on meanwhile.
  Future<void> _addOffer(TypedOfferMatch match) async {
    unawaited(AvoHaptics.light());
    final controller = widget.controller;
    final text = controller.text;
    controller.clear();
    final added = await addTypedOffer(
      context,
      ref,
      listId: widget.listId,
      match: match,
    );
    if (added || !mounted || controller.text.isNotEmpty) return;
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _openOffer(TypedOfferMatch match) =>
      openTypedOffer(context, ref, listId: widget.listId, match: match);

  void _openPostcode() => openPostcodeHint(context, ref);

  /// Long press on a start chip: a pull-down menu at the finger with
  /// "Nicht mehr vorschlagen" (hidden for 30 days, like "Vielleicht auch").
  void _showHideMenu(String name, Rect anchor) {
    unawaited(
      showAvoMenu(
        context,
        anchorRect: anchor,
        items: [
          AvoMenuItem(
            label: context.tr('add_suggestion_hide'),
            icon: AvoIcons.eyeSlash,
            onSelected: () {
              if (!mounted) return;
              ref.read(maybeAlsoHiddenProvider.notifier).hide(name);
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final starts = _focused && _blank
        ? startSuggestionsFor(
            ref,
            widget.listId,
            defaults: defaultStartSuggestions(context),
          )
        : const <String>[];
    final showChips = _focused && (!_blank || starts.isNotEmpty);
    return AddItemAccessory(
      placeholder: context.tr('list_detail_add_placeholder'),
      semanticHint: context.tr('list_detail_add_hint'),
      controller: widget.controller,
      focusNode: widget.focusNode,
      onSubmitted: widget.onSubmitted,
      trailingText: widget.totalText,
      above: showChips
          ? _SuggestionChips(
              listId: widget.listId,
              controller: widget.controller,
              starts: starts,
              onSubmit: _submit,
              onAddItem: _addItem,
              onAddOffer: _addOffer,
              onOpenOffer: _openOffer,
              onPostcode: _openPostcode,
              onHideMenu: _showHideMenu,
            )
          : null,
    );
  }
}

/// The chip row above the capsule: [starts] while the field is empty, else
/// the typed text, the postcode chip and the completions. Rebuilds on every
/// key without rebuilding the capsule. All actions go to the composer, which
/// outlives this row (it goes when the keyboard closes).
class _SuggestionChips extends ConsumerStatefulWidget {
  const _SuggestionChips({
    required this.listId,
    required this.controller,
    required this.starts,
    required this.onSubmit,
    required this.onAddItem,
    required this.onAddOffer,
    required this.onOpenOffer,
    required this.onPostcode,
    required this.onHideMenu,
  });

  final String listId;
  final TextEditingController controller;
  final List<String> starts;
  final ValueChanged<String> onSubmit;
  final void Function(ComposerItem item, String label) onAddItem;
  final ValueChanged<TypedOfferMatch> onAddOffer;
  final ValueChanged<TypedOfferMatch> onOpenOffer;
  final VoidCallback onPostcode;
  final void Function(String name, Rect anchor) onHideMenu;

  @override
  ConsumerState<_SuggestionChips> createState() => _SuggestionChipsState();
}

/// Chip ids (`SuggestionChipData.id`): the typed text keeps one id for
/// every key, so its glass stays while typing; a suggested item is its
/// normalised name, so a press stays with the item when the chips change.
const String _typedChipId = 'typed';
const String _postcodeChipId = 'postcode';
String _itemChipId(String name) => 'item:${suggestionKey(name)}';

class _SuggestionChipsState extends ConsumerState<_SuggestionChips> {
  late String _text = widget.controller.text.trim();

  /// Counts the keys the person types (any new text that is not empty),
  /// not the field emptied by an add: a change ends the row's hold after a
  /// chip tap at once (decision 11).
  int _typing = 0;

  /// Where the finger is down (global), for the long-press menu; null for
  /// VoiceOver's long press, which then anchors at the row.
  Offset? _down;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onText);
  }

  @override
  void didUpdateWidget(covariant _SuggestionChips oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onText);
      widget.controller.addListener(_onText);
      _text = widget.controller.text.trim();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    super.dispose();
  }

  void _onText() {
    final text = widget.controller.text.trim();
    if (text == _text || !mounted) return;
    setState(() {
      if (text.isNotEmpty) _typing++;
      _text = text;
    });
  }

  Rect _anchor() {
    final down = _down;
    if (down != null) return Rect.fromCenter(center: down, width: 1, height: 1);
    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      return box.localToGlobal(Offset.zero) & box.size;
    }
    return Rect.zero;
  }

  String _addLabel(BuildContext context, String name) =>
      context.tr('add_suggestion_semantic', params: {'name': name});

  String _addedLabel(BuildContext context, String name) =>
      context.tr('list_add_chip_added', params: {'name': name});

  List<SuggestionChipData> _startChips(BuildContext context) => [
    for (final name in widget.starts)
      SuggestionChipData(
        id: _itemChipId(name),
        label: name,
        semanticLabel: _addLabel(context, name),
        addedSemanticLabel: _addedLabel(context, name),
        // The name exactly as shown, never parsed.
        onTap: () => widget.onAddItem((
          name: name,
          quantity: 1,
          unit: null,
          note: null,
        ), name),
        onLongPress: () => widget.onHideMenu(name, _anchor()),
        longPressLabel: context.tr('add_suggestion_hide'),
      ),
  ];

  List<SuggestionChipData> _typedChips(BuildContext context, String text) {
    final language = Localizations.localeOf(context).languageCode == 'de'
        ? 'de'
        : 'en';
    // Live text: the offer search waits for a typing pause itself and drops
    // stale answers, so a match always belongs to this text.
    final match = typedOfferFor(ref, listId: widget.listId, typed: text);
    final postcode = postcodeHintVisible(ref, widget.listId, typed: text);
    // Quantity, unit and note come from what was typed only; the completed
    // name is taken as it is ("Tomaten, passiert" is one item).
    final typedItem = parseSingleItem(text, lang: language);
    final completions = [
      for (final name in completionsFor(
        ref,
        widget.listId,
        text,
        languageCode: language,
      ))
        (
          label: applyCompletion(text, name, languageCode: language),
          item: (
            name: name.trim(),
            quantity: typedItem?.quantity ?? 1.0,
            unit: typedItem?.unit,
            note: typedItem?.note,
          ),
        ),
    ];
    return [
      // The typed text stays first while typing: nothing moves under the
      // finger. The badge lies on top of it.
      SuggestionChipData(
        id: _typedChipId,
        label: text,
        semanticLabel: _addLabel(context, text),
        addedSemanticLabel: _addedLabel(context, text),
        primary: true,
        badge: match?.badge,
        semanticBadge: match?.semanticBadge,
        onTap: match == null
            ? () => widget.onSubmit(text)
            : () => widget.onAddOffer(match),
        onLongPress: match == null ? null : () => widget.onOpenOffer(match),
        longPressLabel: match == null
            ? null
            : context.tr('add_suggestion_open_offer'),
      ),
      // Right after the typed chip, so it is never the one dropped for
      // lack of room: it shows only once per app session.
      if (postcode)
        // Opens the region setting, adds nothing: no added state.
        SuggestionChipData(
          id: _postcodeChipId,
          label: context.tr('add_suggestion_postcode'),
          semanticLabel: context.tr('add_suggestion_postcode'),
          icon: AvoIcons.location,
          onTap: widget.onPostcode,
        ),
      for (final completion in completions)
        if (completion.label != text)
          SuggestionChipData(
            id: _itemChipId(completion.item.name),
            label: completion.label,
            semanticLabel: _addLabel(context, completion.label),
            addedSemanticLabel: _addedLabel(context, completion.label),
            onTap: () => widget.onAddItem(completion.item, completion.label),
          ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final text = _text;
    final chips = text.isEmpty
        ? _startChips(context)
        : _typedChips(context, text);
    return Listener(
      onPointerDown: (event) => _down = event.position,
      onPointerUp: (_) => _down = null,
      onPointerCancel: (_) => _down = null,
      child: SuggestionChipRow(
        chips: chips,
        semanticLabel: context.tr('add_suggestions_label'),
        releaseKey: _typing,
      ),
    );
  }
}
