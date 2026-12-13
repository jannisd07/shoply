import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shoply/core/constants/app_config.dart';
import 'package:shoply/core/localization/app_translations.dart';
import 'package:shoply/core/utils/server_features.dart';
import 'package:shoply/core/utils/share_code.dart';
import 'package:shoply/data/models/shopping_list_model.dart';
import 'package:shoply/data/services/public_profile_service.dart';
import 'package:shoply/data/services/push_notification_service.dart';
import 'package:shoply/data/services/supabase_service.dart';
import 'package:shoply/data/services/trip_money_format.dart'
    show pushLanguageCode;
import 'package:supabase_flutter/supabase_flutter.dart';

/// A joined list and whether the join added the person (false: they were
/// already on it or own it).
typedef ListJoin = ({ShoppingListModel list, bool joined});

class ListRepository {
  static final ListRepository instance = ListRepository();
  final SupabaseService _supabase;
  final PublicProfileService _profiles;
  final List<RealtimeChannel> _overviewChannels = [];

  /// Set once `join_list_with_code` turned out to be missing (the G8
  /// migration is not applied yet); kept until the app restarts so no join
  /// asks for it twice.
  bool _joinRpcMissing = false;

  ListRepository({SupabaseService? supabase, PublicProfileService? profiles})
    : _supabase = supabase ?? SupabaseService.instance,
      _profiles =
          profiles ??
          (supabase == null
              ? PublicProfileService.instance
              : PublicProfileService(supabase: supabase));

  /// Get all lists the current user is a member of (owner included), with
  /// their total and open item counts, in one round trip.
  ///
  /// The counts come from PostgREST count embeds: `items` (all rows) matches
  /// what [ShoppingListModel.fromJson] already parses, and `open` (unchecked
  /// rows only, filtered via `open.is_checked`) is mapped to
  /// `unchecked_count`.
  Future<List<ShoppingListModel>> getUserLists() async {
    final userId = _supabase.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final rows = await _supabase
        .from('shopping_lists')
        .select(
          '*, me:list_members!inner(user_id), '
          'items:shopping_items(count), open:shopping_items(count)',
        )
        .eq('me.user_id', userId)
        .eq('open.is_checked', false)
        .order('created_at', ascending: true);

    final lists = [
      for (final row in (rows as List).cast<Map<String, dynamic>>())
        ShoppingListModel.fromJson({
          ...row,
          'item_count': _embeddedCount(row['items']),
          'unchecked_count': _embeddedCount(row['open']),
        }),
    ];

    // `shopping_lists.order_index` is not a DB column yet, so this only takes
    // effect once it exists; createdAt keeps the order total (and stable).
    lists.sort((a, b) {
      final byOrder = (a.orderIndex ?? 1 << 30).compareTo(
        b.orderIndex ?? 1 << 30,
      );
      return byOrder != 0 ? byOrder : a.createdAt.compareTo(b.createdAt);
    });
    return lists;
  }

  static int _embeddedCount(Object? embed) {
    if (embed is List && embed.isNotEmpty) {
      return (embed.first as Map)['count'] as int? ?? 0;
    }
    return 0;
  }

  /// Get a single list by ID
  Future<ShoppingListModel?> getListById(String listId) async {
    final response = await _supabase
        .from('shopping_lists')
        .select()
        .eq('id', listId)
        .maybeSingle();

    if (response == null) return null;
    return ShoppingListModel.fromJson(response);
  }

  /// Create a new shopping list
  Future<ShoppingListModel> createList(String name) async {
    final userId = _supabase.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final response = await _supabase
        .from('shopping_lists')
        .insert({'name': name, 'owner_id': userId})
        .select()
        .single();

    // Also add user as owner in list_members
    await _supabase.from('list_members').insert({
      'list_id': response['id'],
      'user_id': userId,
      'role': 'owner',
    });

    return ShoppingListModel.fromJson(response);
  }

  /// Update a list
  Future<ShoppingListModel> updateList(
    String listId,
    Map<String, dynamic> updates,
  ) async {
    final response = await _supabase
        .from('shopping_lists')
        .update(updates)
        .eq('id', listId)
        .select()
        .single();

    return ShoppingListModel.fromJson(response);
  }

  /// Delete a list
  Future<void> deleteList(String listId) async {
    await _supabase.from('shopping_lists').delete().eq('id', listId);
  }

