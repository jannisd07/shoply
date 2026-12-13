import 'dart:async';

import 'package:flutter/cupertino.dart';

import 'package:shoply/core/constants/app_brand.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/data/services/avo_assistant_service.dart';
import 'package:shoply/presentation/screens/avo/avo_chat.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_card_scope.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_confirm_card.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_record_sections.dart';
import 'package:shoply/presentation/screens/avo/widgets/avo_result_card.dart';
import 'package:shoply/presentation/widgets/design/avo_icons.dart';
import 'package:shoply/presentation/widgets/design/pro_gate.dart';
import 'package:shoply/routes/app_destinations.dart';
import 'package:shoply/routes/route_paths.dart';

// Kap. 5.7: settings, modules, the app.

/// Removing an allergy (Kap. 6.5, the safety variant with the warning
/// symbol) or a diet (the neutral confirm card): only "Entfernen" removes
/// it, then the result with "Widerrufen".
class AvoRemovalSection extends StatelessWidget {
  const AvoRemovalSection({
    super.key,
    required this.payload,
    required this.scope,
    required this.card,
  });

  final AvoWidgetPayload payload;
  final AvoCardScope scope;
  final AvoRemovalCard card;

  @override
  Widget build(BuildContext context) {
    final chat = scope.chat;
    final phase = chat.confirmPhaseOf(payload);
    if (phase == AvoConfirmPhase.deleted && chat.recordOf(payload) != null) {
      return AvoRecordSection(payload: payload, scope: scope);
    }
    final p = card.diet ? {'diet': card.entry} : {'allergen': card.entry};
    return AvoConfirmCard(
      safety: !card.diet,
      title: context.tr(
        card.diet ? 'avo_confirm_diet_title' : 'avo_confirm_allergy_title',
        params: p,
      ),
      body: context.tr(
        card.diet ? 'avo_confirm_diet_body' : 'avo_confirm_allergy_body',
        params: p,
      ),
      confirmLabel: context.tr('avo_remove'),
      workingLabel: context.tr('avo_removing'),
      doneText: context.tr(
        card.diet ? 'avo_rec_diet_removed' : 'avo_rec_allergy_removed',
        params: p,
      ),
      cancelledText: context.tr('avo_not_removed'),
      phase: phase,
      offline: scope.offline,
      firstShow: chat.firstShowOf(payload),
      onConfirm: () => chat.removeEntry(payload),
      onCancel: () => chat.cancelDelete(payload),
    );
  }
}

/// `update_setting` that did not work.
AvoResultSection avoSettingFailedSection(
  BuildContext context,
  AvoSettingFailedCard card,
) => AvoResultSection(
  title: context.tr(
    'avo_setting_failed',
    params: {'setting': avoSettingName(context, card.key)},
  ),
  leading: AvoSymbolTile(
    neutral: true,
    icon: AvoIcon(
      AvoIcons.exclamationmarkCircle,
      color: context.colors.destructive,
    ),
  ),
);

/// The name of a setting key ("Darstellung", "Allergien").
String avoSettingName(BuildContext context, String key) =>
    context.tr(switch (key) {
      'theme_mode' => 'avo_set_appearance',
      'language' => 'avo_set_language',
      'notifications' => 'avo_set_notifications',
      'zip_code' => 'offer_region_title',
      'age' => 'avo_set_age',
      'gender' => 'avo_set_gender',
      'height_cm' => 'avo_set_height',
      'allergies_add' || 'allergies_remove' => 'avo_set_allergies',
      'diet_add' || 'diet_remove' => 'avo_set_diet',
      'display_name' || 'name' => 'avo_set_name',
      _ => 'avo_set_generic',
    });

/// `get_app_info`: a row to the Pro page (Avo's text says the rest; prices
/// come from the App Store). No Pro hint beyond what was asked.
AvoResultSection avoAppInfoSection(BuildContext context, AvoAppInfoCard card) {
  // The paywall grows out of this row (or the tap), A9b-2.
  void open() => unawaited(ProGate.openPaywall(context));
  return AvoResultSection(
    title: AppBrand.proName,
    subtitle: card.isPro ? context.tr('avo_app_info_have') : null,
    leading: const AvoSymbolTile(icon: AvoIcon(AvoIcons.sparkle)),
    onOpen: open,
    actions: [AvoCardAction(label: context.tr('avo_view'), onPressed: open)],
  );
}

/// `show_settings_link`: "Konto löschen / Das machst du am besten selbst
/// unter Konto." with a button to the page (Kap. 5.7). Opening it switches
/// to the Profil tab; nothing changes before the person acts there.
AvoResultSection avoSettingsLinkSection(
  BuildContext context,
  AvoSettingsLink page,
) {
  final (titleKey, noteKey, route) = switch (page) {
    AvoSettingsLink.account => (
      'avo_link_account',
      'avo_link_account_note',
      RoutePaths.settingsAccount,
    ),
    AvoSettingsLink.accountDelete => (
      'avo_link_account_delete',
      'avo_link_self_note',
      RoutePaths.settingsAccountDelete,
    ),
  };
  void open() => openAppDestination(context, route);
  return AvoResultSection(
    title: context.tr(titleKey),
    subtitle: context.tr(noteKey),
    leading: const AvoSymbolTile(
      neutral: true,
      icon: AvoIcon(AvoIcons.personCircle),
    ),
    onOpen: open,
    actions: [
      AvoCardAction(label: context.tr('avo_link_open'), onPressed: open),
    ],
  );
}
