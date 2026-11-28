import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/presentation/providers/app_flags_provider.dart';
import 'package:shoply/presentation/providers/region_provider.dart';
import 'package:shoply/presentation/screens/offers/widgets/offers_page.dart';
import 'package:shoply/presentation/screens/offers/widgets/region_rows.dart';
import 'package:shoply/presentation/widgets/design/app_button.dart';
import 'package:shoply/presentation/widgets/design/confirm_dialog.dart';
import 'package:shoply/presentation/widgets/design/inset_section.dart';
import 'package:shoply/presentation/widgets/design/settings_rows.dart';
import 'package:shoply/presentation/widgets/design/status_row.dart';
import 'package:shoply/presentation/widgets/design/text_field_row.dart';
import 'package:shoply/presentation/widgets/design/undo_toast.dart';

/// Opens the iOS settings of the app (location denied); override in tests.
final openAppSettingsProvider = Provider<Future<void> Function()>(
  (ref) => () async {
    try {
      await Geolocator.openAppSettings();
    } catch (e) {
      debugPrint('⚠️ [LOCATION] Settings not opened: $e');
    }
  },
);

/// The error key of a typed zip code: none while empty, "5 Ziffern" once
/// the field was left with fewer, "kennen wir nicht" for zone 00 and 99999.
String? postcodeErrorKey(String text, {required bool left}) {
  if (text.isEmpty) return null;
  if (text.length < 5) return left ? 'offer_postcode_digits' : null;
  return isKnownZip(text) ? null : 'offer_postcode_unknown';
}

/// The neutral line under the field while one to four digits are typed and
/// no error shows yet: "Gib 5 Ziffern ein." says why "Fertig" still waits.
String? postcodeHintKey(String text, {required bool left}) =>
    text.isNotEmpty && text.length < 5 && !left ? 'offer_postcode_hint' : null;

/// How far from the leading edge a back swipe may start (UIKit's edge).
const double _kEdgeWidth = 20;

/// Past this share of the width (after momentum) a back swipe with an
/// unsaved change asks "Änderungen verwerfen?".
const double _kEdgeAskShare = 0.25;

/// The page gives way at most this far (rubber band) before it asks.
const double _kEdgeGive = 64;

/// The line under the field: "79098 · Freiburg im Breisgau" when the town
/// is known (from the location), else "PLZ 79098" (there is no zip table
/// yet, Lücke L10); null without five digits.
String? postcodePlace(BuildContext context, String zip, String? city) {
  if (!isKnownZip(zip)) return null;
  if (city != null && city.isNotEmpty) {
    return context.tr(
      'offer_postcode_place',
      params: {'postcode': zip, 'city': city},
    );
  }
  return context.tr('offer_postcode_place_fallback', params: {'postcode': zip});
}

/// "79098 Freiburg" or "79098".
String regionText(Region region) {
  final city = region.city;
  return city == null || city.isEmpty ? region.zip : '${region.zip} $city';
}

/// "Postleitzahl" (S11, `/settings/offers/region` in the Profil tab and
/// `/stores/region` full screen; "Standort" while the offers kill switch is
/// on). For which region should offers apply?
///
/// A sentence, "Standort verwenden" (asks the system once, finds the zip
/// code within 3 s and fills the field; saved only with "Fertig"), the
/// postcode field with the place, the hint "Gib 5 Ziffern ein." while
/// typing or the error below it, and "Postleitzahl entfernen" while one is
/// set (no question: an undo toast, the screen stays). "Fertig" is on for a
/// valid, changed region, saves it, shows "Postleitzahl: 79098 Freiburg ·
/// Widerrufen" and returns `true`. Leaving with an unsaved valid change
/// asks "Änderungen verwerfen?" (S16), from the back chevron and from a
/// swipe at the edge alike: the page follows the finger with resistance,
/// springs back and asks. The region is kept with the module off too; it
/// is core for market suggestions.
class RegionScreen extends ConsumerStatefulWidget {
  const RegionScreen({super.key, this.fullScreen = false});

