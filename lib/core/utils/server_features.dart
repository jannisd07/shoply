import 'package:supabase_flutter/supabase_flutter.dart';

/// Whether [error] says a server function is not there: `PGRST202` (not in
/// the PostgREST schema cache) or `42883` (undefined function), or the
/// matching message.
///
/// The app uses this to fall back to the pre-G8 way (read `users` directly,
/// join with select + insert) until the owner has applied the migration with
/// the new functions (`get_public_profiles`, `join_list_with_code`, see
/// docs/superpowers/specs/2026-12-13-server-rechte.md, decision 6). Every
/// other error, a refusal, a server fault or a network error included, is not
/// "missing" and must not be turned into a fallback.
bool isMissingServerFunction(Object error) {
  if (error is! PostgrestException) return false;
  if (error.code == 'PGRST202' || error.code == '42883') return true;
  return error.message.toLowerCase().contains('could not find the function');
}
