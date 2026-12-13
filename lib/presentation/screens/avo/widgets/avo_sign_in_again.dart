import 'package:flutter/widgets.dart';

import 'package:go_router/go_router.dart';

import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/data/services/claude_service.dart';
import 'package:shoply/data/services/supabase_service.dart';
import 'package:shoply/presentation/widgets/design/undo_toast.dart';
import 'package:shoply/routes/route_paths.dart';

/// "Neu anmelden" on an Avo card whose question failed with
/// `unauthorized` / `not_signed_in` (G12-B).
///
/// Renews the session first ([ClaudeService.renewSession]); the sign-in
/// route alone would lead a person who still has a local session straight
/// back to Home. Renewed (or offline): [onAskAgain] asks the same question
/// again, so the card then shows the answer or the offline state; without
/// it a toast says to ask again. Refused: gotrue has signed the person out
/// (nothing else is signed out or deleted here) and the sign-in opens.
Future<void> avoSignInAgain(
  BuildContext context, {
  VoidCallback? onAskAgain,
  Future<AvoSessionRenewal> Function()? renew,
}) async {
  final result =
      await (renew ??
          () => ClaudeService.renewSession(
            SupabaseService.instance.client.auth,
          ))();
  if (!context.mounted) return;
  switch (result) {
    case AvoSessionRenewal.renewed || AvoSessionRenewal.offline:
      if (onAskAgain != null) {
        onAskAgain();
      } else {
        AvoToast.show(context, message: context.tr('avo_session_renewed'));
      }
    case AvoSessionRenewal.signedOut:
      context.push(RoutePaths.login);
  }
}