  /// `/stores/region`: no tab bar. Pushed from the right like the settings
  /// page, so it has the back chevron too.
  final bool fullScreen;

  @override
  ConsumerState<RegionScreen> createState() => _RegionScreenState();
}

class _RegionScreenState extends ConsumerState<RegionScreen>
    with SingleTickerProviderStateMixin {
  final _field = TextEditingController();
  final _focus = FocusNode();

  /// How far the page follows a back swipe that has to ask first (points,
  /// rubber-banded); springs back to 0.
  late final AnimationController _edge;
  double _edgeRaw = 0;

  /// "Änderungen verwerfen?" is open: no second one.
  bool _asking = false;

  /// The region the screen opened with (filled once the region was read).
  Region? _initial;
  bool _filled = false;

  /// The field was left once: from then on "Gib alle 5 Ziffern ein."
  bool _left = false;

  bool _locating = false;
  LocateOutcome? _outcome;
  Region? _located;
  String? _lastError;

  @override
  void initState() {
    super.initState();
    _edge = AnimationController.unbounded(vsync: this);
    _focus.addListener(() {
      if (!_focus.hasFocus && _field.text.isNotEmpty && !_left) {
        setState(() => _left = true);
      }
    });
  }

  @override
  void dispose() {
    _edge.dispose();
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  bool get _rtl => Directionality.of(context) == TextDirection.rtl;

  // A back swipe while a change is open (the route's own swipe is off then,
  // `PopScope(canPop: false)`): the page gives way with resistance instead
  // of standing still, springs back and asks, as iOS does.

  void _onEdgeStart(DragStartDetails details) {
    _edge.stop();
    _edgeRaw = 0;
  }

  void _onEdgeUpdate(DragUpdateDetails details) {
    final dx = details.primaryDelta ?? 0;
    _edgeRaw = math.max(0.0, _edgeRaw + (_rtl ? -dx : dx));
    if (context.reduceMotion) return;
    _edge.value = AvoMotion.rubberBand(_edgeRaw, _kEdgeGive);
  }

  void _onEdgeEnd(DragEndDetails details) {
    final velocity = (details.primaryVelocity ?? 0) * (_rtl ? -1 : 1);
    final projected = _edgeRaw + AvoMotion.project(velocity);
    _edgeRaw = 0;
    if (context.reduceMotion) {
      _edge.value = 0;
    } else {
      _edge.animateWith(
        SpringSimulation(AvoMotion.fling, _edge.value, 0, 0, snapToEnd: true),
      );
    }
    if (projected > MediaQuery.sizeOf(context).width * _kEdgeAskShare) {
      unawaited(_leave());
    }
  }

  void _onEdgeCancel() {
    _edgeRaw = 0;
    if (context.reduceMotion) {
      _edge.value = 0;
    } else {
      _edge.animateWith(
        SpringSimulation(AvoMotion.fling, _edge.value, 0, 0, snapToEnd: true),
      );
    }
  }

  /// What "Fertig" would save; null while the field is not a known zip.
  Region? get _draft {
    final text = _field.text;
    if (!isKnownZip(text)) return null;
    final located = _located;
    if (located != null && located.zip == text) return located;
    final initial = _initial;
    return Region(
      zip: text,
      city: initial != null && initial.zip == text ? initial.city : null,
      source: RegionSource.manual,
    );
  }

  bool get _dirty {
    final draft = _draft;
    return draft != null && draft.zip != ref.read(regionProvider)?.zip;
  }

  Future<void> _locate() async {
    setState(() {
      _locating = true;
      _outcome = null;
    });
    final result = await ref.read(regionControllerProvider.notifier).locate();
    if (!mounted) return;
    setState(() {
      _locating = false;
      _outcome = result.outcome;
      final region = result.region;
      if (result.outcome == LocateOutcome.found && region != null) {
        _located = region;
        _field.text = region.zip;
        _left = true;
      }
    });
    if (result.outcome == LocateOutcome.found && result.region != null) {
      _announce(
        context
            .tr(
              'offer_use_location_current',
              params: {
                'postcode': result.region!.zip,
                'city': result.region!.city ?? '',
              },
            )
            .trim(),
      );
    }
  }

  void _announce(String message) {
    final view = View.maybeOf(context);
    if (view == null) return;
    unawaited(
      SemanticsService.sendAnnouncement(
        view,
        message,
        Directionality.of(context),
      ),
    );
  }

  BuildContext get _toastContext =>
      Navigator.of(context, rootNavigator: true).context;

  Future<void> _save() async {
    final draft = _draft;
    if (draft == null) return;
    final controller = ref.read(regionControllerProvider.notifier);
    final previous = ref.read(regionProvider);
    final toastContext = _toastContext;
    AvoToast.show(
      toastContext,
      message: toastContext
          .tr(
            'offer_toast_region_set',
            params: {'postcode': draft.zip, 'city': draft.city ?? ''},
          )
          .trim(),
      actionLabel: toastContext.tr('common_undo'),
      onAction: () => unawaited(
        previous == null
            ? controller.remove()
            : controller.saveRegion(previous),
      ),
    );
    _announce(
      context
          .tr(
            'offer_toast_region_set',
            params: {'postcode': draft.zip, 'city': draft.city ?? ''},
          )
          .trim(),
    );
    unawaited(_quietly(controller.saveRegion(draft)));
    _initial = draft;
    if (context.canPop()) context.pop(true);
  }

  Future<void> _quietly(Future<void> write) async {
    try {
      await write;
    } catch (e) {
      debugPrint('❌ [OFFERS] Region not saved: $e');
      unawaited(AvoHaptics.error());
    }
  }

  void _remove() {
    final controller = ref.read(regionControllerProvider.notifier);
    final previous = ref.read(regionProvider);
    if (previous == null) return;
    setState(() {
      _field.clear();
      _located = null;
      _outcome = null;
      _left = false;
      _initial = null;
    });
    unawaited(_quietly(controller.remove()));
    AvoToast.show(
      _toastContext,
      message: context.tr('offer_toast_region_removed'),
      actionLabel: context.tr('common_undo'),
      onAction: () => unawaited(controller.saveRegion(previous)),
    );
  }

  Future<void> _leave() async {
    if (!_dirty) {
      if (context.canPop()) context.pop(false);
      return;
    }
    if (_asking) return;
    _asking = true;
    final bool discard;
    try {
      discard = await showAvoConfirm(
        context,
        title: context.tr('common_discard_changes_title'),
        confirmLabel: context.tr('common_discard'),
        cancelLabel: context.tr('common_keep_editing'),
      );
    } finally {
      _asking = false;
    }
    if (discard && mounted && context.canPop()) context.pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final stores = !ref.watch(offersRemoteEnabledProvider);
    final loaded = ref.watch(regionLoadedProvider);
    final current = ref.watch(regionProvider);
    if (loaded && !_filled) {
      _filled = true;
      _initial = current;
      if (current != null && _field.text.isEmpty) _field.text = current.zip;
    }

    final text = _field.text;
    final errorKey = postcodeErrorKey(text, left: _left);
    final error = errorKey == null ? null : context.tr(errorKey);
    if (error != null && error != _lastError) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _announce(error);
      });
    }
    _lastError = error;
    final draft = _draft;
    final hintKey = error == null ? postcodeHintKey(text, left: _left) : null;
    final place = error != null
        ? null
        : hintKey != null
        ? context.tr(hintKey)
        : postcodePlace(context, text, draft?.city);
    final dirty = draft != null && draft.zip != current?.zip;

    final known = _located ?? current;
    final locationSub = known != null && known.source == RegionSource.gps
        ? context
              .tr(
                'offer_use_location_current',
                params: {'postcode': known.zip, 'city': known.city ?? ''},
              )
              .trim()
        : context.tr('offer_use_location_sub');

    final Widget locationRow = _outcome == LocateOutcome.denied
        ? Padding(
            padding: const EdgeInsets.symmetric(vertical: AvoSpacing.s),
            child: StatusRow(
              kind: StatusKind.permission,
              text: context.tr('offer_location_off'),
              actionLabel: context.tr('settings'),
              onAction: () => unawaited(ref.read(openAppSettingsProvider)()),
            ),
          )
        : UseLocationRow(
            title: context.tr('offer_use_location'),
            subtitle: locationSub,
            locating: _locating,
            locatingLabel: context.tr('offer_locating_a11y'),
            onTap: () => unawaited(_locate()),
          );

    final children = <Widget>[
      OffersLead(
        context.tr(stores ? 'offer_region_intro_stores' : 'offer_region_intro'),
        style: AvoTextStyle.body,
        top: 0,
      ),
      const SizedBox(height: AvoSpacing.section),
      InsetSection(children: [locationRow]),
      if (_outcome == LocateOutcome.unavailable)
        Padding(
          padding: const EdgeInsets.only(top: AvoSpacing.s),
          child: StatusRow(
            kind: StatusKind.sectionError,
            text: context.tr('offer_location_unavailable'),
          ),
        ),
      if (_outcome == LocateOutcome.abroad)
        OffersFootnote(
          context.tr(
            stores ? 'offer_location_abroad_stores' : 'offer_location_abroad',
          ),
        ),
      const SizedBox(height: AvoSpacing.section),
      InsetSection(
        children: [
          TextFieldRow(
            controller: _field,
            focusNode: _focus,
            label: context.tr('offer_postcode_label'),
            placeholder: context.tr(
              'offer_postcode_placeholder',
              params: {'example': '79098'},
            ),
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            autofillHints: const [AutofillHints.postalCode],
            inputFormatters: postcodeInputFormatters,
            autocorrect: false,
            errorText: error,
            hintText: place,
            onChanged: (_) => setState(() {}),
            onSubmitted: dirty ? (_) => unawaited(_save()) : null,
          ),
        ],
      ),
      if (current != null) ...[
        const SizedBox(height: AvoSpacing.section),
        InsetSection(
          children: [
            DestructiveRow(
              title: context.tr('offer_region_remove'),
              onTap: _remove,
            ),
          ],
        ),
      ],
    ];

    final page = ColoredBox(
      color: colors.background,
      child: OffersPage(
        title: context.tr(
          stores ? 'offer_region_title_stores' : 'offer_region_title',
        ),
        largeTitle: false,
        bottom: widget.fullScreen
            ? OffersPageBottom.safeArea
            : OffersPageBottom.tabBar,
        onBack: () => unawaited(_leave()),
        trailing: [
          AppButton.primary(
            label: context.tr('done'),
            floating: true,
            onPressed: dirty ? () => unawaited(_save()) : null,
          ),
        ],
        children: children,
      ),
    );

    return PopScope(
      canPop: !dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_leave());
      },
      // One structure whether or not a change is open, so the field keeps
      // its focus when the fifth digit makes the change valid.
      child: Stack(
        fit: StackFit.expand,
        children: [
          // What shows where the page gives way: the same background.
          ColoredBox(color: colors.background),
          AnimatedBuilder(
            animation: _edge,
            builder: (context, child) => Transform.translate(
              offset: Offset(_rtl ? -_edge.value : _edge.value, 0),
              child: child,
            ),
            child: page,
          ),
          PositionedDirectional(
            start: 0,
            top: 0,
            bottom: 0,
            width: _kEdgeWidth,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              excludeFromSemantics: true,
              onHorizontalDragStart: dirty ? _onEdgeStart : null,
              onHorizontalDragUpdate: dirty ? _onEdgeUpdate : null,
              onHorizontalDragEnd: dirty ? _onEdgeEnd : null,
              onHorizontalDragCancel: dirty ? _onEdgeCancel : null,
            ),
          ),
        ],
      ),
    );
  }
}