  /// Save background for a list (Prompt 5 - unified method)
  /// Supports: color (hex), gradient (ID), image (URL)
  Future<void> saveBackground(
    String listId,
    String backgroundType,
    String? backgroundValue,
    String? imageUrl,
  ) async {
    final updates = <String, dynamic>{
      'background_type': backgroundType,
      'background_value': backgroundValue,
      // Only image backgrounds keep an image URL.
      'background_image_url': backgroundType == 'image' ? imageUrl : null,
    };

    // Keep old background_gradient for backwards compatibility
    if (backgroundType == 'gradient' && backgroundValue != null) {
      updates['background_gradient'] = backgroundValue;
    }

    await _supabase.from('shopping_lists').update(updates).eq('id', listId);
  }

  /// The length of a share code ([generateRandomCode]).
  static const shareCodeLength = kShareCodeChars;

  /// [input] as a share code ([parseShareCode]): separators removed, upper
  /// case; null unless exactly [shareCodeLength] letters A-Z or digits.
  static String? normalizeShareCode(String input) => parseShareCode(input);

  /// Makes a new share code for [listId]; the old code and links stop
  /// working. Callers that only need *a* code reuse the list's current one
  /// (`ShareListScreen._ensureCode`).
  Future<String> generateShareCode(String listId) async {
    final code = generateRandomCode();

    // Generate share link
    final shareLink = AppConfig.generateShareLink(code);

    await _supabase
        .from('shopping_lists')
        .update({
          'share_code': code,
          'share_link': shareLink,
          'is_shared': true,
        })
        .eq('id', listId);

    return code;
  }

  /// Get share link for a list
  Future<String?> getShareLink(String listId) async {
    final list = await getListById(listId);
    return list?.shareLink;
  }

  /// Joins the list with [shareCode] (typed or pasted, see
  /// [normalizeShareCode]). Null when no list has it or it is no valid
  /// code; an invalid code makes no request.
  ///
  /// The server does the joining (RPC `join_list_with_code`: it sets role
  /// and join time itself and limits wrong guesses; a refused try is a
  /// [PostgrestException], e.g. `P0001` `too_many_attempts`, which the
  /// caller shows as "did not work"). Until the migration is applied the RPC
  /// is missing and the old select + insert is used, remembered until the
  /// next start (docs/superpowers/specs/2026-12-13-server-rechte.md,
  /// decisions 3 and 6).
  Future<ShoppingListModel?> joinListWithCode(String shareCode) async =>
      (await joinListWithCodeResult(shareCode))?.list;

  /// [joinListWithCode] plus whether this call added the person: `joined`
  /// is false when they already were on the list (or own it). The join
  /// screen opens such a list without the "joined" welcome, also before the
  /// own lists are loaded.
  Future<ListJoin?> joinListWithCodeResult(String shareCode) async {
    final userId = _supabase.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');

    final code = normalizeShareCode(shareCode);
    if (code == null) return null;

    if (!_joinRpcMissing) {
      final dynamic answer;
      try {
        answer = await _supabase.client.rpc<dynamic>(
          'join_list_with_code',
          params: {'p_code': code},
        );
      } catch (e) {
        if (!isMissingServerFunction(e, function: 'join_list_with_code')) {
          rethrow;
        }
        _joinRpcMissing = true;
        debugPrint('⚠️ [LIST_REPO] join_list_with_code missing, old way');
        return _joinListWithCodeLegacy(code, userId);
      }
      return _joinedByRpc(answer, userId);
    }
    return _joinListWithCodeLegacy(code, userId);
  }

  /// The list of a `join_list_with_code` [answer] (null: no list has the
  /// code); tells the owner when this call added [userId] as a member.
  Future<ListJoin?> _joinedByRpc(dynamic answer, String userId) async {
    if (answer == null) return null;
    if (answer is! Map || answer['list'] is! Map) {
      // No silent success on a shape we do not know.
      throw StateError('join_list_with_code answered an unexpected shape');
    }
    final row = Map<String, dynamic>.from(answer['list'] as Map);
    final joined = answer['joined'] == true;
    if (joined) await _notifyOwnerOfNewMember(row, userId);
    return (list: ShoppingListModel.fromJson(row), joined: joined);
  }

