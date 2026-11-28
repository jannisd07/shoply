import 'package:flutter/widgets.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/data/services/trip_money_format.dart';
import 'package:shoply/presentation/screens/offers/widgets/offers_page.dart'
    show OffersFootnote;
import 'package:shoply/presentation/widgets/design/amount_field.dart';
import 'package:shoply/presentation/widgets/design/inset_section.dart';

const int _kAmountCheckCents = 100000; // "Stimmt der Betrag?" above 1.000 €

/// The white group of V6 and V7: "Gesamtbetrag" 15/20 in `secondaryLabel`,
/// under it the large [AmountField] (`numberXL`, left aligned), the trip as
/// the footnote. An invalid amount shows its sentence under the field.
class TripTotalGroup extends StatelessWidget {
  const TripTotalGroup({
    super.key,
    required this.label,
    required this.footer,
    required this.onInputChanged,
    this.initialCents,
    this.placeholder,
    this.errorText,
    this.focusNode,
  });

  /// "Gesamtbetrag"; with [placeholder] also what VoiceOver calls the field
  /// ("Gesamtbetrag, optional").
  final String label;

  /// "Wocheneinkauf · Lidl · Sa., 7. Nov."
  final String footer;
  final ValueChanged<AmountInput> onInputChanged;
  final int? initialCents;
  final String? placeholder;
  final String? errorText;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final hint = placeholder;
    return InsetSection(
      footer: footer,
      children: [
        Padding(
          padding: const EdgeInsets.all(AvoSpacing.l),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: Text(
                  label,
                  style: context.text(
                    AvoTextStyle.subhead,
                    color: context.colors.secondaryLabel,
                  ),
                ),
              ),
              AmountField(
                size: AmountFieldSize.large,
                initialCents: initialCents,
                placeholder: placeholder,
                semanticLabel: hint == null || hint.isEmpty
                    ? label
                    : '$label, $hint',
                errorText: errorText,
                focusNode: focusNode,
                onChanged: (_) {},
                onInputChanged: onInputChanged,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// "Stimmt der Betrag? 1.428,00 €" under an amount group (V1, V6): a quiet
/// check that never blocks, read by VoiceOver when it appears.
class AmountCheckNote extends StatelessWidget {
  const AmountCheckNote({super.key, required this.cents});

  final int cents;

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    return Semantics(
      liveRegion: true,
      container: true,
      child: OffersFootnote(
        context.tr(
          'hist_amount_check',
          params: {'amount': formatEuroCents(cents, lang)},
        ),
        top: AvoSpacing.s,
      ),
    );
  }
}

/// Whether [cents] is high enough for [AmountCheckNote] (above 1.000 €).
bool amountNeedsCheck(int? cents) =>
    cents != null && cents > _kAmountCheckCents;
