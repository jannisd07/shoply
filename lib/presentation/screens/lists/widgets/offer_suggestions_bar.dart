/// The offer for the text typed in a list's add field (S6, G4 decision 6):
/// no offer rows any more. When the list's market has an offer for exactly
/// what is typed, the "as typed" suggestion chip carries its price as a
/// small badge ("0,79 €"); a tap adds the item with that offer, a long press
/// opens the offer. Without a postcode a last chip asks for one, once per
/// app session.
///
/// All of it is synchronous and read in the host's `build` (the offers
/// source answers later through its provider), so typing never waits.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:shoply/core/localization/app_translations.dart';
import 'package:shoply/core/utils/item_input_parser.dart';
import 'package:shoply/data/models/store_offer.dart';
import 'package:shoply/data/services/ai_categorization_service.dart';
import 'package:shoply/data/services/recipe_offer_service.dart';
import 'package:shoply/presentation/providers/offer_display_prefs_provider.dart';
import 'package:shoply/presentation/providers/price_comparison_provider.dart';
import 'package:shoply/presentation/providers/store_for_list_provider.dart';
import 'package:shoply/presentation/screens/offers/offer_actions.dart';
import 'package:shoply/presentation/screens/offers/offer_paths.dart';
import 'package:shoply/presentation/screens/offers/offer_text.dart';
import 'package:shoply/presentation/screens/offers/widgets/postcode_hint.dart';
import 'package:shoply/presentation/state/language_provider.dart';

/// The category of a typed item, for the symbol of offer rows (offer
/// screens, Avo): the local, synchronous answer of the categorizer (never
/// Claude); override in tests.
final offerCategoryOfProvider = Provider<String Function(String name)>(
  (ref) => (name) {
    try {
      return AiCategorizationService.instance.categorizeLocal(name);
    } catch (e) {
      debugPrint('⚠️ [OFFERS] No category for an offer row: $e');
      return 'other';
    }
  },
);

/// The offer of the list's market for what is typed in its add field, with
/// what the item would be added as.
@immutable
class TypedOfferMatch {
  const TypedOfferMatch({
    required this.offer,
    required this.name,
    required this.quantity,
    required this.unit,
    required this.badge,
    required this.semanticBadge,
  });

  /// The best exact offer of the list's market (never a broad match).
  final StoreOffer offer;

  /// The item name as typed, without quantity and unit ("2 Milch" →
  /// "Milch"); the item keeps this name, not the product's.
  final String name;

  /// The typed quantity; 1 when none was typed.
  final double quantity;

  /// The typed unit id (`g`, `l`, `pack`, …); null means pieces.
  final String? unit;

  /// The price as shown on the chip: "0,79 €" in German, "€0.79" in English.
  final String badge;

  /// The badge as VoiceOver says it: "im Angebot 0,79 Euro laut Händler".
  final String semanticBadge;

  @override
  bool operator ==(Object other) =>
      other is TypedOfferMatch &&
      other.offer.id == offer.id &&
      other.offer.price == offer.price &&
      other.name == name &&
      other.quantity == quantity &&
      other.unit == unit &&
      other.badge == badge &&
      other.semanticBadge == semanticBadge;

  @override
  int get hashCode =>
      Object.hash(offer.id, offer.price, name, quantity, unit, badge);
}

/// The offer for [typed] in the add field of [listId], or null.
///
/// Call it from the host's `build` with the live text: it watches the offer
/// providers and returns at once what they know (`valueOrNull`), so typing
/// never waits. The search behind it waits for a typing pause of its own
/// ([offerSearchDebounce], 300 ms) and is dropped when the text changes
/// meanwhile, so the host needs no debounce for it; a debounced text only
/// adds that delay again.
///
/// Null while "Vorschläge beim Tippen" is off or offers are unavailable on
/// [listId] (module, kill switch, hidden list, no region; nothing is asked
/// then), for a name under two characters, without a confirmed market,
/// while the search runs, without a hit, and when the market only has a
/// similar product (broad match) or offers that do not contain the name.
TypedOfferMatch? typedOfferFor(
  WidgetRef ref, {
  required String listId,
  required String typed,
}) {
  final visible = ref.watch(
    offerSurfaceVisibleProvider((
      surface: OfferSurface.typingSuggestions,
      listId: listId,
    )),
  );
  if (!visible) return null;
  final lang = _languageOf(ref);
  final parsed = parseSingleItem(typed, lang: lang);
  final name = (parsed?.name ?? typed).trim();
  if (name.length < 2) return null;
  if (ref.watch(storeForListProvider(listId)) == null) return null;

  final offers = ref
      .watch(offerSuggestionsProvider((listId: listId, query: name)))
      .valueOrNull;
  final offer = _bestOffer(name, offers ?? const []);
  if (offer == null) return null;
  return TypedOfferMatch(
    offer: offer,
    name: name,
    quantity: parsed?.quantity ?? 1,
    unit: parsed?.unit,
    badge: formatEuro(offer.price, lang),
    semanticBadge: AppTranslations.get(
      'offer_badge_a11y',
      lang,
      params: {'price': spokenEuro(offer.price, lang)},
    ),
  );
}

