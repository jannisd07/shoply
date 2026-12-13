import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shoply/data/repositories/list_repository.dart';
import 'package:shoply/data/services/supabase_service.dart';
import 'package:shoply/presentation/screens/lists/widgets/share_members.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A tiny PostgREST for the G8 server rights: `shopping_lists`,
/// `list_members` and `users` (GET with `eq.` / `in.` filters, POST insert)
/// plus the RPCs `join_list_with_code` and `get_public_profiles`.
/// Every request is recorded as "METHOD name?query".
class _Server {
  final List<Map<String, dynamic>> lists = [];
  final List<Map<String, dynamic>> members = [];

  /// Whole `users` rows, private columns included, by id.
  final Map<String, Map<String, dynamic>> users = {};

  final List<String> requests = [];
  final List<Map<String, dynamic>> inserts = [];
  final List<Map<String, dynamic>> rpcBodies = [];

  /// RPC names that answer "could not find the function" (PGRST202).
  final Set<String> missing = {};

  /// What `join_list_with_code` answers, as a JSON-encodable value.
  Object? joinAnswer;

  /// When set, `join_list_with_code` fails with this status and body.
  (int, Map<String, dynamic>)? joinFailure;

  /// When set, `get_public_profiles` fails with this status and body.
  (int, Map<String, dynamic>)? profilesFailure;

  http.Response _json(int status, Object? body, http.Request request) =>
      http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json'},
        request: request,
      );

  Future<http.Response> handle(http.Request request) async {
    final name = request.url.pathSegments.last;
    requests.add('${request.method} $name?${request.url.query}');

    if (request.url.path.contains('/rpc/')) {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      rpcBodies.add({'fn': name, ...body});
      if (missing.contains(name)) {
        return _json(404, {
          'code': 'PGRST202',
          'details': null,
          'hint': null,
          'message':
              'Could not find the function public.$name(p_code) in the schema cache',
        }, request);
      }
      if (name == 'join_list_with_code') {
        final failure = joinFailure;
        if (failure != null) return _json(failure.$1, failure.$2, request);
        return _json(200, joinAnswer, request);
      }
      if (name == 'get_public_profiles') {
        final failure = profilesFailure;
        if (failure != null) return _json(failure.$1, failure.$2, request);
        final ids = (body['p_ids'] as List).cast<String>();
        return _json(200, [
          for (final id in ids)
            if (users[id] case final row?)
              {
                'id': id,
                'display_name': row['display_name'],
                'avatar_url': row['avatar_url'],
              },
        ], request);
      }
      return _json(404, {'code': 'PGRST202', 'message': name}, request);
    }

    if (request.method == 'POST') {
      inserts.add({
        'table': name,
        ...jsonDecode(request.body) as Map<String, dynamic>,
      });
      return http.Response('', 201, request: request);
    }

    final rows = switch (name) {
      'shopping_lists' => lists,
      'list_members' => members,
      'users' => users.values.toList(),
      _ => <Map<String, dynamic>>[],
    };
    final params = request.url.queryParameters;
    final select = params['select'];
    bool matches(Map<String, dynamic> row) {
      for (final entry in params.entries) {
        final value = entry.value;
        if (value.startsWith('eq.')) {
          if ('${row[entry.key]}' != value.substring(3)) return false;
        } else if (value.startsWith('in.(')) {
          final wanted = value
              .substring(4, value.length - 1)
              .split(',')
              .map((s) => s.replaceAll('"', ''));
          if (!wanted.contains('${row[entry.key]}')) return false;
        }
      }
      return true;
    }

    Map<String, dynamic> project(Map<String, dynamic> row) {
      if (select == null || select == '*' || select.contains('(')) return row;
      final columns = select.split(',');
      return {
        for (final entry in row.entries)
          if (columns.contains(entry.key)) entry.key: entry.value,
      };
    }

    return _json(200, [
      for (final row in rows)
        if (matches(row)) project(row),
    ], request);
  }

  int count(String prefix) =>
      requests.where((r) => r.startsWith(prefix)).length;
}

class _FakeSupabase implements SupabaseService {
  _FakeSupabase(this.client, {this.userId = 'kid'});

  @override
  final SupabaseClient client;

  final String? userId;

  @override
  User? get currentUser => userId == null
      ? null
      : User(
          id: userId!,
          appMetadata: const {},
          userMetadata: const {},
          aud: 'authenticated',
          createdAt: '2026-11-28T00:00:00Z',
        );

