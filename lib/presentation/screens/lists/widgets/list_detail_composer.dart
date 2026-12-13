import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/presentation/screens/lists/widgets/add_suggestions.dart';
import 'package:shoply/presentation/screens/lists/widgets/list_maybe_also.dart'
    show maybeAlsoHiddenProvider;
import 'package:shoply/presentation/widgets/design/add_item_accessory.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/avo_menu.dart';
import 'package:shoply/presentation/widgets/design/suggestion_chips.dart';
import 'package:shoply/presentation/widgets/slots/b_slots.dart';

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
/// Return, the plus circle, a start chip, the typed chip without an offer
/// and a completion hand their text to [onSubmitted]; the screen parses it
/// ("2 Milch", "Milch, Eier") and clears the field. The typed chip with an
/// offer is added by Teil B, then the field is cleared here. Every chip tap
/// gives a light haptic; the keyboard stays. When a route opened while the
/// field had the keyboard (offer, region setting, a chip's menu), the field
/// gets the focus back on return, unless [refocusAllowed] says no (the
/// person closed the keyboard on purpose). Never a fixed height: the
/// accessory grows with Dynamic Type (A3).
class ListDetailComposer extends ConsumerStatefulWidget {
  const ListDetailComposer({
    super.key,
    required this.listId,
    required this.controller,
    required this.focusNode,
    required this.onSubmitted,
    this.totalText,
    this.refocusAllowed,
  });

  final String listId;
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onSubmitted;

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

  /// A start chip, the typed chip without an offer or a completion: added
  /// like Return (the screen clears the field).
  void _submit(String text) {
    unawaited(AvoHaptics.light());
    widget.onSubmitted(text);
  }

  /// The typed chip with an offer: Teil B adds it, then the field empties,
  /// unless the person typed on meanwhile.
  Future<void> _addOffer(TypedOfferMatch match, String typed) async {
    unawaited(AvoHaptics.light());
    final added = await addTypedOffer(
      context,
      ref,
      listId: widget.listId,
      match: match,
    );
    if (!added || !mounted) return;
    if (widget.controller.text.trim() == typed) widget.controller.clear();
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
    required this.onAddOffer,
    required this.onOpenOffer,
    required this.onPostcode,
    required this.onHideMenu,
  });

  final String listId;
  final TextEditingController controller;
  final List<String> starts;
  final ValueChanged<String> onSubmit;
  final void Function(TypedOfferMatch match, String typed) onAddOffer;
  final ValueChanged<TypedOfferMatch> onOpenOffer;
  final VoidCallback onPostcode;
  final void Function(String name, Rect anchor) onHideMenu;

  @override
  ConsumerState<_SuggestionChips> createState() => _SuggestionChipsState();
}

class _SuggestionChipsState extends ConsumerState<_SuggestionChips> {
  late String _text = widget.controller.text.trim();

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
    if (text != _text && mounted) setState(() => _text = text);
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

  List<SuggestionChipData> _startChips(BuildContext context) => [
    for (final name in widget.starts)
      SuggestionChipData(
        label: name,
        semanticLabel: _addLabel(context, name),
        onTap: () => widget.onSubmit(name),
        onLongPress: () => widget.onHideMenu(name, _anchor()),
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
    final completions = [
      for (final name in completionsFor(
        ref,
        widget.listId,
        text,
        languageCode: language,
      ))
        applyCompletion(text, name, languageCode: language),
    ];
    return [
      // Slot 0 stays the typed text while typing: nothing moves under the
      // finger. The badge lies on top of it.
      SuggestionChipData(
        label: text,
        semanticLabel: _addLabel(context, text),
        primary: true,
        badge: match?.badge,
        semanticBadge: match?.semanticBadge,
        onTap: match == null
            ? () => widget.onSubmit(text)
            : () => widget.onAddOffer(match, text),
        onLongPress: match == null ? null : () => widget.onOpenOffer(match),
      ),
      // Right after the typed chip, so it is never the one dropped for
      // lack of room: it shows only once per app session.
      if (postcode)
        SuggestionChipData(
          label: context.tr('add_suggestion_postcode'),
          semanticLabel: context.tr('add_suggestion_postcode'),
          icon: AvoIcons.location,
          onTap: widget.onPostcode,
        ),
      for (final completion in completions)
        if (completion != text)
          SuggestionChipData(
            label: completion,
            semanticLabel: _addLabel(context, completion),
            onTap: () => widget.onSubmit(completion),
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
      ),
    );
  }
}
