// "Kalorien schätzen lassen" (task `nutrition_estimate`) and how the calorie
// screens read AI failures (G7).
//
// What matters: every answer of the edge function `ai` arrives as a typed
// ClaudeException code (502 provider_error is tonight's real case, no
// Anthropic key), a broken answer is provider_error and never another
// exception (which would leave "Wird geschätzt …" spinning), and each code
// lands in the right problem class with or without "Erneut versuchen".
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:shoply/data/models/food_log_entry.dart';
import 'package:shoply/data/services/claude_service.dart';
import 'package:shoply/presentation/state/calorie_ai_provider.dart';

final _endpoint = Uri.parse('https://project.test/functions/v1/ai');

/// The real client against a server that answers [status] with [body].
ClaudeService _server(int status, Map<String, Object?> body) => ClaudeService(
      httpClientFactory: () => MockClient((request) async => http.Response(jsonEncode(body), status)),
      accessToken: () async => 'user-jwt',
      locale: () => 'de',
      endpoint: _endpoint,
      anonKey: 'anon-key',
    );

typedef _Call = ({String task, Map<String, dynamic> input, Duration timeout});

/// Answers `run` without any network; records what was asked.
class _FakeClaude extends ClaudeService {
  _FakeClaude(this._answer) : super(locale: () => 'de');

  final Future<Map<String, dynamic>> Function() _answer;
  final List<_Call> calls = [];

  @override
  Future<Map<String, dynamic>> run(String task, Map<String, dynamic> input, {required Duration timeout}) {
    calls.add((task: task, input: input, timeout: timeout));
    return _answer();
  }
}

void main() {
  late ClaudeService original;

  setUp(() => original = ClaudeService.instance);
  tearDown(() => ClaudeService.instance = original);

  Future<CalorieNutritionEstimate> estimate(String text, {int? servings}) {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    return container.read(calorieNutritionEstimatorProvider)(text, servings: servings);
  }

  Matcher failsWith(String code, {int? retryAfterS}) => throwsA(
        isA<ClaudeException>()
            .having((e) => e.code, 'code', code)
            .having((e) => e.retryAfterS, 'retryAfterS', retryAfterS),
      );

  group('calorieNutritionEstimatorProvider', () {
    test('asks nutrition_estimate with the text, servings only when given, within 10 s', () async {
      final claude = _FakeClaude(() async => {'kcal': 410.4, 'protein_g': 12, 'carbs_g': 50.5, 'fat_g': 9, 'confidence': 'high'});
      ClaudeService.instance = claude;

      final e = await estimate('Ofengemüse', servings: 2);
      expect(e.kcal, 410);
      expect(e.proteinG, 12);
      expect(e.carbsG, 50.5);
      expect(e.confidence, EstimateConfidence.high);
      expect(claude.calls.single.task, 'nutrition_estimate');
      expect(claude.calls.single.input, {'text': 'Ofengemüse', 'servings': 2});
      expect(claude.calls.single.timeout, const Duration(seconds: 10));

      await estimate('Brot', servings: 0);
      expect(claude.calls.last.input, {'text': 'Brot'});
    });

    test('502 provider_error (no AI key on the server) arrives as provider_error', () async {
      ClaudeService.instance = _server(502, {'code': 'provider_error', 'message': 'no key'});
      await expectLater(estimate('Brot'), failsWith('provider_error'));
    });

    test('429 quota_exceeded keeps the wait until midnight', () async {
      ClaudeService.instance = _server(429, {'code': 'quota_exceeded', 'retry_after_s': 4000});
      await expectLater(estimate('Brot'), failsWith('quota_exceeded', retryAfterS: 4000));
    });

    test('429 rate_limited keeps the short wait', () async {
      ClaudeService.instance = _server(429, {'code': 'rate_limited', 'retry_after_s': 20});
      await expectLater(estimate('Brot'), failsWith('rate_limited', retryAfterS: 20));
    });

    test('503 ai_disabled (kill switch) arrives as ai_disabled', () async {
      ClaudeService.instance = _server(503, {'code': 'ai_disabled'});
      await expectLater(estimate('Brot'), failsWith('ai_disabled'));
    });

    test('504 timeout from the server arrives as timeout', () async {
      ClaudeService.instance = _server(504, {'code': 'timeout'});
      await expectLater(estimate('Brot'), failsWith('timeout'));
    });

    test('422 no_food_detected arrives as no_food_detected', () async {
      ClaudeService.instance = _server(422, {'code': 'no_food_detected'});
      await expectLater(estimate('Schraube'), failsWith('no_food_detected'));
    });

    test('a broken connection is network_error', () async {
      ClaudeService.instance = ClaudeService(
        httpClientFactory: () => MockClient((request) async => throw http.ClientException('connection reset')),
        accessToken: () async => 'user-jwt',
        locale: () => 'de',
        endpoint: _endpoint,
        anonKey: 'anon-key',
      );
      await expectLater(estimate('Brot'), failsWith('network_error'));
    });

    test('broken answers are provider_error, never another exception', () async {
      for (final broken in <Map<String, dynamic>>[
        {},
        {'kcal': 'viel'},
        {'kcal': -5},
        {'kcal': double.infinity},
        {'kcal': 1e12},
        {'kcal': 300, 'confidence': 42},
      ]) {
        ClaudeService.instance = _FakeClaude(() async => broken);
        if (broken['kcal'] == 300) {
          final e = await estimate('Brot');
          expect(e.kcal, 300, reason: 'a bad confidence alone is "low", not a failure');
          expect(e.confidence, EstimateConfidence.low);
        } else {
          await expectLater(estimate('Brot'), failsWith('provider_error'), reason: '$broken');
        }
      }
    });
  });

  group('calorieAiProblemOf', () {
    const expected = {
      'provider_error': CalorieAiProblem.failed,
      'something_new': CalorieAiProblem.failed,
      'timeout': CalorieAiProblem.timeout,
      'network_error': CalorieAiProblem.offline,
      'rate_limited': CalorieAiProblem.busy,
      'quota_exceeded': CalorieAiProblem.limit,
      'ai_disabled': CalorieAiProblem.off,
      'unauthorized': CalorieAiProblem.signIn,
      'not_signed_in': CalorieAiProblem.signIn,
      'refused': CalorieAiProblem.refused,
      'bad_request': CalorieAiProblem.refused,
      'no_food_detected': CalorieAiProblem.noFood,
      'unreadable_image': CalorieAiProblem.unreadable,
    };
    for (final MapEntry(key: code, value: problem) in expected.entries) {
      test('$code -> ${problem.name}', () => expect(calorieAiProblemOf(code), problem));
    }

    test('"Erneut versuchen" only where the same input can work', () {
      expect(
        CalorieAiProblem.values.where((p) => p.canRetry).toSet(),
        {CalorieAiProblem.failed, CalorieAiProblem.timeout, CalorieAiProblem.offline, CalorieAiProblem.busy},
      );
    });

    test('the wait after rate_limited: what the server said, else 10 s', () {
      expect(calorieAiWait(20), const Duration(seconds: 20));
      expect(calorieAiWait(null), const Duration(seconds: 10));
      expect(calorieAiWait(0), const Duration(seconds: 10));
    });
  });
}
