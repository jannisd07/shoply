import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shoply/data/repositories/list_repository.dart';
import 'package:shoply/data/services/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A tiny PostgREST for `shopping_lists` and `list_members`: GET with
/// `col=eq.value` filters and DELETE (which answers the removed rows), plus
/// the RPC `join_list_with_code` (G8; [rpcMissing] switches it off, as before
/// the migration). Every request is recorded as "METHOD table?query".
class _Postgrest {
  final List<Map<String, dynamic>> lists = [];
  final List<Map<String, dynamic>> members = [];
  final List<String> requests = [];

  /// The `p_code` of every `join_list_with_code` call.
  final List<String> joinCodes = [];

  /// The RPC answers "could not find the function" (PGRST202).
  bool rpcMissing = false;

  Future<http.Response> handle(http.Request request) async {
    final table = request.url.pathSegments.last;
    requests.add('${request.method} $table?${request.url.query}');
    http.Response ok(Object? body) => http.Response(
      jsonEncode(body),
      200,
      headers: {'content-type': 'application/json'},
      request: request,
    );
    if (request.url.path.contains('/rpc/')) {
      if (rpcMissing) {
        return http.Response(
          jsonEncode({
            'code': 'PGRST202',
            'details': null,
            'hint': null,
            'message':
                'Could not find the function public.$table(p_code) in the schema cache',
          }),
          404,
          headers: {'content-type': 'application/json'},
          request: request,
        );
      }
      final code =
          (jsonDecode(request.body) as Map<String, dynamic>)['p_code']
              as String;
      joinCodes.add(code);
      final found = lists.where((l) => l['share_code'] == code).firstOrNull;
      return ok(found == null ? null : {'list': found, 'joined': true});
    }
    final rows = switch (table) {
      'shopping_lists' => lists,
      'list_members' => members,
      _ => <Map<String, dynamic>>[],
    };
    final filters = <String, String>{
      for (final e in request.url.queryParameters.entries)
        if (e.value.startsWith('eq.')) e.key: e.value.substring(3),
    };
    bool matches(Map<String, dynamic> row) =>
        filters.entries.every((f) => '${row[f.key]}' == f.value);
    final found = rows.where(matches).toList();
    if (request.method == 'DELETE') rows.removeWhere(matches);
    return ok(found);
  }

  int count(String prefix) =>
      requests.where((r) => r.startsWith(prefix)).length;
}

class _FakeSupabase implements SupabaseService {
  _FakeSupabase(this.client, {this.userId = 'owner'});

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
  group('normalizeShareCode', () {
    test('upper-cases and drops spaces and dashes', () {
      expect(ListRepository.normalizeShareCode('ab3x9k'), 'AB3X9K');
      expect(ListRepository.normalizeShareCode('  ab3 x9k '), 'AB3X9K');
      expect(ListRepository.normalizeShareCode('AB3-X9K'), 'AB3X9K');
      expect(ListRepository.normalizeShareCode('ab3–x9k'), 'AB3X9K');
      expect(ListRepository.normalizeShareCode('AB3 X9K\n'), 'AB3X9K');
      expect(ListRepository.normalizeShareCode('​AB3X9K'), 'AB3X9K');
      expect(ListRepository.normalizeShareCode('482 913'), '482913');
    });

    test('null for anything that is no six-character code', () {
      expect(ListRepository.normalizeShareCode(''), isNull);
      expect(ListRepository.normalizeShareCode('   '), isNull);
      expect(ListRepository.normalizeShareCode('AB3X9'), isNull);
      expect(ListRepository.normalizeShareCode('AB3X9K7'), isNull);
      expect(ListRepository.normalizeShareCode('AB3_X9K'), isNull);
      expect(ListRepository.normalizeShareCode('ÄB3X9K'), isNull);
      expect(ListRepository.normalizeShareCode('AB3X9K%'), isNull);
    });

    test('every generated code passes unchanged', () {
      expect(ListRepository.shareCodeLength, 6);
      expect(ListRepository.normalizeShareCode('Z9Z9Z9'), 'Z9Z9Z9');
    });

    test('new codes have no 0/O or 1/I to mix up (G11)', () {
      final random = Random(7);
      for (var i = 0; i < 500; i++) {
        final code = ListRepository.generateRandomCode(random);
        expect(code, hasLength(ListRepository.shareCodeLength));
        expect(code, isNot(matches(RegExp('[0O1I]'))));
        expect(ListRepository.normalizeShareCode(code), code);
      }
    });
  });

