import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:shoply/data/services/push_notification_service.dart';

/// What the old (pre-G8) function answers to a call without `token`.
http.Response _oldFunctionRefusal(http.Request request) => http.Response(
  jsonEncode({
    'error': 'FCM token required',
    'debug': ['no token in the body'],
  }),
  400,
  headers: {'content-type': 'application/json'},
  request: request,
);

/// A tiny Supabase: the `send-push-notification` function (two contracts,
/// each answered by a settable callback) and PostgREST for `users` and
/// `list_members` (GET with `eq.`, `neq.`, `in.(...)` filters and `select`).
/// Every request is kept, function bodies decoded.
class _Backend {
  final List<Map<String, dynamic>> users = [];
  final List<Map<String, dynamic>> members = [];
  final List<http.Request> requests = [];

  /// Answers a call that carries `user_ids` (the new contract).
  http.Response Function(http.Request request, Map<String, dynamic> body)
  answerUserIds = (request, body) => _json(request, 200, {
    'sent': (body['user_ids'] as List).length,
    'skipped': 0,
    'removed': 0,
    'failed': 0,
    'not_allowed': 0,
  });

  /// Answers a call that carries `token` (the old contract).
  http.Response Function(http.Request request, Map<String, dynamic> body)
  answerToken = (request, body) => _json(request, 200, {'ok': true});

  /// The answer for the `users` table (default: the filtered rows).
  http.Response Function(http.Request request)? answerUsers;

  static http.Response _json(http.Request request, int status, Object body) =>
      http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json'},
        request: request,
      );

  bool _isFunction(http.Request r) =>
      r.url.path == '/functions/v1/send-push-notification';

  List<Map<String, dynamic>> get functionCalls => [
    for (final r in requests)
      if (_isFunction(r)) jsonDecode(r.body) as Map<String, dynamic>,
  ];

  /// Function calls of the new contract (with `user_ids`).
  List<Map<String, dynamic>> get userIdCalls => [
    for (final body in functionCalls)
      if (body.containsKey('user_ids')) body,
  ];

  /// Function calls of the old contract (with `token`).
  List<Map<String, dynamic>> get tokenCalls => [
    for (final body in functionCalls)
      if (body.containsKey('token')) body,
  ];

  /// REST requests to [table], any method.
  List<http.Request> rest(String table) => [
    for (final r in requests)
      if (r.url.path == '/rest/v1/$table') r,
  ];

  Future<http.Response> handle(http.Request request) async {
    requests.add(request);
    if (_isFunction(request)) {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      return body.containsKey('user_ids')
          ? answerUserIds(request, body)
          : answerToken(request, body);
    }

    final table = request.url.pathSegments.last;
    if (table == 'users' && answerUsers != null) return answerUsers!(request);
    final rows = switch (table) {
      'users' => users,
      'list_members' => members,
      _ => <Map<String, dynamic>>[],
    };
    final params = request.url.queryParameters;
    bool matches(Map<String, dynamic> row) {
      for (final entry in params.entries) {
        final value = entry.value;
        final cell = '${row[entry.key]}';
        if (value.startsWith('eq.') && cell != value.substring(3)) {
          return false;
        }
        if (value.startsWith('neq.') && cell == value.substring(4)) {
          return false;
        }
        if (value.startsWith('in.(')) {
          // PostgREST client quotes string values: in.("a","b")
          final allowed = value
              .substring(4, value.length - 1)
              .split(',')
              .map((v) => v.replaceAll('"', ''));
          if (!allowed.contains(cell)) return false;
        }
      }
      return true;
    }

    final columns = (params['select'] ?? '*').split(',');
    return _json(request, 200, [
      for (final row in rows)
        if (matches(row))
          {
            for (final entry in row.entries)
              if (columns.contains('*') || columns.contains(entry.key))
                entry.key: entry.value,
          },
    ]);
  }
}

