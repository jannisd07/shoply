// A stand-in host for the typed-offer API (G4, decision 6): what the add
// field's chip row builds from `offer_suggestions_bar.dart`, without the
// chip row itself (Teil A's `SuggestionChipRow`).
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:shoply/presentation/screens/lists/widgets/offer_suggestions_bar.dart';

/// The text of the stand-in postcode chip.
const String postcodeChipText = 'postcode-chip';

/// The badge of the "as typed" chip (tap adds, long press opens) and the
/// postcode chip, for [typed] in the add field of [listId]. Renders nothing
/// (zero size) when neither shows.
class TypedOfferProbe extends ConsumerWidget {
  const TypedOfferProbe({
    super.key,
    required this.listId,
    required this.typed,
    this.onAdded,
  });

  final String listId;
  final String typed;

  /// Called when the tapped offer was added (the host clears its field).
  final VoidCallback? onAdded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final match = typedOfferFor(ref, listId: listId, typed: typed);
    final hint = postcodeHintVisible(ref, listId, typed: typed);
    if (match == null && !hint) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (match != null)
          GestureDetector(
            onTap: () async {
              final added = await addTypedOffer(
                context,
                ref,
                listId: listId,
                match: match,
              );
              if (added) onAdded?.call();
            },
            onLongPress: () =>
                openTypedOffer(context, ref, listId: listId, match: match),
            child: Text(match.badge, semanticsLabel: match.semanticBadge),
          ),
        if (hint)
          GestureDetector(
            onTap: () => openPostcodeHint(context, ref),
            child: const Text(postcodeChipText),
          ),
      ],
    );
  }
}

/// [TypedOfferProbe] whose text follows [typed], in one provider scope (one
/// app session), like the add field while the person types.
class TypingProbe extends StatelessWidget {
  const TypingProbe({super.key, required this.listId, required this.typed});

  final String listId;
  final ValueListenable<String> typed;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: typed,
    builder: (context, text, _) => TypedOfferProbe(listId: listId, typed: text),
  );
}
