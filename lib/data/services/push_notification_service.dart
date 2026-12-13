import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show FunctionException, SupabaseClient;

import 'package:shoply/data/services/supabase_service.dart';

/// Sends push notifications to other people via the `send-push-notification`
/// Edge Function.
///
/// Contract (see docs/superpowers/specs/2026-12-13-server-rechte.md): the app
/// sends `{"user_ids": [...], "notification": {title, body}, "data": {...}}`
/// and the server does the rest. It checks per recipient that the caller is
/// that person or shares a list with them, reads the FCM tokens itself and
/// deletes tokens FCM reports as unregistered. The app never reads other
/// people's tokens.
///
/// Fallback: the function deployed before G8 only knows `{"token": ...}` and
/// answers a call without `token` with `400 {"error": "FCM token required"}`.
/// The first time that happens the instance remembers it (until the app
/// restarts) and sends the old way: read the tokens of the recipients from
/// `users`, one call per token. After the database rights are tightened that
/// read finds no tokens of other people, so the fallback only matters while
/// the new function is not deployed yet. Any other failure is logged and
/// never turned into a fallback.
///
/// Nothing here throws, and nothing logs tokens, ids, titles or texts.
class PushNotificationService {
  static PushNotificationService? _instance;
  static PushNotificationService get instance {
    _instance ??= PushNotificationService();
    return _instance!;
  }

  /// [client] is for tests. The app uses [instance], which reads the client
  /// from [SupabaseService] on first use, so nothing needs Supabase at
  /// construction time.
  @visibleForTesting
  PushNotificationService({SupabaseClient? client}) : _injectedClient = client;

  static const _functionName = 'send-push-notification';

  /// What the old function answers (HTTP 400) when a call carries no `token`.
  static const _legacyRefusal = 'FCM token required';

  /// Counters of the new function's 200 answer that are safe to log.
  static const _counterKeys = [
    'sent',
    'skipped',
    'removed',
    'failed',
    'not_allowed',
  ];

  final SupabaseClient? _injectedClient;

  /// Set once the server turned out to be the old function; kept until the
  /// app restarts so a send costs one call, not two.
  bool _legacyServer = false;

  SupabaseClient get _supabase =>
      _injectedClient ?? SupabaseService.instance.client;

  /// Send push notification to specific user(s). Never throws.
  Future<void> sendToUsers({
    required List<String> userIds,
    required String title,
    required String body,
    Map<String, dynamic>? data,
  }) async {
    final ids = {
      for (final id in userIds)
        if (id.isNotEmpty) id,
    }.toList();
    if (ids.isEmpty) return;

    try {
      final payloadData = _stringifyData(data);

      if (!_legacyServer) {
        try {
          final response = await _supabase.functions.invoke(
            _functionName,
            body: {
              'user_ids': ids,
              'notification': {'title': title, 'body': body},
              'data': payloadData,
            },
          );
          _logResult(response.data);
          return;
        } on FunctionException catch (e) {
          if (!_isLegacyRefusal(e)) {
            debugPrint('❌ [PUSH] Send failed (status ${e.status})');
            return;
          }
          _legacyServer = true;
          debugPrint('⚠️ [PUSH] Old push function deployed, sending per token');
        }
      }

      await _sendPerToken(
        userIds: ids,
        title: title,
        body: body,
        data: payloadData,
      );
    } catch (e) {
      debugPrint(
        '❌ [PUSH] Failed to send push notifications: ${e.runtimeType}',
      );
    }
  }

  /// FCM only takes string values in `data`: other types become text, maps and
  /// lists JSON, `null` entries are dropped.
  static Map<String, String> _stringifyData(Map<String, dynamic>? data) => {
    if (data != null)
      for (final entry in data.entries)
        if (entry.value != null)
          entry.key: switch (entry.value) {
            final String text => text,
            final Map<dynamic, dynamic> map => jsonEncode(map),
            final List<dynamic> list => jsonEncode(list),
            final other => '$other',
          },
  };

  /// True for the answer of the pre-G8 function to a call without `token`.
  static bool _isLegacyRefusal(FunctionException e) {
    if (e.status != 400) return false;
    final details = e.details;
    if (details is Map) {
      final error = details['error'];
      return error is String && error.contains(_legacyRefusal);
    }
    return details is String && details.contains(_legacyRefusal);
  }

  /// Logs the counters of a 200 answer (never ids).
  static void _logResult(dynamic result) {
    if (result is! Map) {
      debugPrint('✅ [PUSH] Handed over to the push function');
      return;
    }
    final counters = <String>[];
    for (final key in _counterKeys) {
      final value = result[key];
      if (value is num) counters.add('$key: $value');
      if (value is List) counters.add('$key: ${value.length}');
    }
    debugPrint('✅ [PUSH] ${counters.isEmpty ? 'done' : counters.join(', ')}');
  }

  /// The way before G8, for the old function: read the recipients' tokens and
  /// send one call per token.
  Future<void> _sendPerToken({
    required List<String> userIds,
    required String title,
    required String body,
    required Map<String, String> data,
  }) async {
    final users = await _supabase
        .from('users')
        .select('id, fcm_token')
        .inFilter('id', userIds);

    if (users.isEmpty) {
      debugPrint('⚠️ [PUSH] No recipients found');
      return;
    }

    final sends = <Future<bool>>[];
    var skippedCount = 0;
    for (final user in users) {
      final token = user['fcm_token'] as String?;
      if (token == null || token.isEmpty) {
        skippedCount++;
        continue;
      }
      sends.add(
        _sendToToken(token: token, title: title, body: body, data: data),
      );
    }

    final results = await Future.wait(sends);
    final sentCount = results.where((ok) => ok).length;
    debugPrint(
      '✅ [PUSH] Sent: $sentCount, failed: ${results.length - sentCount}, '
      'skipped (no token): $skippedCount',
    );
  }

  /// Send to one FCM token via the old function (FCM can't be called from the
  /// client directly). Returns true on success. A 410 is not handled here: the
  /// client may not change other people's rows, and the new function removes
  /// dead tokens itself.
  Future<bool> _sendToToken({
    required String token,
    required String title,
    required String body,
    required Map<String, String> data,
  }) async {
    try {
      await _supabase.functions.invoke(
        _functionName,
        body: {
          'token': token,
          'notification': {'title': title, 'body': body},
          'data': data,
        },
      );
      return true;
    } on FunctionException catch (e) {
      debugPrint('⚠️ [PUSH] Send to one token failed (status ${e.status})');
      return false;
    } catch (e) {
      debugPrint('❌ [PUSH] Error sending to one token: ${e.runtimeType}');
      return false;
    }
  }

  /// Sends a push to every member of [listId] except [excludeUserId].
  Future<void> sendToListMembers({
    required String listId,
    required String excludeUserId,
    required String title,
    required String body,
    Map<String, dynamic>? data,
  }) async {
    try {
      // Get all list members except the excluded user
      final members = await _supabase
          .from('list_members')
          .select('user_id')
          .eq('list_id', listId)
          .neq('user_id', excludeUserId);

      final userIds = [
        for (final member in members)
          if (member['user_id'] case final String id) id,
      ];
      if (userIds.isEmpty) {
        debugPrint('⚠️ [PUSH] No other members to notify');
        return;
      }

      debugPrint('🔵 [PUSH] Notifying ${userIds.length} list members');
      await sendToUsers(userIds: userIds, title: title, body: body, data: data);
    } catch (e) {
      debugPrint('❌ [PUSH] Failed to send to list members: ${e.runtimeType}');
    }
  }
}
