import 'package:flutter/foundation.dart';
import 'package:shoply/core/utils/server_features.dart';
import 'package:shoply/data/services/supabase_service.dart';

/// What the app may show of another person: name and picture, nothing else
/// (no e-mail, no allergies, no push token).
@immutable
class PublicProfile {
  const PublicProfile({required this.id, this.displayName, this.avatarUrl});

  final String id;

  /// Trimmed; null when the person has none, or when the server holds it
  /// back (a name that is an e-mail address, shown only to people who share
  /// a list with its owner).
  final String? displayName;
  final String? avatarUrl;

  @override
  bool operator ==(Object other) =>
      other is PublicProfile &&
      other.id == id &&
      other.displayName == displayName &&
      other.avatarUrl == avatarUrl;

  @override
  int get hashCode => Object.hash(id, displayName, avatarUrl);
}

/// Reads other people's [PublicProfile]s.
///
/// Once the G8 migration is applied, `users` only shows a person their own
/// row, so everyone else's name comes from the RPC `get_public_profiles`
/// (docs/superpowers/specs/2026-12-13-server-rechte.md, decision 4). Until
/// then the RPC does not exist (`PGRST202` / `42883`): the service remembers
/// that until the next app start and reads `users` directly, with only the
/// three public columns (decision 6). Any other error is thrown, never
/// turned into a fallback.
///
/// Nothing here logs ids or names.
class PublicProfileService {
  PublicProfileService({SupabaseService? supabase})
    : _supabase = supabase ?? SupabaseService.instance;

  static final PublicProfileService instance = PublicProfileService();

  /// IDs per request; the server accepts at most 200.
  static const int maxIdsPerCall = 100;

  final SupabaseService _supabase;

  /// Set when the RPC turned out to be missing; kept until the app restarts
  /// so no request is tried twice.
  bool _rpcMissing = false;

  /// The profiles of [ids] by id. Empty and repeated ids are dropped, nothing
  /// left means no request. People the server does not know or hides are not
  /// in the map.
  Future<Map<String, PublicProfile>> fetch(Iterable<String> ids) async {
    final wanted = <String>{
      for (final id in ids)
        if (id.trim().isNotEmpty) id.trim(),
    }.toList();
    final profiles = <String, PublicProfile>{};
    for (var i = 0; i < wanted.length; i += maxIdsPerCall) {
      final end = i + maxIdsPerCall < wanted.length
          ? i + maxIdsPerCall
          : wanted.length;
      for (final row in await _fetchChunk(wanted.sublist(i, end))) {
        final profile = _parse(row);
        if (profile != null) profiles[profile.id] = profile;
      }
    }
    return profiles;
  }

  /// The trimmed display name of [id]; null when unknown, empty or held back.
  Future<String?> displayName(String id) async =>
      (await fetch([id]))[id.trim()]?.displayName;

  Future<List<Map<String, dynamic>>> _fetchChunk(List<String> chunk) async {
    if (!_rpcMissing) {
      try {
        final answer = await _supabase.client.rpc<dynamic>(
          'get_public_profiles',
          params: {'p_ids': chunk},
        );
        if (answer == null) return const [];
        if (answer is! List) {
          throw StateError(
            'get_public_profiles answered ${answer.runtimeType}',
          );
        }
        return [
          for (final row in answer)
            if (row is Map) Map<String, dynamic>.from(row),
        ];
      } catch (e) {
        if (!isMissingServerFunction(e, function: 'get_public_profiles')) {
          rethrow;
        }
        _rpcMissing = true;
        debugPrint('⚠️ [PROFILES] get_public_profiles missing, reading users');
      }
    }
    // Before the migration: the public columns only, never more.
    final rows = await _supabase
        .from('users')
        .select('id, display_name, avatar_url')
        .inFilter('id', chunk);
    return (rows as List).cast<Map<String, dynamic>>();
  }

  static PublicProfile? _parse(Map<String, dynamic> row) {
    final id = row['id'];
    if (id is! String) return null;
    final name = row['display_name'];
    final avatar = row['avatar_url'];
    return PublicProfile(
      id: id,
      displayName: name is String && name.trim().isNotEmpty
          ? name.trim()
          : null,
      avatarUrl: avatar is String ? avatar : null,
    );
  }
}