  @override
  PostgrestQueryBuilder from(String table) => client.from(table);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Server server;
  late SupabaseClient client;

  final list = {
    'id': 'l1',
    'name': 'Familie',
    'owner_id': 'owner',
    'share_code': 'AB3X9K',
    'is_shared': true,
    'created_at': '2026-11-01T08:00:00Z',
    'updated_at': '2026-11-01T08:00:00Z',
  };

  ListRepository repo({String? userId = 'kid'}) =>
      ListRepository(supabase: _FakeSupabase(client, userId: userId));

  setUp(() {
    server = _Server();
    client = SupabaseClient(
      'http://localhost:54321',
      'anon',
      httpClient: MockClient(server.handle),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    server.lists.add({...list});
    server.members.addAll([
      {
        'id': 'm1',
        'list_id': 'l1',
        'user_id': 'owner',
        'role': 'owner',
        'joined_at': '2026-11-01T08:00:00',
      },
      {
        'id': 'm2',
        'list_id': 'l1',
        'user_id': 'kid',
        'role': 'member',
        'joined_at': '2026-11-02T09:30:00',
      },
    ]);
    server.users['owner'] = {
      'id': 'owner',
      'display_name': 'Mama',
      'avatar_url': 'https://img/mama.png',
      'email': 'mama@example.org',
      'fcm_token': 'secret',
      'allergies': ['nuts'],
    };
    server.users['kid'] = {
      'id': 'kid',
      'display_name': ' Kim ',
      'avatar_url': null,
      'email': 'kim@example.org',
      'fcm_token': 'secret-2',
    };
    server.joinAnswer = {'list': list, 'joined': true};
  });

  group('joinListWithCode through the RPC', () {
    test('asks the server once, with the normalised code', () async {
      final joined = await repo().joinListWithCode(' ab3-x9k ');

      expect(joined?.id, 'l1');
      expect(joined?.name, 'Familie');
      expect(server.requests, hasLength(1));
      expect(server.requests.single, startsWith('POST join_list_with_code'));
      expect(server.rpcBodies.single, {
        'fn': 'join_list_with_code',
        'p_code': 'AB3X9K',
      });
    });

    test('no list has the code: null', () async {
      server.joinAnswer = null;

      expect(await repo().joinListWithCode('AB3X9K'), isNull);
      expect(server.requests, hasLength(1));
    });

    test('already a member (joined false) still returns the list', () async {
      server.joinAnswer = {'list': list, 'joined': false};

      final joined = await repo().joinListWithCode('AB3X9K');

      expect(joined?.id, 'l1');
      expect(server.requests, hasLength(1));
    });

    test('the result says whether this call added the person', () async {
      expect((await repo().joinListWithCodeResult('AB3X9K'))?.joined, isTrue);
      server.joinAnswer = {'list': list, 'joined': false};
      final again = await repo().joinListWithCodeResult('AB3X9K');
      expect(again?.list.id, 'l1');
      expect(again?.joined, isFalse);
    });

    test('writes nothing itself: no select, no insert', () async {
      await repo().joinListWithCode('AB3X9K');

      expect(server.count('GET'), 0);
      expect(server.inserts, isEmpty);
    });

    test('an invalid code makes no request', () async {
      expect(await repo().joinListWithCode('AB3'), isNull);
      expect(await repo().joinListWithCode(' '), isNull);
      expect(server.requests, isEmpty);
    });

    test('throws when nobody is signed in, without a request', () async {
      await expectLater(
        repo(userId: null).joinListWithCode('AB3X9K'),
        throwsException,
      );
      expect(server.requests, isEmpty);
    });

    test(
      'too many wrong guesses (P0001) are thrown, not worked around',
      () async {
        server.joinFailure = (
          400,
          {
            'code': 'P0001',
            'details': null,
            'hint': null,
            'message': 'too_many_attempts',
          },
        );
        final repository = repo();

        await expectLater(
          repository.joinListWithCode('AB3X9K'),
          throwsA(
            isA<PostgrestException>()
                .having((e) => e.code, 'code', 'P0001')
                .having((e) => e.message, 'message', 'too_many_attempts'),
          ),
        );
        // No old way as a workaround, and the RPC is asked again next time.
        expect(server.count('GET'), 0);
        expect(server.inserts, isEmpty);
        server.joinFailure = null;
        expect(await repository.joinListWithCode('AB3X9K'), isNotNull);
        expect(server.count('POST join_list_with_code'), 2);
      },
    );

    test(
      'a 42883 about another function is thrown, not worked around',
      () async {
        server.joinFailure = (
          404,
          {
            'code': '42883',
            'message':
                'function public.g8_guard_member_insert() does not exist',
          },
        );

        await expectLater(
          repo().joinListWithCode('AB3X9K'),
          throwsA(
            isA<PostgrestException>().having((e) => e.code, 'code', '42883'),
          ),
        );
        expect(server.count('GET'), 0);
        expect(server.inserts, isEmpty);
      },
    );

    test('a 42883 about this function takes the old way', () async {
      server.members.removeWhere((m) => m['user_id'] == 'kid');
      server.joinFailure = (
        404,
        {
          'code': '42883',
          'message': 'function public.join_list_with_code(text) does not exist',
        },
      );

      final joined = await repo().joinListWithCode('AB3X9K');

      expect(joined?.id, 'l1');
      expect(server.inserts, hasLength(1));
    });

    test('a server fault (500) is thrown, not worked around', () async {
      server.joinFailure = (500, {'message': 'boom'});

      await expectLater(
        repo().joinListWithCode('AB3X9K'),
        throwsA(isA<PostgrestException>()),
      );
      expect(server.count('GET'), 0);
      expect(server.inserts, isEmpty);
    });

    test('an answer of an unknown shape is an error, not a success', () async {
      for (final answer in <Object?>[
        {'joined': true},
        {'list': 'nope', 'joined': true},
        ['l1'],
        'ok',
      ]) {
        server.joinAnswer = answer;
        await expectLater(
          repo().joinListWithCode('AB3X9K'),
          throwsStateError,
          reason: '$answer',
        );
      }
    });
  });

  group('joinListWithCode before the migration', () {
    setUp(() => server.missing.add('join_list_with_code'));

    test('takes the old way: select by code, then insert as member', () async {
      server.members.removeWhere((m) => m['user_id'] == 'kid');

      final joined = await repo().joinListWithCode('ab3x9k');

      expect(joined?.id, 'l1');
      expect(server.requests.first, startsWith('POST join_list_with_code'));
      expect(
        server.requests.where((r) => r.startsWith('GET shopping_lists')),
        hasLength(1),
      );
      expect(server.requests[1], contains('share_code=eq.AB3X9K'));
      expect(server.inserts, [
        {
          'table': 'list_members',
          'list_id': 'l1',
          'user_id': 'kid',
          'role': 'member',
        },
      ]);
    });

    test('no list with the code: null, nothing inserted', () async {
      server.lists.clear();

      expect(await repo().joinListWithCode('AB3X9K'), isNull);
      expect(server.inserts, isEmpty);
    });

    test('already a member: the list, no second insert', () async {
      final joined = await repo().joinListWithCodeResult('AB3X9K');

      expect(joined?.list.id, 'l1');
      expect(joined?.joined, isFalse);
      expect(server.inserts, isEmpty);
    });

    test(
      'the owner without a member row: joined false, nothing inserted',
      () async {
        server.members.removeWhere((m) => m['user_id'] == 'owner');

        final joined = await repo(
          userId: 'owner',
        ).joinListWithCodeResult('AB3X9K');

        expect(joined?.joined, isFalse);
        expect(server.inserts, isEmpty);
      },
    );

    test('a new member: joined true', () async {
      server.members.removeWhere((m) => m['user_id'] == 'kid');

      expect((await repo().joinListWithCodeResult('AB3X9K'))?.joined, isTrue);
    });

    test('is remembered: the second join makes no RPC request', () async {
      server.members.removeWhere((m) => m['user_id'] == 'kid');
      final repository = repo();

      await repository.joinListWithCode('AB3X9K');
      await repository.joinListWithCode('AB3X9K');

      expect(server.count('POST join_list_with_code'), 1);
      expect(server.count('GET shopping_lists'), 2);
    });
  });

  group('getListMembers', () {
    test('rows and profiles in two steps, in the old shape', () async {
      final rows = await repo().getListMembers('l1');

      expect(rows, hasLength(2));
      final owner = rows.firstWhere((r) => r['user_id'] == 'owner');
      expect(owner['role'], 'owner');
      expect(owner['list_id'], 'l1');
      expect(owner['joined_at'], '2026-11-01T08:00:00');
      expect(owner['user'], {
        'id': 'owner',
        'display_name': 'Mama',
        'avatar_url': 'https://img/mama.png',
      });
      final kid = rows.firstWhere((r) => r['user_id'] == 'kid');
      expect(kid['user'], {
        'id': 'kid',
        'display_name': 'Kim',
        'avatar_url': null,
      });
    });

    test(
      'the members select has no users embed and no private column',
      () async {
        await repo().getListMembers('l1');

        final select = server.requests.firstWhere(
          (r) => r.startsWith('GET list_members'),
        );
        expect(select, isNot(contains('users')));
        expect(select, contains('list_id=eq.l1'));
        expect(
          Uri.decodeQueryComponent(select),
          contains('select=id,list_id,user_id,role,joined_at'),
        );
        expect(server.count('GET users'), 0);
        expect(server.rpcBodies.single, {
          'fn': 'get_public_profiles',
          'p_ids': ['owner', 'kid'],
        });
      },
    );

    test('nothing private is in the result', () async {
      final rows = await repo().getListMembers('l1');

      final text = jsonEncode(rows);
      expect(text, isNot(contains('mama@example.org')));
      expect(text, isNot(contains('secret')));
      expect(text, isNot(contains('allergies')));
    });

    test('a person without a visible profile gets user: null', () async {
      server.users.remove('kid');

      final rows = await repo().getListMembers('l1');

      expect(rows.firstWhere((r) => r['user_id'] == 'kid')['user'], isNull);
      expect(
        (rows.firstWhere((r) => r['user_id'] == 'owner')['user']
            as Map)['display_name'],
        'Mama',
      );
    });

    test('a list without members asks no profiles', () async {
      server.members.clear();

      expect(await repo().getListMembers('l1'), isEmpty);
      expect(server.rpcBodies, isEmpty);
    });

    test(
      'before the migration the names come from users, public columns only',
      () async {
        server.missing.add('get_public_profiles');

        final rows = await repo().getListMembers('l1');

        final select = server.requests.firstWhere(
          (r) => r.startsWith('GET list_members'),
        );
        expect(Uri.decodeQueryComponent(select), isNot(contains('users(')));
        expect(
          Uri.decodeQueryComponent(
            server.requests.firstWhere((r) => r.startsWith('GET users')),
          ),
          contains('select=id,display_name,avatar_url'),
        );
        expect(rows.firstWhere((r) => r['user_id'] == 'owner')['user'], {
          'id': 'owner',
          'display_name': 'Mama',
          'avatar_url': 'https://img/mama.png',
        });
      },
    );

    test('a failing name lookup fails the whole call', () async {
      server.profilesFailure = (
        403,
        {'code': '42501', 'message': 'permission denied'},
      );

      await expectLater(
        repo().getListMembers('l1'),
        throwsA(isA<PostgrestException>()),
      );
    });

    test('ListMember.fromRow reads the result as before', () async {
      final rows = await repo().getListMembers('l1');

      final members = sortMembers([
        for (final r in rows) ListMember.fromRow(r),
      ]);

      expect(members.map((m) => m.name), ['Mama', 'Kim']);
      expect(members.first.isOwner, isTrue);
      expect(members.last.userId, 'kid');
      expect(members.last.joinedAt, DateTime.parse('2026-11-02T09:30:00'));
    });
  });

  group('joinPushText', () {
    test('German joiner: German title and body', () {
      final text = ListRepository.joinPushText(
        language: 'de',
        memberName: 'Kim',
        listName: 'Familie',
      );
      expect(text.title, 'Neues Mitglied');
      expect(text.body, 'Kim ist „Familie“ beigetreten');
    });

    test('English joiner: English title and body', () {
      final text = ListRepository.joinPushText(
        language: 'en',
        memberName: 'Kim',
        listName: 'Family',
      );
      expect(text.title, 'New member');
      expect(text.body, 'Kim joined "Family"');
    });

    test('a joiner without a usable name is "Jemand" / "Someone"', () {
      for (final name in [null, '', '  ', 'kim@example.org']) {
        expect(
          ListRepository.joinPushText(
            language: 'de',
            memberName: name,
            listName: 'Familie',
          ).body,
          'Jemand ist „Familie“ beigetreten',
          reason: '$name',
        );
        expect(
          ListRepository.joinPushText(
            language: 'en',
            memberName: name,
            listName: 'Family',
          ).body,
          'Someone joined "Family"',
          reason: '$name',
        );
      }
    });
  });
}
