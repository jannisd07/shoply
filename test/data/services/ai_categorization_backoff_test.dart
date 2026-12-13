// Background AI (task `categorize` after an item is added, task `recommend`)
// while Claude cannot answer. Adding an item never waits for Claude, every
// failure leaves the local category alone and throws nothing, and a server
// that keeps failing (tonight: no key, 502 provider_error) or a connection
// that is gone is not asked again for every item: the service pauses, the
// pause grows from 30 seconds to 5 minutes, and a success starts again.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/data/services/ai_categorization_service.dart';
import 'package:shoply/data/services/claude_service.dart';
import 'package:shoply/data/services/smart_categorization_service.dart';

/// A name no keyword and no knowledge base entry knows: a guess Claude is
/// asked about ('Zorbelwix' and 'Zorbel$i' are the ones the other tests use).
String _unknown(int i) => 'Zorbel$i';

const _second = Duration(seconds: 1);

Object _succeed(String task, Map<String, dynamic> input) {
  if (task == 'recommend') {
    return {
      'items': [
        {'name': 'Parmesan'},
      ],
    };
  }
  final count = (input['items'] as List).length;
  return {
    'items': [
      for (var i = 0; i < count; i++)
        {'category_id': 'snacks', 'confidence': 'high', 'brand': null},
    ],
  };
}

/// A [ClaudeService] that answers from a script instead of the network:
/// [outcome] returns either a [ClaudeException] (thrown, exactly as the real
/// service would) or the `result` object.
class _ScriptedClaude extends ClaudeService {
  _ScriptedClaude();

  final List<String> tasks = [];

  /// While set, every call waits for it: requests can be in flight together.
  Completer<void>? gate;

  Object Function(String task, Map<String, dynamic> input) outcome = _succeed;

  @override
  String get locale => 'en';

  @override
  Future<Map<String, dynamic>> run(
    String task,
    Map<String, dynamic> input, {
    required Duration timeout,
  }) async {
    tasks.add(task);
    final held = gate;
    if (held != null) await held.future;
    final result = outcome(task, input);
    if (result is ClaudeException) throw result;
    return result as Map<String, dynamic>;
  }
}

/// The service under test with a clock the test moves by hand.
class _Rig {
  _Rig() {
    service = AiCategorizationService.forTesting(
      claude: claude,
      local: SmartCategorizationService.forTesting(
        currentUserId: () => 'user-1',
      ),
      signedOut: signedOut.stream,
      now: () => now,
    );
    addTearDown(signedOut.close);
  }

  DateTime now = DateTime(2026, 12, 13, 10);
  final claude = _ScriptedClaude();
  final signedOut = StreamController<void>.broadcast();
  late final AiCategorizationService service;

  int get requests => claude.tasks.length;

  void fail(String code, {int? retryAfterS}) =>
      claude.outcome = (_, _) =>
          ClaudeException(code, retryAfterS: retryAfterS);

  void succeed() => claude.outcome = _succeed;

  void wait(Duration duration) => now = now.add(duration);
}

/// One way the server or the connection fails, and what the service does:
/// [pause] is how long after the failure no request is made, [allTasks]
/// whether the other task is held back too.
typedef _Failure = ({
  String code,
  int? retryAfterS,
  Duration pause,
  bool allTasks,
});

final _firstStep = AiCategorizationService.failureBackoff.first;

final _failures = <_Failure>[
  (
    code: 'provider_error',
    retryAfterS: null,
    pause: _firstStep,
    allTasks: false,
  ),
  (
    code: 'quota_exceeded',
    retryAfterS: 3600,
    pause: const Duration(hours: 1),
    allTasks: false,
  ),
  (
    code: 'ai_disabled',
    retryAfterS: null,
    pause: AiCategorizationService.aiDisabledPause,
    allTasks: false,
  ),
  (
    code: 'rate_limited',
    retryAfterS: 20,
    pause: const Duration(seconds: 20),
    allTasks: true,
  ),
  (code: 'network_error', retryAfterS: null, pause: _firstStep, allTasks: true),
  (code: 'timeout', retryAfterS: null, pause: _firstStep, allTasks: true),
  (code: 'unauthorized', retryAfterS: null, pause: _firstStep, allTasks: true),
  (code: 'not_signed_in', retryAfterS: null, pause: _firstStep, allTasks: true),
  (code: 'bad_request', retryAfterS: null, pause: _firstStep, allTasks: false),
];

