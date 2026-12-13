import 'package:supabase_flutter/supabase_flutter.dart';

/// Whether [error] says the server function [function] is not there.
///
/// `PGRST202` (PostgREST cannot find the function in its schema cache) is
/// always that. `42883` (undefined function) and the message "could not find
/// the function" only count when the message names [function]: a `42883`
/// raised *inside* an existing function (a trigger calling something that is
/// not there) is a server fault, not a missing migration, and must not send
/// the app down the old path.
///
/// The app uses this to fall back to the pre-G8 way (read `users` directly,
/// join with select + insert) until the owner has applied the migration with
/// the new functions (`get_public_profiles`, `join_list_with_code`, see
/// docs/superpowers/specs/2026-12-13-server-rechte.md, decision 6). Every
/// other error, a refusal, a server fault or a network error included, is not
/// "missing" and must not be turned into a fallback.
bool isMissingServerFunction(Object error, {required String function}) {
  if (error is! PostgrestException) return false;
  if (error.code == 'PGRST202') return true;
  final message = error.message.toLowerCase();
  if (!message.contains(function.toLowerCase())) return false;
  return error.code == '42883' ||
      message.contains('could not find the function');
}