  /// The way before the G8 migration: read the list by its code, check the
  /// membership, insert the `member` row. Goes together with the open read
  /// rule once every device has the RPC path.
  Future<ListJoin?> _joinListWithCodeLegacy(String code, String userId) async {
    // Find list with share code
    final listResponse = await _supabase
        .from('shopping_lists')
        .select()
        .eq('share_code', code)
        .maybeSingle();

    if (listResponse == null) {
      return null;
    }

    // Check if user is already a member
    final existingMember = await _supabase
        .from('list_members')
        .select()
        .eq('list_id', listResponse['id'])
        .eq('user_id', userId)
        .maybeSingle();

    if (existingMember != null || listResponse['owner_id'] == userId) {
      // Already on the list (or its owner): nothing to join, like the RPC.
      return (list: ShoppingListModel.fromJson(listResponse), joined: false);
    }

    // Add user as member
    await _supabase.from('list_members').insert({
      'list_id': listResponse['id'],
      'user_id': userId,
      'role': 'member',
    });

    await _notifyOwnerOfNewMember(listResponse, userId);

    return (list: ShoppingListModel.fromJson(listResponse), joined: true);
  }

  /// 🔔 Push to the owner of [list] that [userId] has just joined. Never
  /// throws: the join itself already worked.
  Future<void> _notifyOwnerOfNewMember(
    Map<String, dynamic> list,
    String userId,
  ) async {
    if (!(Platform.isIOS || Platform.isAndroid)) return;
    try {
      final listName = list['name'] as String;
      final ownerId = list['owner_id'] as String;

      // Get new member's name
      final memberResponse = await _supabase
          .from('users')
          .select('display_name')
          .eq('id', userId)
          .single();

      // Send PUSH notification to owner (not to self!)
      if (ownerId != userId) {
        final text = joinPushText(
          language: pushLanguageCode(),
          memberName: memberResponse['display_name'] as String?,
          listName: listName,
        );
        await PushNotificationService.instance.sendToUsers(
          userIds: [ownerId],
          title: text.title,
          body: text.body,
          data: {
            'type': 'list_member_joined',
            // NavigationService.handleNotificationData reads 'listId'.
            'listId': list['id'],
            'list_id': list['id'],
          },
        );
        debugPrint('✅ [LIST_REPO] Join push sent to the list owner');
      }
    } catch (e) {
      debugPrint(
        '⚠️ [LIST_REPO] Failed to send invitation notification: ${e.runtimeType}',
      );
    }
  }

  /// Title and text of the push to a list's owner that [memberName] joined
  /// [listName], in [language] (the joiner's app language). A name that is
  /// empty or an e-mail address becomes "Someone".
  @visibleForTesting
  static ({String title, String body}) joinPushText({
    required String language,
    required String? memberName,
    required String listName,
  }) => (
    title: AppTranslations.get('notif_member_joined_title', language),
    body: AppTranslations.get(
      'notif_member_joined_body',
      language,
      params: {
        'name':
            PushNotificationService.personNameForPush(memberName) ??
            AppTranslations.get('notif_someone', language),
        'list': listName,
      },
    ),
  );

  /// Join a list using share link
  Future<ShoppingListModel?> joinListWithLink(String shareLink) async {
    // Extract share code from link
    final shareCode = AppConfig.extractShareCodeFromLink(shareLink);
    if (shareCode == null) {
      throw Exception('Invalid share link');
    }

    // Use existing joinListWithCode method
    return joinListWithCode(shareCode);
  }

  /// The members of [listId] as `list_members` rows, each with a `user` map
  /// (`id`, `display_name`, `avatar_url`; null when the person has no
  /// visible profile). Two steps: the rows first, then the names of the
  /// people on them through [PublicProfileService]. `users` no longer shows
  /// other people's rows once the G8 migration is closed, so the old
  /// `users(*)` embed is gone and the private columns never leave the
  /// server (docs/superpowers/specs/2026-12-13-server-rechte.md, decision
  /// 5). A failing name lookup fails the whole call, so no nameless result
  /// is cached for the session.
  Future<List<Map<String, dynamic>>> getListMembers(String listId) async {
    final response = await _supabase
        .from('list_members')
        .select('id, list_id, user_id, role, joined_at')
        .eq('list_id', listId);
    final rows = (response as List).cast<Map<String, dynamic>>();

    final profiles = await _profiles.fetch([
      for (final row in rows)
        if (row['user_id'] is String) row['user_id'] as String,
    ]);
    return [
      for (final row in rows)
        {
          ...row,
          'user': switch (profiles[row['user_id']]) {
            final profile? => <String, dynamic>{
              'id': profile.id,
              'display_name': profile.displayName,
              'avatar_url': profile.avatarUrl,
            },
            null => null,
          },
        },
    ];
  }

  /// Takes the signed-in person off [listId]. The owner cannot leave
  /// their own list (it would stay behind with nobody on it): [StateError];
  /// they delete it instead.
  Future<void> leaveList(String listId) async {
    final userId = _supabase.currentUser?.id;
    if (userId == null) throw Exception('User not authenticated');
    if (await _ownerOf(listId) == userId) {
      throw StateError('The owner cannot leave their own list');
    }

    await _supabase
        .from('list_members')
        .delete()
        .eq('list_id', listId)
        .eq('user_id', userId);
  }