AiCategorizationService _wired(
  Future<http.Response> Function() reply,
  void Function() onRequest,
  DateTime Function() now,
) => AiCategorizationService.forTesting(
  claude: ClaudeService(
    httpClientFactory: () => MockClient((request) {
      onRequest();
      return reply();
    }),
    accessToken: () async => 'jwt',
    locale: () => 'en',
    endpoint: Uri.parse('https://project.test/functions/v1/ai'),
    anonKey: 'anon',
  ),
  local: SmartCategorizationService.forTesting(currentUserId: () => 'user-1'),
  signedOut: const Stream<void>.empty(),
  now: now,
);

http.Response _json(int status, Map<String, dynamic> body) =>
    http.Response(jsonEncode(body), status);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('adding an item never waits for Claude', () {
    test(
      'the local category is there while the request is still out',
      () async {
        final rig = _Rig();
        rig.claude.gate = Completer<void>();

        final pending = rig.service.refineCategory('Zorbelwix');
        await pumpEventQueue();
        expect(rig.requests, 1);

        // What the add path uses (item_repository: categorizeLocal) answers at
        // once, and the refinement is a future nobody has to wait for.
        expect(rig.service.categorizeLocal('Zorbelwix'), 'other');
        expect(rig.service.categorizeLocal('Milch'), 'dairy');
        var done = false;
        unawaited(pending.then((_) => done = true));
        await pumpEventQueue();
        expect(done, isFalse);

        rig.claude.gate!.complete();
        expect(await pending, 'snacks');
        expect(rig.service.categorizeLocal('Zorbelwix'), 'snacks');
      },
    );

    test('a confident local answer asks nothing at all', () async {
      final rig = _Rig();

      expect(await rig.service.refineCategory('Milch'), isNull);
      expect(await rig.service.categorizeBatch(['Milch', 'Tiefkühlerbsen']), {
        'Milch': 'dairy',
        'Tiefkühlerbsen': 'frozen',
      });
      expect(rig.requests, 0);
    });
  });

  for (final failure in _failures) {
    final code = failure.code;

    group('$code:', () {
      _Rig failing() => _Rig()..fail(code, retryAfterS: failure.retryAfterS);

      test(
        'refineCategory returns null, never throws, the local answer stays',
        () async {
          final rig = failing();
          final before = rig.service.categorizeLocal('Zorbelwix');

          expect(await rig.service.refineCategory('Zorbelwix'), isNull);

          expect(before, 'other');
          expect(rig.service.categorizeLocal('Zorbelwix'), before);
          expect(rig.claude.tasks, ['categorize']);
        },
      );

      test('categorizeBatch keeps every local answer', () async {
        final rig = failing();

        final result = await rig.service.categorizeBatch([
          'Milch',
          'Zorbelwix',
        ]);

        expect(result, {'Milch': 'dairy', 'Zorbelwix': 'other'});
        expect(rig.claude.tasks, ['categorize']);
      });

      test('categorizeItem falls back to the local answer', () async {
        final rig = failing();

        expect(await rig.service.categorizeItem('Zorbelwix'), 'other');
      });

      test(
        'recommendItems gives null, getSmartRecommendations gives none',
        () async {
          final rig = failing();

          expect(await rig.service.recommendItems(['Pasta']), isNull);
          expect(await rig.service.getSmartRecommendations(['Pasta']), isEmpty);

          // The second call is already inside the pause.
          expect(rig.claude.tasks, ['recommend']);
        },
      );

      test('no request within the pause, the next one after it', () async {
        final rig = failing();
        await rig.service.refineCategory(_unknown(0));
        expect(rig.requests, 1);

        rig.wait(failure.pause - _second);
        expect(await rig.service.refineCategory(_unknown(1)), isNull);
        expect(await rig.service.categorizeBatch([_unknown(2)]), {
          _unknown(2): rig.service.categorizeLocal(_unknown(2)),
        });
        expect(rig.requests, 1);

        rig.wait(_second * 2);
        await rig.service.refineCategory(_unknown(3));
        expect(rig.requests, 2);
      });

      test('${failure.allTasks ? 'holds back' : 'does not hold back'} '
          'the other task', () async {
        final rig = failing();
        await rig.service.refineCategory(_unknown(0));

        await rig.service.recommendItems(['Pasta']);

        expect(
          rig.claude.tasks,
          failure.allTasks ? ['categorize'] : ['categorize', 'recommend'],
        );
      });

      test('a success after the pause is used and asks on', () async {
        final rig = failing();
        await rig.service.refineCategory(_unknown(0));
        rig.wait(failure.pause + _second);
        rig.succeed();

        expect(await rig.service.refineCategory(_unknown(1)), 'snacks');
        expect(await rig.service.refineCategory(_unknown(2)), 'snacks');
        expect(await rig.service.recommendItems(['Pasta']), ['Parmesan']);

        expect(rig.claude.tasks, [
          'categorize',
          'categorize',
          'categorize',
          'recommend',
        ]);
      });
    });
  }

  group('the pause after failures with no end date', () {
    test('grows with every failure in a row, up to five minutes', () async {
      final rig = _Rig()..fail('provider_error');
      const steps = AiCategorizationService.failureBackoff;
      var requests = 0;

      for (var i = 0; i < steps.length + 2; i++) {
        await rig.service.refineCategory(_unknown(i));
        expect(rig.requests, ++requests, reason: 'failure ${i + 1} is asked');

        final pause = steps[i < steps.length ? i : steps.length - 1];
        rig.wait(pause - _second);
        await rig.service.refineCategory(_unknown(100 + i));
        expect(rig.requests, requests, reason: 'still paused after $pause');
        rig.wait(_second * 2);
      }
      expect(steps.last, const Duration(minutes: 5));
    });

    test('a success starts again at the first step', () async {
      final rig = _Rig()..fail('provider_error');
      await rig.service.refineCategory(_unknown(0)); // pause 30 s
      rig.wait(_firstStep + _second);
      await rig.service.refineCategory(_unknown(1)); // pause 1 min
      rig.wait(AiCategorizationService.failureBackoff[1] + _second);
      rig.succeed();
      expect(await rig.service.refineCategory(_unknown(2)), 'snacks');

      rig.fail('provider_error');
      await rig.service.refineCategory(_unknown(3)); // a first failure again
      expect(rig.requests, 4);
      rig.wait(_firstStep + _second);
      await rig.service.refineCategory(_unknown(4));

      expect(rig.requests, 5);
    });

    test('a success of any task ends the run of connection failures', () async {
      final rig = _Rig()..fail('network_error');
      await rig.service.refineCategory(_unknown(0)); // pause 30 s
      rig.wait(_firstStep + _second);
      await rig.service.refineCategory(_unknown(1)); // pause 1 min
      rig.wait(AiCategorizationService.failureBackoff[1] + _second);
      rig.succeed();
      expect(await rig.service.recommendItems(['Pasta']), ['Parmesan']);

      rig.fail('network_error');
      await rig.service.refineCategory(_unknown(2)); // a first failure again
      rig.wait(_firstStep + _second);
      await rig.service.refineCategory(_unknown(3));

      expect(rig.requests, 5);
    });

    test('requests in flight together count as one failure', () async {
      final rig = _Rig()..fail('provider_error');
      rig.claude.gate = Completer<void>();
      final pending = [
        for (var i = 0; i < 3; i++) rig.service.refineCategory(_unknown(i)),
      ];
      await pumpEventQueue();
      expect(rig.requests, 3);

      rig.claude.gate!.complete();
      await Future.wait(pending);
      rig.claude.gate = null;

      // Three failures counted as three would pause for two minutes.
      rig.wait(_firstStep + _second);
      await rig.service.refineCategory(_unknown(3));
      expect(rig.requests, 4);
    });

    test(
      'a batch of 130 unsure names stops after its first failed call',
      () async {
        final rig = _Rig()..fail('provider_error');
        final names = [for (var i = 0; i < 130; i++) _unknown(i)];

        final result = await rig.service.categorizeBatch(names);

        expect(rig.requests, 1);
        expect(result.keys, names);
      },
    );

    test('an answer in the wrong shape counts as provider_error', () async {
      final rig = _Rig();
      rig.claude.outcome = (_, _) => {'items': 'not a list'};

      expect(await rig.service.refineCategory(_unknown(0)), isNull);
      expect(await rig.service.recommendItems(['Pasta']), isNull);
      expect(await rig.service.refineCategory(_unknown(1)), isNull);
      expect(await rig.service.recommendItems(['Brot']), isNull);

      expect(rig.claude.tasks, ['categorize', 'recommend']);
      rig.wait(_firstStep + _second);
      rig.succeed();
      expect(await rig.service.refineCategory(_unknown(2)), 'snacks');
    });

    test('a retry_after_s of zero does not mean no pause', () async {
      final rig = _Rig()..fail('rate_limited', retryAfterS: 0);
      await rig.service.refineCategory(_unknown(0));

      rig.wait(AiCategorizationService.rateLimitedPause - _second);
      await rig.service.refineCategory(_unknown(1));
      expect(rig.requests, 1);

      rig.wait(_second * 2);
      await rig.service.refineCategory(_unknown(2));
      expect(rig.requests, 2);
    });
  });

  group('a new account starts without the old one\'s pauses', () {
    test('signing out ends every pause and starts the steps again', () async {
      final rig = _Rig()..fail('network_error');
      await rig.service.refineCategory(_unknown(0)); // pause 30 s
      rig.wait(_firstStep + _second);
      await rig.service.refineCategory(_unknown(1)); // pause 1 min
      expect(await rig.service.recommendItems(['Pasta']), isNull);
      expect(rig.requests, 2, reason: 'recommend is inside the pause');

      rig.signedOut.add(null);
      await pumpEventQueue();
      await rig.service.refineCategory(_unknown(2)); // asks at once
      expect(rig.requests, 3);

      // A first failure again: 30 seconds, not two minutes.
      rig.wait(_firstStep + _second);
      await rig.service.refineCategory(_unknown(3));
      expect(rig.requests, 4);
    });

    test('a failure that arrives after a sign-out pauses nothing', () async {
      final rig = _Rig()..fail('quota_exceeded');
      rig.claude.gate = Completer<void>();
      final pending = rig.service.refineCategory(_unknown(0));
      await pumpEventQueue();
      expect(rig.requests, 1);

      rig.signedOut.add(null);
      await pumpEventQueue();
      rig.claude.gate!.complete();
      expect(await pending, isNull);
      rig.claude.gate = null;

      // The old account's used-up quota is not the new account's.
      rig.succeed();
      expect(await rig.service.refineCategory(_unknown(1)), 'snacks');
      expect(rig.requests, 2);
    });
  });

  group('with the real service behind it', () {
    // What the app really sees: the edge function's HTTP answers, mapped to
    // codes by ClaudeService. Tonight the server has no key and answers 502
    // provider_error to everything.
    final answers =
        <
          ({
            String name,
            Future<http.Response> Function() reply,
            Duration pause,
          })
        >[
          (
            name: '502 provider_error',
            reply: () async => _json(502, {
              'code': 'provider_error',
              'message': 'The assistant is not set up',
            }),
            pause: _firstStep,
          ),
          (
            name: '429 quota_exceeded',
            reply: () async => _json(429, {
              'code': 'quota_exceeded',
              'message': 'x',
              'retry_after_s': 3600,
            }),
            pause: const Duration(hours: 1),
          ),
          (
            name: '503 ai_disabled',
            reply: () async =>
                _json(503, {'code': 'ai_disabled', 'message': 'x'}),
            pause: AiCategorizationService.aiDisabledPause,
          ),
          (
            name: '429 rate_limited',
            reply: () async => _json(429, {
              'code': 'rate_limited',
              'message': 'x',
              'retry_after_s': 20,
            }),
            pause: const Duration(seconds: 20),
          ),
          (
            name: '504 timeout',
            reply: () async => _json(504, {'code': 'timeout', 'message': 'x'}),
            pause: _firstStep,
          ),
          (
            name: 'no connection',
            reply: () async => throw http.ClientException('offline'),
            pause: _firstStep,
          ),
        ];

    for (final answer in answers) {
      test(
        '${answer.name}: five items added in a row make one request',
        () async {
          var now = DateTime(2026, 12, 13, 10);
          var requests = 0;
          final service = _wired(answer.reply, () => requests++, () => now);

          for (var i = 0; i < 5; i++) {
            final local = service.categorizeLocal(_unknown(i));
            expect(await service.refineCategory(_unknown(i)), isNull);
            expect(service.categorizeLocal(_unknown(i)), local);
          }
          expect(requests, 1);

          now = now.add(answer.pause - _second);
          await service.refineCategory(_unknown(5));
          expect(requests, 1);

          now = now.add(_second * 2);
          await service.refineCategory(_unknown(6));
          expect(requests, 2);
        },
      );
    }

    test(
      'once the key is set, the next request after the pause works',
      () async {
        var now = DateTime(2026, 12, 13, 10);
        var requests = 0;
        var keyIsSet = false;
        final service = _wired(
          () async => keyIsSet
              ? _json(200, {
                  'result': {
                    'items': [
                      {
                        'category_id': 'snacks',
                        'confidence': 'high',
                        'brand': null,
                      },
                    ],
                  },
                })
              : _json(502, {'code': 'provider_error', 'message': 'x'}),
          () => requests++,
          () => now,
        );

        expect(await service.refineCategory(_unknown(0)), isNull);
        keyIsSet = true;
        now = now.add(AiCategorizationService.failureBackoff.last);

        expect(await service.refineCategory(_unknown(1)), 'snacks');
        expect(await service.refineCategory(_unknown(2)), 'snacks');
        expect(await service.refineCategory(_unknown(3)), 'snacks');
        expect(requests, 4);
      },
    );
  });
}