  group('with a fake server', () {
    late _Postgrest db;
    late SupabaseClient client;

    ListRepository repo({String? userId = 'owner'}) =>
        ListRepository(supabase: _FakeSupabase(client, userId: userId));

    setUp(() {
      db = _Postgrest();
      client = SupabaseClient(
        'http://localhost:54321',
        'anon',
        httpClient: MockClient(db.handle),
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      db.lists.add({
        'id': 'l1',
        'name': 'Familie',
        'owner_id': 'owner',
        'share_code': 'AB3X9K',
        'created_at': '2026-11-01T08:00:00Z',
        'updated_at': '2026-11-01T08:00:00Z',
      });
      db.members.addAll([
        {'list_id': 'l1', 'user_id': 'owner', 'role': 'owner'},
        {'list_id': 'l1', 'user_id': 'kid', 'role': 'member'},
      ]);
    });

    group('joinListWithCode', () {
      test('an invalid code returns null without a request', () async {
        expect(await repo(userId: 'kid').joinListWithCode('AB3'), isNull);
        expect(await repo(userId: 'kid').joinListWithCode(' '), isNull);
        expect(db.requests, isEmpty);
      });

      test('asks the server with the code normalised', () async {
        final list = await repo(userId: 'kid').joinListWithCode(' ab3-x9k ');
        expect(list?.id, 'l1');
        expect(db.requests, ['POST join_list_with_code?']);
        expect(db.joinCodes, ['AB3X9K']);
      });

      test('looks the code up normalised before the migration', () async {
        db.rpcMissing = true;
        final list = await repo(userId: 'kid').joinListWithCode(' ab3-x9k ');
        expect(list?.id, 'l1');
        expect(db.requests.first, startsWith('POST join_list_with_code'));
        expect(db.requests[1], contains('share_code=eq.AB3X9K'));
      });

      test('a code no list has is null', () async {
        expect(await repo(userId: 'kid').joinListWithCode('ZZZZZZ'), isNull);
        expect(db.joinCodes, ['ZZZZZZ']);
      });

      test('throws when nobody is signed in', () async {
        await expectLater(
          repo(userId: null).joinListWithCode('AB3X9K'),
          throwsException,
        );
      });
    });

    group('removeMember', () {
      test('the owner removes a member', () async {
        await repo().removeMember('l1', 'kid');
        expect(db.members.map((m) => m['user_id']), ['owner']);
        expect(db.count('DELETE list_members'), 1);
      });

      test('the owner row cannot be removed', () async {
        await expectLater(
          repo().removeMember('l1', 'owner'),
          throwsArgumentError,
        );
        expect(db.count('DELETE'), 0);
        expect(db.members, hasLength(2));
      });

      test('a member cannot remove anyone', () async {
        db.members.add({'list_id': 'l1', 'user_id': 'aunt', 'role': 'member'});
        await expectLater(
          repo(userId: 'kid').removeMember('l1', 'aunt'),
          throwsStateError,
        );
        expect(db.count('DELETE'), 0);
      });

      test('nothing removed is an error', () async {
        await expectLater(
          repo().removeMember('l1', 'stranger'),
          throwsStateError,
        );
      });

      test('throws when nobody is signed in', () async {
        await expectLater(
          repo(userId: null).removeMember('l1', 'kid'),
          throwsException,
        );
        expect(db.requests, isEmpty);
      });
    });

    group('leaveList', () {
      test('a member leaves', () async {
        await repo(userId: 'kid').leaveList('l1');
        expect(db.members.map((m) => m['user_id']), ['owner']);
      });

      test('the owner cannot leave their own list', () async {
        await expectLater(repo().leaveList('l1'), throwsStateError);
        expect(db.count('DELETE'), 0);
        expect(db.members, hasLength(2));
      });
    });
  });
}
