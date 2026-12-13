import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shoply/data/services/public_profile_service.dart';
import 'package:shoply/data/services/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A tiny PostgREST for `public.users` and its RPC `get_public_profiles`.
/// Every request is recorded as "METHOD name?query"; RPC bodies are kept.
class _Server {
  /// Whole `users` rows, private columns included, by id.
  final Map<String, Map<String, dynamic>> users = {};

  /// RPC names that answer "could not find the function" (PGRST202).
  final Set<String> missing = {};

  /// When set, `get_public_profiles` answers this instead of the profiles.
  http.Response? rpcOverride;

  final List<String> requests = [];
  final List<Map<String, dynamic>> rpcBodies = [];
  final List<String> selects = [];

  static http.Response json(int status, Object? body, http.Request request) =>
      http.Response(
        jsonEncode(body),
        status,
        headers: {'content-type': 'application/json'},
        request: request,
      );

  static http.Response notFound(
    String name,
    http.Request request,
  ) => json(404, {
    'code': 'PGRST202',
    'details': null,
    'hint': null,
    'message':
        'Could not find the function public.$name(p_ids) in the schema cache',
  }, request);

  Future<http.Response> handle(http.Request request) async {
    final name = request.url.pathSegments.last;
    requests.add('${request.method} $name?${request.url.query}');

    if (request.url.path.contains('/rpc/')) {
      rpcBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
      if (missing.contains(name)) return notFound(name, request);
      if (rpcOverride != null) return rpcOverride!;
      final ids = (rpcBodies.last['p_ids'] as List).cast<String>();
      return json(200, [
        for (final id in ids)
          if (users[id] case final row?)
            {
              'id': id,
              'display_name': row['display_name'],
              'avatar_url': row['avatar_url'],
            },
      ], request);
    }

    // Fallback: GET /users?select=id,display_name,avatar_url&id=in.("a","b")
    selects.add(request.url.queryParameters['select'] ?? '');
    final columns = (request.url.queryParameters['select'] ?? '*').split(',');
    final filter = request.url.queryParameters['id'] ?? '';
    final ids = filter.startsWith('in.(')
        ? filter
              .substring(4, filter.length - 1)
              .split(',')
              .map((s) => s.replaceAll('"', ''))
              .toList()
        : <String>[];
    return json(200, [
      for (final id in ids)
        if (users[id] case final row?)
          {
            for (final entry in row.entries)
              if (columns.contains(entry.key)) entry.key: entry.value,
          },
    ], request);
  }

  int count(String prefix) =>
      requests.where((r) => r.startsWith(prefix)).length;
}

class _FakeSupabase implements SupabaseService {
  _FakeSupabase(this.client);

  @override
  final SupabaseClient client;

  @override
  PostgrestQueryBuilder from(String table) => client.from(table);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Server server;
  late PublicProfileService service;