/// The first offer, in the source's order (relevance), that is an exact hit
/// and whose product contains [name] (the rule of the list items' offers);
/// never chosen by price.
StoreOffer? _bestOffer(String name, List<StoreOffer> offers) {
  for (final offer in offers) {
    if (offer.isBroadMatch) continue;
    if (RecipeOfferService.isRelevantMatch(name, offer)) return offer;
  }
  return null;
}

/// Puts [match] on [listId] under the typed name, quantity and unit with
/// the offer's price, or attaches the offer to an open item of that name
/// (`addOfferToList`: toast with undo, VoiceOver, double taps ignored).
/// Completes once saved: true when added, false when nothing was added
/// (failed, undone, or already being added); the host then keeps the text.
Future<bool> addTypedOffer(
  BuildContext context,
  WidgetRef ref, {
  required String listId,
  required TypedOfferMatch match,
}) => addOfferToList(
  context,
  listId: listId,
  name: match.name,
  offer: match.offer,
  quantity: match.quantity,
  unit: match.unit,
);

/// Opens the offer of [match] to put it on [listId] ("Auf die Liste" under
/// the typed name), as a full screen.
void openTypedOffer(
  BuildContext context,
  WidgetRef ref, {
  required String listId,
  required TypedOfferMatch match,
}) {
  rememberOffer(context, match.offer);
  context.push(
    offerDetailLocation(
      match.offer.id,
      listId: listId,
      mode: OfferDetailMode.add,
      name: match.name,
    ),
  );
}

/// Whether the add field of [listId] shows the postcode chip: offers would
/// show there but no postcode is set (`offerPostcodeHintProvider`), and the
/// chip has not been up before in this app session.
///
/// Call it from `build` while the person types. The chip stays for as long
/// as the host keeps asking (one typing stretch); once the host stops asking
/// (field emptied, composer closed) or [openPostcodeHint] ran, it is gone
/// for the rest of the session. With [typed] it also answers false for a
/// name under two characters, which ends the stretch like before.
bool postcodeHintVisible(WidgetRef ref, String listId, {String? typed}) {
  final eligible = ref.watch(
    offerPostcodeHintProvider((
      surface: OfferSurface.typingSuggestions,
      listId: listId,
    )),
  );
  if (!eligible) return false;
  if (typed != null) {
    final name = (parseSingleItem(typed, lang: _languageOf(ref))?.name ?? '')
        .trim();
    if (name.length < 2) return false;
  }
  return ref.watch(_postcodeHintStretchProvider);
}

/// The postcode chip's tap: the chip goes for the rest of the session, the
/// keyboard closes and the region setting opens (the host puts the focus
/// back when it returns).
void openPostcodeHint(BuildContext context, WidgetRef ref) {
  FocusManager.instance.primaryFocus?.unfocus();
  unawaited(openRegionFromList(context, from: RegionOrigin.panel));
  ref.read(_postcodeHintSessionProvider).shown = true;
  ref.invalidate(_postcodeHintStretchProvider);
}

/// Whether the postcode chip was up in this app session (one per
/// `ProviderScope`).
class _PostcodeHintSession {
  bool shown = false;
}

final _postcodeHintSessionProvider = Provider<_PostcodeHintSession>(
  (ref) => _PostcodeHintSession(),
);

/// One stretch of the postcode chip, from the first `build` that asks until
/// nobody asks any more: decided once at its start (shows unless it was up
/// before in this session), and from then on the chip counts as shown.
final _postcodeHintStretchProvider = Provider.autoDispose<bool>((ref) {
  final session = ref.watch(_postcodeHintSessionProvider);
  final shows = !session.shown;
  session.shown = true;
  return shows;
});

/// 'de' or 'en' for the texts of a match: the locale of the asking widget
/// (a Consumer's [WidgetRef] is its element), else the app language.
String _languageOf(WidgetRef ref) {
  if (ref is BuildContext) return offerLanguageOf(ref as BuildContext);
  return ref.watch(languageProvider) == 'de' ? 'de' : 'en';
}