  /// The owner removes [userId] from [listId]. Throws when nobody is signed
  /// in; [StateError] when the signed-in person is not the owner or no row
  /// was removed (already gone, or the server refused); [ArgumentError] for
  /// the owner's own row, which only goes with the list.
  Future<void> removeMember(String listId, String userId) async {
    final me = _supabase.currentUser?.id;
    if (me == null) throw Exception('User not authenticated');
    final owner = await _ownerOf(listId);
    if (userId == owner) {
      throw ArgumentError(
        'The owner cannot be removed from their list',
        'userId',
      );
    }
    if (owner != me) {
      throw StateError('Only the list owner can remove members');
    }

    final removed = await _supabase
        .from('list_members')
        .delete()
        .eq('list_id', listId)
        .eq('user_id', userId)
        .select('user_id');
    if ((removed as List).isEmpty) {
      throw StateError('No member was removed');
    }
    debugPrint('✅ [LIST_REPO] Member removed');
  }

  /// `shopping_lists.owner_id` of [listId]; null when the list is not
  /// visible (gone, or no access).
  Future<String?> _ownerOf(String listId) async {
    final row = await _supabase
        .from('shopping_lists')
        .select('owner_id')
        .eq('id', listId)
        .maybeSingle();
    return row?['owner_id'] as String?;
  }

  /// Characters of a new share code: no 0/O and no 1/I (G11). Codes are
  /// read aloud and typed from another phone, and a code like "0TV6S0" is
  /// easily typed as "OTV6SO". Old codes with those characters still work.
  static const shareCodeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  /// A new random share code from [shareCodeAlphabet].
  @visibleForTesting
  static String generateRandomCode([Random? random]) {
    final r = random ?? Random.secure();
    var code = '';
    for (var i = 0; i < shareCodeLength; i++) {
      code += shareCodeAlphabet[r.nextInt(shareCodeAlphabet.length)];
    }
    return code;
  }

  /// Realtime channels of the list overview: one table per channel (G11).
  ///
  /// A `postgres_changes` binding to a table outside the `supabase_realtime`
  /// publication fails the join of its whole channel (realtime_client
  /// unsubscribes on the mismatch). `shopping_lists` is not in it (checked
  /// 13.12.2026), and while both tables shared one channel no item change
  /// ever reached the overview: a new list stayed "Leer" until pulled.
  static const Map<String, String> overviewRealtimeTables = {
    'db_changes': 'shopping_items',
    'db_changes_lists': 'shopping_lists',
  };

  /// The row events the overview hears per table (W4, G11). Items only
  /// INSERT and UPDATE: Postgres Changes cannot filter DELETE events and RLS
  /// does not apply to them, so a DELETE binding would deliver every
  /// deleted item of every user and reload each open overview (a load storm
  /// for one person's delete). Own and partner deletes show at the next load
  /// (pull, reconnect, list action), as before G11.
  static const Map<String, List<PostgresChangeEvent>> overviewRealtimeEvents = {
    'shopping_items': [PostgresChangeEvent.insert, PostgresChangeEvent.update],
    'shopping_lists': [PostgresChangeEvent.all],
  };

  /// The callback of an overview binding: a DELETE never reloads (see
  /// [overviewRealtimeEvents]; a guard should the server send one anyway),
  /// every other event does.
  @visibleForTesting
  static void Function(PostgresChangePayload payload) overviewListener(
    void Function() onUpdate,
  ) => (payload) {
    if (payload.eventType == PostgresChangeEvent.delete) return;
    onUpdate();
  };

  /// Subscribe to shopping items AND lists changes for realtime updates
  void subscribeToItemChanges(Function() onUpdate) {
    unsubscribeFromItemChanges();
    overviewRealtimeTables.forEach((name, table) {
      var channel = _supabase.client.channel(name);
      for (final event in overviewRealtimeEvents[table]!) {
        channel = channel.onPostgresChanges(
          event: event,
          schema: 'public',
          table: table,
          callback: overviewListener(() => onUpdate()),
        );
      }
      _overviewChannels.add(channel.subscribe());
    });
  }

  /// Unsubscribe from shopping items changes
  void unsubscribeFromItemChanges() {
    for (final channel in _overviewChannels) {
      channel.unsubscribe();
    }
    _overviewChannels.clear();
  }
}
