import 'dart:convert';
import 'dart:math' show min;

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
/// The function takes at most [maxIdsPerCall] recipients per call, so a send
/// goes out in blocks of that size, one call per block (the first answer
/// tells new from old function, and the rest follows it).
///
/// Nothing here throws, and nothing logs tokens, ids, titles or texts, only
/// counters added up over all blocks.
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

  /// The most recipients one call may carry; the function rejects more.
  static const int maxIdsPerCall = 100;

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
  ///
  /// Repeated and empty ids are dropped; more than [maxIdsPerCall] people go
  /// out in several calls. A block that fails does not stop the others.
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

    final tally = _Tally();
    try {
      final payloadData = _stringifyData(data);

      for (var start = 0; start < ids.length; start += maxIdsPerCall) {
        final block = ids.sublist(
          start,
          min(start + maxIdsPerCall, ids.length),
        );
        try {
          if (!_legacyServer) {
            try {
              final response = await _supabase.functions.invoke(
                _functionName,
                body: {
                  'user_ids': block,
                  'notification': {'title': title, 'body': body},
                  'data': payloadData,
                },
              );
              tally.addAnswer(response.data);
              continue;
            } on FunctionException catch (e) {
              if (!_isLegacyRefusal(e)) {
                tally.fail('status ${e.status}');
                continue;
              }
              _legacyServer = true;
              debugPrint(
                '⚠️ [PUSH] Old push function deployed, sending per token',
              );
            }
          }

          await _sendPerToken(
            userIds: block,
            title: title,
            body: body,
            data: payloadData,
            tally: tally,
          );
        } catch (e) {
          tally.fail(e.runtimeType.toString());
        }
      }
    } catch (e) {
      tally.fail(e.runtimeType.toString());
    }
    tally.log();
  }

  /// [name] as it may appear in a push or a public author line: trimmed, or
  /// null when it is empty or an e-mail address (some accounts have their
  /// address as display name; it must not reach other people). The server
  /// applies the same rule to rating pushes.
  static String? personNameForPush(String? name) {
    final trimmed = name?.trim();
    if (trimmed == null || trimmed.isEmpty || trimmed.contains('@')) {
      return null;
    }
    return trimmed;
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

  /// The way before G8, for the old function: read the recipients' tokens and
  /// send one call per token. The counts go into [tally].
  Future<void> _sendPerToken({
    required List<String> userIds,
    required String title,
    required String body,
    required Map<String, String> data,
    required _Tally tally,
  }) async {
    final users = await _supabase
        .from('users')
        .select('id, fcm_token')
        .inFilter('id', userIds);

    final sends = <Future<bool>>[];
    for (final user in users) {
      final token = user['fcm_token'] as String?;
      if (token == null || token.isEmpty) {
        tally.add('skipped', 1);
        continue;
      }
      sends.add(
        _sendToToken(token: token, title: title, body: body, data: data),
      );
    }

    final results = await Future.wait(sends);
    final sentCount = results.where((ok) => ok).length;
    tally.add('sent', sentCount);
    tally.add('failed', results.length - sentCount);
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

/// Counters of one send over all its blocks; the only thing that gets logged.
class _Tally {
  final Map<String, num> _counts = {};
  int _failedCalls = 0;
  String? _lastFailure;

  void add(String key, num value) {
    if (value != 0) _counts[key] = (_counts[key] ?? 0) + value;
  }

  /// The counters of a 200 answer of the new function; any other body shape
  /// only counts as handed over.
  void addAnswer(dynamic result) {
    if (result is! Map) {
      add('handed_over', 1);
      return;
    }
    for (final key in PushNotificationService._counterKeys) {
      final value = result[key];
      if (value is num) add(key, value);
      if (value is List) add(key, value.length);
    }
  }

  /// A block that did not go out ([reason] is a status or an error type,
  /// never data).
  void fail(String reason) {
    _failedCalls++;
    _lastFailure = reason;
  }

  void log() {
    final parts = [
      for (final entry in _counts.entries) '${entry.key}: ${entry.value}',
      if (_failedCalls > 0) 'failed calls: $_failedCalls ($_lastFailure)',
    ];
    final line = parts.isEmpty ? 'done' : parts.join(', ');
    debugPrint('${_failedCalls > 0 ? '❌' : '✅'} [PUSH] $line');
  }
}