  setUp(() {
    server = _Server();
    final client = SupabaseClient(
      'http://localhost:54321',
      'anon',
      httpClient: MockClient(server.handle),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    service = PublicProfileService(supabase: _FakeSupabase(client));
    server.users['anna'] = {
      'id': 'anna',
      'display_name': '  Anna ',
      'avatar_url': 'https://img/anna.png',
      'email': 'anna@example.org',
      'fcm_token': 'secret-token',
    };
    server.users['ben'] = {
      'id': 'ben',
      'display_name': 'Ben',
      'avatar_url': null,
      'email': 'ben@example.org',
      'fcm_token': 'other-token',
    };
    server.users['blank'] = {
      'id': 'blank',
      'display_name': '   ',
      'avatar_url': null,
      'email': 'blank@example.org',
      'fcm_token': null,
    };
  });

  group('fetch with the RPC', () {
    test(
      'one request, profiles by id, names trimmed, empty name is null',
      () async {
        final profiles = await service.fetch(['anna', 'ben', 'blank']);

        expect(server.requests, hasLength(1));
        expect(server.requests.single, startsWith('POST get_public_profiles'));
        expect(server.rpcBodies.single, {
          'p_ids': ['anna', 'ben', 'blank'],
        });
        expect(profiles.keys, unorderedEquals(['anna', 'ben', 'blank']));
        expect(
          profiles['anna'],
          const PublicProfile(
            id: 'anna',
            displayName: 'Anna',
            avatarUrl: 'https://img/anna.png',
          ),
        );
        expect(profiles['ben']?.displayName, 'Ben');
        expect(profiles['ben']?.avatarUrl, isNull);
        expect(profiles['blank']?.displayName, isNull);
      },
    );

    test('people the server does not return are not in the map', () async {
      final profiles = await service.fetch(['anna', 'nobody']);
      expect(profiles.keys, ['anna']);
    });

    test('nothing to ask makes no request', () async {
      expect(await service.fetch(const []), isEmpty);
      expect(await service.fetch(['', '  ']), isEmpty);
      expect(server.requests, isEmpty);
    });

    test('repeated and blank ids are asked once', () async {
      await service.fetch(['anna', 'anna', '', ' ben ', 'ben']);
      expect(server.rpcBodies.single['p_ids'], ['anna', 'ben']);
    });

    test('250 ids go out in three requests of at most 100', () async {
      final ids = [for (var i = 0; i < 250; i++) 'id$i'];
      await service.fetch(ids);

      expect(PublicProfileService.maxIdsPerCall, 100);
      expect(server.count('POST get_public_profiles'), 3);
      expect(
        [for (final body in server.rpcBodies) (body['p_ids'] as List).length],
        [100, 100, 50],
      );
      expect([for (final body in server.rpcBodies) ...body['p_ids']], ids);
    });

    test('an empty answer or null is no profiles', () async {
      server.rpcOverride = _Server.json(200, null, http.Request('POST', Uri()));
      expect(await service.fetch(['anna']), isEmpty);
      server.rpcOverride = _Server.json(200, [], http.Request('POST', Uri()));
      expect(await service.fetch(['anna']), isEmpty);
    });

    test('an answer that is no list is an error, not a fallback', () async {
      server.rpcOverride = _Server.json(200, {
        'oops': true,
      }, http.Request('POST', Uri()));
      await expectLater(service.fetch(['anna']), throwsStateError);
      expect(server.count('GET'), 0);
    });
  });

  group('fetch before the migration', () {
    test('reads users with the three public columns only', () async {
      server.missing.add('get_public_profiles');

      final profiles = await service.fetch(['anna', 'ben']);

      expect(server.selects, ['id,display_name,avatar_url']);
      expect(profiles['anna']?.displayName, 'Anna');
      expect(profiles['ben']?.displayName, 'Ben');
      expect(server.count('GET users'), 1);
    });

    test('is remembered: the second fetch makes no RPC request', () async {
      server.missing.add('get_public_profiles');

      await service.fetch(['anna']);
      await service.fetch(['ben']);

      expect(server.count('POST get_public_profiles'), 1);
      expect(server.count('GET users'), 2);
    });

    test('42883 about this function counts as missing as well', () async {
      server.rpcOverride = _Server.json(404, {
        'code': '42883',
        'message': 'function public.get_public_profiles(uuid[]) does not exist',
      }, http.Request('POST', Uri()));

      final profiles = await service.fetch(['anna']);

      expect(profiles['anna']?.displayName, 'Anna');
      expect(server.count('GET users'), 1);
    });

    test('a 42883 about another function is a fault, no fallback', () async {
      server.rpcOverride = _Server.json(404, {
        'code': '42883',
        'message': 'function public.some_helper(uuid) does not exist',
      }, http.Request('POST', Uri()));

      await expectLater(
        service.fetch(['anna']),
        throwsA(
          isA<PostgrestException>().having((e) => e.code, 'code', '42883'),
        ),
      );
      expect(server.count('GET users'), 0);

      // Not remembered either: the RPC is asked again.
      server.rpcOverride = null;
      expect((await service.fetch(['anna']))['anna']?.displayName, 'Anna');
      expect(server.count('POST get_public_profiles'), 2);
    });

    test(
      'missing found on the first of three chunks serves the rest directly',
      () async {
        server.missing.add('get_public_profiles');
        final ids = [for (var i = 0; i < 250; i++) 'id$i'];

        await service.fetch(ids);

        expect(server.count('POST get_public_profiles'), 1);
        expect(server.count('GET users'), 3);
      },
    );
  });

  group('errors', () {
    test('a refusal (42501) is thrown, no fallback, not remembered', () async {
      server.rpcOverride = _Server.json(403, {
        'code': '42501',
        'message': 'permission denied',
      }, http.Request('POST', Uri()));

      await expectLater(
        service.fetch(['anna']),
        throwsA(
          isA<PostgrestException>().having((e) => e.code, 'code', '42501'),
        ),
      );
      expect(server.count('GET users'), 0);

      // The next call asks the RPC again.
      server.rpcOverride = null;
      expect((await service.fetch(['anna']))['anna']?.displayName, 'Anna');
      expect(server.count('POST get_public_profiles'), 2);
    });

    test('a server fault (500) is thrown', () async {
      server.rpcOverride = _Server.json(500, {
        'message': 'boom',
      }, http.Request('POST', Uri()));

      await expectLater(
        service.fetch(['anna']),
        throwsA(isA<PostgrestException>()),
      );
      expect(server.count('GET users'), 0);
    });
  });

  group('displayName', () {
    test('the trimmed name of one person', () async {
      expect(await service.displayName('anna'), 'Anna');
      expect(server.rpcBodies.single['p_ids'], ['anna']);
    });

    test('null for an unknown person and for an empty name', () async {
      expect(await service.displayName('nobody'), isNull);
      expect(await service.displayName('blank'), isNull);
    });

    test('null without a request for an empty id', () async {
      expect(await service.displayName(' '), isNull);
      expect(server.requests, isEmpty);
    });
  });
}