void main() {
  late _Backend backend;
  late PushNotificationService push;
  late List<String> logs;
  final originalDebugPrint = debugPrint;

  setUp(() {
    backend = _Backend();
    final client = SupabaseClient(
      'https://test.supabase.co',
      'anon',
      httpClient: MockClient(backend.handle),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    push = PushNotificationService(client: client);
    logs = [];
    debugPrint = (String? message, {int? wrapWidth}) => logs.add('$message');
  });

  tearDown(() => debugPrint = originalDebugPrint);

  Future<void> send(
    List<String> userIds, {
    Map<String, dynamic>? data,
    String title = 'Familie',
    String body = 'Lena hat Milch hinzugefügt',
  }) =>
      push.sendToUsers(userIds: userIds, title: title, body: body, data: data);

  group('new function (user_ids)', () {
    test(
      'one call with the ids once each, no token and no users query',
      () async {
        await send(['a', 'b', 'a', ''], data: {'type': 'item_added'});

        expect(backend.requests, hasLength(1));
        final request = backend.requests.single;
        expect(
          request.method.toUpperCase(),
          'POST',
        ); // functions_client sends 'post'
        expect(
          request.url.toString(),
          'https://test.supabase.co/functions/v1/send-push-notification',
        );
        expect(backend.userIdCalls.single, {
          'user_ids': ['a', 'b'],
          'notification': {
            'title': 'Familie',
            'body': 'Lena hat Milch hinzugefügt',
          },
          'data': {'type': 'item_added'},
        });
        expect(backend.rest('users'), isEmpty);
      },
    );

    test('data values are strings, nulls are dropped, no data is {}', () async {
      await send(
        ['a'],
        data: {
          'text': 'x',
          'count': 3,
          'ratio': 1.5,
          'flag': true,
          'missing': null,
          'ids': ['a', 'b'],
          'nested': {'k': 1},
        },
      );
      await send(['a']);

      final calls = backend.userIdCalls;
      expect(calls, hasLength(2));
      expect(calls[0]['data'], {
        'text': 'x',
        'count': '3',
        'ratio': '1.5',
        'flag': 'true',
        'ids': '["a","b"]',
        'nested': '{"k":1}',
      });
      expect(
        (calls[0]['data'] as Map).values.every((v) => v is String),
        isTrue,
      );
      expect(calls[1]['data'], isEmpty);
    });

    test('250 people go out in three calls of 100, 100 and 50', () async {
      final ids = [for (var i = 0; i < 250; i++) 'u$i'];

      await send(ids, data: {'type': 'item_added'});

      expect(PushNotificationService.maxIdsPerCall, 100);
      final calls = backend.userIdCalls;
      expect(
        [for (final call in calls) (call['user_ids'] as List).length],
        [100, 100, 50],
      );
      // Everybody once, in the order given.
      expect([for (final call in calls) ...call['user_ids'] as List], ids);
      for (final call in calls) {
        expect(call['notification'], {
          'title': 'Familie',
          'body': 'Lena hat Milch hinzugefügt',
        });
        expect(call['data'], {'type': 'item_added'});
      }
      expect(backend.rest('users'), isEmpty);
    });

    test('repeated ids are removed before the blocks are cut', () async {
      final ids = [for (var i = 0; i < 150; i++) 'u$i'];

      // 150 different people named 300 times: two calls, not three.
      await send([...ids, ...ids]);

      expect(
        [
          for (final call in backend.userIdCalls)
            (call['user_ids'] as List).length,
        ],
        [100, 50],
      );
    });

    test('exactly 100 people are one call, 101 are two', () async {
      await send([for (var i = 0; i < 100; i++) 'u$i']);
      expect(backend.userIdCalls, hasLength(1));

      await send([for (var i = 0; i < 101; i++) 'v$i']);
      expect(
        [
          for (final call in backend.userIdCalls.skip(1))
            (call['user_ids'] as List).length,
        ],
        [100, 1],
      );
    });

    test('a block that fails does not stop the others', () async {
      backend.answerUserIds = (request, body) =>
          (body['user_ids'] as List).first == 'u100'
          ? _Backend._json(request, 500, {'error': 'boom'})
          : _Backend._json(request, 200, {
              'sent': (body['user_ids'] as List).length,
            });

      await send([for (var i = 0; i < 250; i++) 'u$i']);

      expect(backend.userIdCalls, hasLength(3));
      expect(backend.tokenCalls, isEmpty);
      expect(backend.rest('users'), isEmpty);
    });

    test('logs one line with the counters added up over all blocks', () async {
      await send([for (var i = 0; i < 250; i++) 'u$i']);

      final lines = logs.where((l) => l.contains('[PUSH]')).toList();
      expect(lines, hasLength(1));
      expect(lines.single, contains('sent: 250'));
      expect(lines.single, isNot(contains('u1')));
    });

    test('no ids (or only blank ones) send nothing', () async {
      await send([]);
      await send(['']);
      await send(['', '']);
      expect(backend.requests, isEmpty);
    });

    test(
      'every send is one new-contract call, nothing is remembered',
      () async {
        await send(['a']);
        await send(['b']);
        expect(backend.userIdCalls, hasLength(2));
        expect(backend.tokenCalls, isEmpty);
        expect(backend.rest('users'), isEmpty);
      },
    );

    test('a 200 answer in any shape is fine', () async {
      backend.answerUserIds = (request, body) => http.Response(
        'ok',
        200,
        headers: {'content-type': 'text/plain'},
        request: request,
      );
      await send(['a']);
      backend.answerUserIds = (request, body) =>
          http.Response('', 204, request: request);
      await send(['a']);
      expect(backend.userIdCalls, hasLength(2));
      expect(backend.rest('users'), isEmpty);
    });
  });

  group('old function (token) fallback', () {
    setUp(() {
      backend.answerUserIds = (request, body) => _oldFunctionRefusal(request);
      backend.users.addAll([
        {'id': 'a', 'fcm_token': 'tok-a'},
        {'id': 'b', 'fcm_token': null},
        {'id': 'c', 'fcm_token': ''},
        {'id': 'd', 'fcm_token': 'tok-d'},
        {'id': 'other', 'fcm_token': 'tok-other'},
      ]);
    });

    test(
      '400 "FCM token required": reads the tokens, one call per token',
      () async {
        await send(['a', 'b', 'c', 'd', 'e', 'a'], data: {'type': 'x', 'n': 2});

        // 1 probe with user_ids, then the tokens of a and d only.
        expect(backend.userIdCalls, hasLength(1));
        final tokens = backend.tokenCalls;
        expect(tokens.map((c) => c['token']).toSet(), {'tok-a', 'tok-d'});
        expect(tokens, hasLength(2));
        for (final call in tokens) {
          expect(call['notification'], {
            'title': 'Familie',
            'body': 'Lena hat Milch hinzugefügt',
          });
          expect(call['data'], {'type': 'x', 'n': '2'});
          expect(call.containsKey('user_ids'), isFalse);
        }

        final read = backend.rest('users');
        expect(read, hasLength(1));
        expect(read.single.method, 'GET');
        expect(read.single.url.queryParameters['select'], 'id,fcm_token');
        expect(
          read.single.url.queryParameters['id'],
          'in.("a","b","c","d","e")',
          reason: 'each person once, however often the caller named them',
        );
      },
    );

    test('remembered: the next send goes the old way at once', () async {
      await send(['a']);
      expect(backend.userIdCalls, hasLength(1));

      await send(['d']);
      await send(['a', 'd']);

      // Still the single probe, no further user_ids call.
      expect(backend.userIdCalls, hasLength(1));
      expect(backend.tokenCalls.map((c) => c['token']).toList()..sort(), [
        'tok-a',
        'tok-a',
        'tok-d',
        'tok-d',
      ]);
      expect(backend.rest('users'), hasLength(3));
    });

    test(
      '250 people: the first block tells it is the old function, the rest '
      'follows (one probe, reads of at most 100, one call per token)',
      () async {
        backend.users.clear();
        final ids = [for (var i = 0; i < 250; i++) 'u$i'];
        backend.users.addAll([
          for (final id in ids) {'id': id, 'fcm_token': 'tok-$id'},
        ]);

        await send([...ids, ...ids]);

        expect(backend.userIdCalls, hasLength(1));
        expect(
          (backend.userIdCalls.single['user_ids'] as List).length,
          100,
          reason: 'the probe is the first block only',
        );
        final reads = backend.rest('users');
        expect(reads, hasLength(3));
        expect(
          [
            for (final read in reads)
              RegExp('"').allMatches(read.url.queryParameters['id']!).length ~/
                  2,
          ],
          [100, 100, 50],
        );
        expect(backend.tokenCalls, hasLength(250));
        expect(
          backend.tokenCalls.map((c) => c['token']).toSet(),
          hasLength(250),
        );
      },
    );

    test('logs the old way as one line of counters', () async {
      await send(['a', 'b', 'd']);

      final lines = logs
          .where((l) => l.contains('[PUSH]') && !l.contains('Old push'))
          .toList();
      expect(lines, hasLength(1));
      expect(lines.single, contains('sent: 2'));
      expect(lines.single, contains('skipped: 1'));
    });

    test('a new instance asks the server again', () async {
      await send(['a']);
      backend.answerUserIds = (request, body) =>
          _Backend._json(request, 200, {'sent': 1});
      final fresh = PushNotificationService(
        client: SupabaseClient(
          'https://test.supabase.co',
          'anon',
          httpClient: MockClient(backend.handle),
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );
      await fresh.sendToUsers(userIds: ['a'], title: 't', body: 'b');
      expect(backend.userIdCalls, hasLength(2));
    });

    test(
      'a text/plain 400 that says "FCM token required" counts too',
      () async {
        backend.answerUserIds = (request, body) => http.Response(
          'FCM token required',
          400,
          headers: {'content-type': 'text/plain'},
          request: request,
        );
        await send(['a']);
        expect(backend.tokenCalls.map((c) => c['token']), ['tok-a']);
      },
    );

    test('nobody has a token: users are read, no token call', () async {
      await send(['b', 'c']);
      expect(backend.userIdCalls, hasLength(1));
      expect(backend.tokenCalls, isEmpty);
      expect(backend.rest('users'), hasLength(1));
    });

    test('no user rows at all: no token call', () async {
      await send(['nobody']);
      expect(backend.tokenCalls, isEmpty);
    });

    test(
      'a failing token does not stop the others and never touches rows',
      () async {
        backend.answerToken = (request, body) => body['token'] == 'tok-a'
            ? _Backend._json(request, 410, {'error': 'UNREGISTERED'})
            : _Backend._json(request, 200, {'ok': true});
        await send(['a', 'd']);

        expect(backend.tokenCalls.map((c) => c['token']).toSet(), {
          'tok-a',
          'tok-d',
        });
        // The client never writes to users (the 410 clean-up is the server's).
        expect(backend.rest('users').map((r) => r.method), ['GET']);
        expect(backend.users.first['fcm_token'], 'tok-a');
      },
    );

    test('a failing users read does not throw and the old way stays', () async {
      backend.answerUsers = (request) =>
          _Backend._json(request, 500, {'message': 'boom'});
      await send(['a']);
      await send(['a']);
      expect(backend.tokenCalls, isEmpty);
      expect(backend.userIdCalls, hasLength(1));
      expect(backend.rest('users'), hasLength(2));
    });
  });

  group('other failures are no fallback', () {
    final failures = <String, http.Response Function(http.Request)>{
      '500': (r) => _Backend._json(r, 500, {'error': 'boom'}),
      '403': (r) => _Backend._json(r, 403, {'error': 'forbidden'}),
      '401': (r) => _Backend._json(r, 401, {'msg': 'Invalid JWT'}),
      '400 with another error': (r) =>
          _Backend._json(r, 400, {'error': 'user_ids invalid'}),
      '400 text': (r) => http.Response(
        'bad request',
        400,
        headers: {'content-type': 'text/plain'},
        request: r,
      ),
      '404 text': (r) => http.Response('Not found', 404, request: r),
    };

    for (final failure in failures.entries) {
      test(
        '${failure.key}: no exception, one call, no users read, no memory',
        () async {
          backend.answerUserIds = (request, body) => failure.value(request);
          backend.users.add({'id': 'a', 'fcm_token': 'tok-a'});

          await send(['a']);
          expect(backend.functionCalls, hasLength(1));
          expect(backend.rest('users'), isEmpty);

          // Not remembered as the old function: the next send tries again.
          backend.answerUserIds = (request, body) =>
              _Backend._json(request, 200, {'sent': 1});
          await send(['a']);
          expect(backend.userIdCalls, hasLength(2));
          expect(backend.tokenCalls, isEmpty);
          expect(backend.rest('users'), isEmpty);
        },
      );
    }

    test('a network error: no exception, no fallback', () async {
      backend.answerUserIds = (request, body) =>
          throw http.ClientException('offline');
      backend.users.add({'id': 'a', 'fcm_token': 'tok-a'});

      await send(['a']);

      expect(backend.functionCalls, hasLength(1));
      expect(backend.rest('users'), isEmpty);
    });
  });

  group('sendToListMembers', () {
    setUp(() {
      backend.members.addAll([
        {'list_id': 'l1', 'user_id': 'me'},
        {'list_id': 'l1', 'user_id': 'u2'},
        {'list_id': 'l1', 'user_id': 'u3'},
        {'list_id': 'l2', 'user_id': 'u4'},
      ]);
    });

    Future<void> sendToList({String listId = 'l1'}) => push.sendToListMembers(
      listId: listId,
      excludeUserId: 'me',
      title: 'Familie',
      body: 'Neu: Milch',
      data: {'type': 'item_added'},
    );

    test(
      'asks list_members without the sender, then one user_ids call',
      () async {
        await sendToList();

        final read = backend.rest('list_members');
        expect(read, hasLength(1));
        expect(read.single.url.queryParameters['select'], 'user_id');
        expect(read.single.url.queryParameters['list_id'], 'eq.l1');
        expect(read.single.url.queryParameters['user_id'], 'neq.me');

        expect(backend.userIdCalls.single, {
          'user_ids': ['u2', 'u3'],
          'notification': {'title': 'Familie', 'body': 'Neu: Milch'},
          'data': {'type': 'item_added'},
        });
        expect(backend.rest('users'), isEmpty);
      },
    );

    test('nobody else in the list: no push call at all', () async {
      backend.members.removeWhere((m) => m['user_id'] != 'me');
      await sendToList();
      expect(backend.rest('list_members'), hasLength(1));
      expect(backend.functionCalls, isEmpty);
      expect(backend.rest('users'), isEmpty);
    });

    test('an unknown list: no push call', () async {
      await sendToList(listId: 'nope');
      expect(backend.functionCalls, isEmpty);
    });

    test('a failing members read does not throw and sends nothing', () async {
      final failing = PushNotificationService(
        client: SupabaseClient(
          'https://test.supabase.co',
          'anon',
          httpClient: MockClient(
            (request) async => http.Response(
              jsonEncode({'message': 'boom'}),
              500,
              headers: {'content-type': 'application/json'},
              request: request,
            ),
          ),
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );
      await failing.sendToListMembers(
        listId: 'l1',
        excludeUserId: 'me',
        title: 't',
        body: 'b',
      );
    });

    test('works through the old function too', () async {
      backend.answerUserIds = (request, body) => _oldFunctionRefusal(request);
      backend.users.addAll([
        {'id': 'u2', 'fcm_token': 'tok-u2'},
        {'id': 'u3', 'fcm_token': null},
        {'id': 'me', 'fcm_token': 'tok-me'},
      ]);

      await sendToList();

      expect(backend.tokenCalls.map((c) => c['token']), ['tok-u2']);
    });
  });

  group('logs', () {
    test('never contain ids, tokens, titles or texts', () async {
      const secrets = [
        'id-secret-1',
        'id-secret-2',
        'tok-secret',
        'Titel-geheim',
        'Text-geheim',
        'list-secret',
      ];
      backend.members.addAll([
        {'list_id': 'list-secret', 'user_id': 'id-secret-1'},
        {'list_id': 'list-secret', 'user_id': 'id-secret-2'},
      ]);
      backend.users.addAll([
        {'id': 'id-secret-1', 'fcm_token': 'tok-secret'},
        {'id': 'id-secret-2', 'fcm_token': null},
      ]);

      Future<void> run() async {
        await push.sendToListMembers(
          listId: 'list-secret',
          excludeUserId: 'me',
          title: 'Titel-geheim',
          body: 'Text-geheim',
          data: {'k': 'Text-geheim'},
        );
      }

      // New function, a 200 with counters.
      await run();
      // A refusal from the server.
      backend.answerUserIds = (request, body) =>
          _Backend._json(request, 500, {'error': 'Text-geheim id-secret-1'});
      await run();
      // The old function, with a failing token.
      backend.answerUserIds = (request, body) => _oldFunctionRefusal(request);
      backend.answerToken = (request, body) =>
          _Backend._json(request, 500, {'error': 'tok-secret'});
      await run();
      // Errors on the way.
      backend.answerUsers = (request) =>
          _Backend._json(request, 500, {'message': 'id-secret-1'});
      await run();

      expect(logs, isNotEmpty);
      for (final line in logs) {
        for (final secret in secrets) {
          expect(line, isNot(contains(secret)), reason: line);
        }
      }
    });
  });

  group('personNameForPush', () {
    test('trims a name', () {
      expect(PushNotificationService.personNameForPush('  Kim '), 'Kim');
    });

    test('null for no name, an empty one or an e-mail address', () {
      for (final name in [null, '', '   ', 'kim@example.org', ' a@b ']) {
        expect(PushNotificationService.personNameForPush(name), isNull);
      }
    });
  });
}
