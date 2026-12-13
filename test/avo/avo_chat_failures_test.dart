// G7 "KI fertig", Teil A: Avo's answer when the edge function `ai` fails.
// The real path (AvoAssistantService → ClaudeService.streamAvo) against a
// fake server: every failure ends with its code, nothing hangs (8 s to the
// server's answer, 60 s for a round, a tool that never ends, "Stopp" during a tool), and a failed
// question leaves no half turn in the history, so "Erneut versuchen" sends
// the same question once, also after a second 502.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/core/localization/app_translations.dart';
import 'package:shoply/core/modules/app_modules.dart';
import 'package:shoply/data/services/avo_assistant_service.dart';
import 'package:shoply/data/services/claude_service.dart';
import 'package:shoply/presentation/providers/app_flags_provider.dart';
import 'package:shoply/presentation/state/language_provider.dart';

/// Answers the requests in order; records each request body.
class _Server {
  _Server(this.answers);

  final List<FutureOr<http.StreamedResponse> Function()> answers;
  final List<Map<String, dynamic>> bodies = [];

  http.Client client() => MockClient.streaming((request, body) async {
    bodies.add(
      jsonDecode(utf8.decode(await body.toBytes())) as Map<String, dynamic>,
    );
    if (answers.isEmpty) throw StateError('no answer scripted');
    return await answers.removeAt(0)();
  });

  /// The messages the last request sent to the server.
  List<dynamic> get lastMessages =>
      (bodies.last['input'] as Map<String, dynamic>)['messages']
          as List<dynamic>;
}

http.StreamedResponse Function() _status(int code, Map<String, Object?> body) =>
    () => http.StreamedResponse(
      Stream.value(utf8.encode(jsonEncode(body))),
      code,
      headers: {'content-type': 'application/json'},
    );

http.StreamedResponse Function() _events(List<String> chunks) =>
    () => http.StreamedResponse(
      Stream.fromIterable(chunks.map(utf8.encode)),
      200,
      headers: {'content-type': 'text/event-stream'},
    );

/// A stream that is opened and never sends anything.
http.StreamedResponse Function() _silent() =>
    () => http.StreamedResponse(StreamController<List<int>>().stream, 200);

/// The server never answers: no status line, no headers.
Future<http.StreamedResponse> Function() _noAnswer() =>
    () => Completer<http.StreamedResponse>().future;

http.StreamedResponse Function() _offline() =>
    () => throw http.ClientException('Connection closed');

String _message(
  List<Map<String, Object?>> content,
  String stop, {
  List<Map<String, Object?>> calls = const [],
}) =>
    'event: message\ndata: ${jsonEncode({'content': content, 'stop_reason': stop, 'tool_calls': calls})}\n\n';

/// A plain answer "[text]".
http.StreamedResponse Function() _answer(String text) => _events([
  'event: text\ndata: ${jsonEncode({'delta': text})}\n\n',
  _message([
    {'type': 'text', 'text': text},
  ], 'end_turn'),
  'event: done\ndata: {}\n\n',
]);

/// An answer that calls [name] (by default `search_recipes`, a tool without
/// writes).
http.StreamedResponse Function() _toolCall({String name = 'search_recipes'}) =>
    _events([
      _message(
        [
          {
            'type': 'tool_use',
            'id': 't1',
            'name': name,
            'input': <String, Object?>{},
          },
        ],
        'tool_use',
        calls: [
          {'id': 't1', 'name': name, 'input': <String, Object?>{}},
        ],
      ),
      'event: done\ndata: {}\n\n',
    ]);

Future<WidgetRef> _ref(WidgetTester tester) async {
  late WidgetRef ref;
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        offersRemoteEnabledProvider.overrideWithValue(false),
        offersAvailableProvider.overrideWithValue(false),
        moduleEnabledProvider.overrideWith((ref, m) => false),
      ],
      child: Consumer(
        builder: (context, r, _) {
          ref = r;
          return const SizedBox();
        },
      ),
    ),
  );
  return ref;
}

/// One question; pumps until the answer is there (fake time: [wait]
/// first, for the timeouts), with a real event-loop turn between pumps.
Future<AvoResponse> _ask(
  WidgetTester tester,
  AvoAssistantService service,
  WidgetRef ref,
  String question, {
  List<String>? texts,
  List<AvoWidgetPayload>? cards,
  List<String>? tools,
  Duration wait = Duration.zero,
  void Function()? whileRunning,
}) async {
  AvoResponse? response;
  unawaited(
    service
        .chat(
          question,
          ref: ref,
          onText: texts?.add,
          onPayload: cards?.add,
          onTool: (name, _) => tools?.add(name),
        )
        .then((r) => response = r),
  );
  for (var i = 0; i < 10; i++) {
    await tester.pump();
  }
  whileRunning?.call();
  if (wait > Duration.zero) await tester.pump(wait);
  for (var i = 0; i < 20 && response == null; i++) {
    await tester.pump(const Duration(milliseconds: 10));
    if (response == null) await _realTurn(tester);
  }
  expect(response, isNotNull, reason: 'the answer must never hang');
  return response!;
}

/// One turn of the real event loop. An error event ends `await for` over
/// the answer stream, which cancels the subscription and waits for it; that
/// wait (dart:async's completed `Future._nullFuture`) resumes in the root
/// zone, outside the test's fake time, so pumping alone never gets there.
Future<void> _realTurn(WidgetTester tester) =>
    tester.runAsync(() => Future<void>.delayed(Duration.zero));

void main() {
  late ClaudeService original;
  late AvoAssistantService service;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    original = ClaudeService.instance;
    service = AvoAssistantService.forTest();
  });
  tearDown(() => ClaudeService.instance = original);

  void serve(_Server server) => ClaudeService.instance = ClaudeService(
    httpClientFactory: server.client,
    accessToken: () async => 'user-jwt',
    locale: () => 'de',
    endpoint: Uri.parse('https://project.test/functions/v1/ai'),
    anonKey: 'anon-key',
  );

  testWidgets('provider_error (502, no key tonight): fails with its code, '
      'twice, and the retry sends the question once', (tester) async {
    final server = _Server([
      _status(502, {'code': 'provider_error', 'message': 'no key'}),
      _status(502, {'code': 'provider_error', 'message': 'no key'}),
      _answer('Jetzt geht es.'),
    ]);
    serve(server);
    final ref = await _ref(tester);

    for (var i = 0; i < 2; i++) {
      final failed = await _ask(tester, service, ref, 'Hallo');
      expect(failed.errorCode, 'provider_error');
      expect(failed.message, isNotEmpty);
      expect(
        failed.message,
        AppTranslations.get('avo_error_generic', ref.read(languageProvider)),
      );
      // No half turn: the next question starts on a clean history.
      expect(service.debugMessages, isEmpty);
    }

    final ok = await _ask(tester, service, ref, 'Hallo');
    expect(ok.errorCode, isNull);
    expect(ok.message, 'Jetzt geht es.');
    expect(server.lastMessages, hasLength(1), reason: 'one question, once');
    expect(service.debugMessages, hasLength(2));
  });

  testWidgets('a 502 right after the history was trimmed takes the question '
      'back: no two questions in a row (M7)', (tester) async {
    final server = _Server([
      // Longer than the history may be (150,000 characters).
      _answer('x' * 160000),
      _status(502, {'code': 'provider_error'}),
      _answer('Jetzt geht es.'),
    ]);
    serve(server);
    final ref = await _ref(tester);

    expect((await _ask(tester, service, ref, 'Erste')).errorCode, isNull);
    expect(service.debugMessages, hasLength(2));

    // The second question makes the history too long: the trim cuts the
    // first turn before it goes out, then the server fails.
    final failed = await _ask(tester, service, ref, 'Zweite');
    expect(failed.errorCode, 'provider_error');
    expect(server.lastMessages, hasLength(1), reason: 'the trim cut turn 1');
    expect(
      service.debugMessages,
      isEmpty,
      reason: 'the failed question is taken back, not left behind',
    );

    final ok = await _ask(tester, service, ref, 'Dritte');
    expect(ok.errorCode, isNull);
    final roles = [
      for (final m in server.lastMessages) (m as Map<String, dynamic>)['role'],
    ];
    for (var i = 1; i < roles.length; i++) {
      expect(
        roles[i] == 'user' && roles[i - 1] == 'user',
        isFalse,
        reason: 'two questions in a row: $roles',
      );
    }
    expect(roles, ['user']);
  });

  testWidgets('quota_exceeded keeps its code and the wait', (tester) async {
    serve(
      _Server([
        _status(429, {'code': 'quota_exceeded', 'retry_after_s': 3600}),
      ]),
    );
    final ref = await _ref(tester);
    final r = await _ask(tester, service, ref, 'Noch eine Frage');
    expect(r.errorCode, 'quota_exceeded');
    expect(r.retryAfterS, 3600);
    expect(service.debugMessages, isEmpty);
  });

  testWidgets('rate_limited keeps retry_after_s', (tester) async {
    serve(
      _Server([
        _status(429, {'code': 'rate_limited', 'retry_after_s': 12}),
      ]),
    );
    final ref = await _ref(tester);
    final r = await _ask(tester, service, ref, 'Hallo');
    expect(r.errorCode, 'rate_limited');
    expect(r.retryAfterS, 12);
  });

  testWidgets('ai_disabled (503, kill switch)', (tester) async {
    serve(
      _Server([
        _status(503, {'code': 'ai_disabled'}),
      ]),
    );
    final ref = await _ref(tester);
    final r = await _ask(tester, service, ref, 'Hallo');
    expect(r.errorCode, 'ai_disabled');
  });

  testWidgets('unauthorized (401): the sign-in text, not a generic one', (
    tester,
  ) async {
    serve(
      _Server([
        _status(401, {'code': 'unauthorized'}),
      ]),
    );
    final ref = await _ref(tester);
    final r = await _ask(tester, service, ref, 'Hallo');
    expect(r.errorCode, 'unauthorized');
    expect(
      r.message,
      AppTranslations.get('avo_err_session', ref.read(languageProvider)),
    );
  });

  testWidgets('refused (422)', (tester) async {
    serve(
      _Server([
        _status(422, {'code': 'refused'}),
      ]),
    );
    final ref = await _ref(tester);
    final r = await _ask(tester, service, ref, 'Etwas Verbotenes');
    expect(r.errorCode, 'refused');
  });

  testWidgets('network_error before anything arrives', (tester) async {
    serve(_Server([_offline()]));
    final ref = await _ref(tester);
    final r = await _ask(tester, service, ref, 'Hallo');
    expect(r.errorCode, 'network_error');
    expect(service.debugMessages, isEmpty);
  });

  testWidgets('network_error mid-stream: text came, then the connection '
      'broke', (tester) async {
    serve(
      _Server([
        _events(['event: text\ndata: {"delta":"Auf deiner"}\n\n']),
      ]),
    );
    final ref = await _ref(tester);
    final texts = <String>[];
    final r = await _ask(tester, service, ref, 'Hallo', texts: texts);
    expect(texts, ['Auf deiner']);
    expect(r.errorCode, 'network_error');
    expect(service.debugMessages, isEmpty);
  });

  testWidgets('timeout: no answer from the server within 8 seconds', (
    tester,
  ) async {
    serve(_Server([_noAnswer()]));
    final ref = await _ref(tester);
    final r = await _ask(
      tester,
      service,
      ref,
      'Hallo',
      wait: const Duration(seconds: 9),
    );
    expect(r.errorCode, 'timeout');
    expect(service.debugMessages, isEmpty);
  });

  testWidgets('a 200 that stays quiet (a round that only calls tools) is no '
      'timeout after 8 seconds, only after the total 60', (tester) async {
    serve(_Server([_silent()]));
    final ref = await _ref(tester);
    AvoResponse? response;
    unawaited(service.chat('Hallo', ref: ref).then((r) => response = r));
    for (var i = 0; i < 10; i++) {
      await tester.pump();
    }
    await tester.pump(const Duration(seconds: 9));
    await _realTurn(tester);
    expect(response, isNull, reason: 'the server answered: 8 s is no limit');

    await tester.pump(const Duration(seconds: 52));
    for (var i = 0; i < 20 && response == null; i++) {
      await tester.pump(const Duration(milliseconds: 10));
      if (response == null) await _realTurn(tester);
    }
    expect(response?.errorCode, 'timeout');
    expect(service.debugMessages, isEmpty);
  });

  testWidgets('timeout: a tool that never ends does not hold the answer', (
    tester,
  ) async {
    final server = _Server([_toolCall()]);
    serve(server);
    service
      ..toolTimeout = const Duration(seconds: 5)
      ..debugTool = (call, payloads) =>
          Completer<Map<String, Object?>>().future;
    final ref = await _ref(tester);
    final r = await _ask(
      tester,
      service,
      ref,
      'Was koche ich heute?',
      wait: const Duration(seconds: 6),
    );
    expect(r.errorCode, 'timeout');
    expect(server.bodies, hasLength(1), reason: 'no round after the tool');
    expect(service.debugMessages, isEmpty, reason: 'no unanswered tool call');
    expect(r.payloads, isEmpty, reason: 'a read leaves no done marker');
  });

  testWidgets('timeout of a writing tool: the answer carries its done '
      'marker, and the card it still makes arrives late (I1)', (tester) async {
    final server = _Server([_toolCall(name: 'add_item_to_list')]);
    serve(server);
    final card = AvoWidgetPayload.listChange(
      const AvoListChange(
        kind: AvoListChangeKind.added,
        listId: 'w',
        listName: 'Wocheneinkauf',
        count: 1,
      ),
    );
    final slow = Completer<Map<String, Object?>>();
    service
      ..toolTimeout = const Duration(seconds: 5)
      ..debugTool = (call, payloads) async {
        final result = await slow.future;
        payloads.add(card);
        return result;
      };
    final ref = await _ref(tester);
    final cards = <AvoWidgetPayload>[];
    final r = await _ask(
      tester,
      service,
      ref,
      'Milch drauf',
      cards: cards,
      wait: const Duration(seconds: 6),
    );
    expect(r.errorCode, 'timeout');
    // The write may still happen: "Erneut versuchen" must not ask for it
    // again, so the answer says it is (maybe) done.
    expect(r.payloads, hasLength(1));
    expect(r.payloads.single.kind, AvoPayloadKind.wrote);
    expect(r.payloads.single.wroteTool, 'add_item_to_list');
    expect(service.debugMessages, isEmpty);
    expect(cards, isEmpty);

    slow.complete({'success': true});
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }
    expect(cards, contains(card), reason: 'the late card still reaches it');
    expect(
      cards.where((p) => p.kind == AvoPayloadKind.wrote),
      hasLength(1),
      reason: 'no second marker once the tool is done',
    );
  });

  testWidgets('"Stopp" while a tool runs ends the answer at once', (
    tester,
  ) async {
    final server = _Server([_toolCall(), _answer('zu spät')]);
    serve(server);
    service.debugTool = (call, payloads) =>
        Completer<Map<String, Object?>>().future;
    final ref = await _ref(tester);
    final tools = <String>[];
    final r = await _ask(
      tester,
      service,
      ref,
      'Was koche ich heute?',
      tools: tools,
      whileRunning: service.stop,
    );
    expect(tools, ['search_recipes']);
    expect(r.errorCode, 'stopped');
    expect(server.bodies, hasLength(1), reason: 'no further round');
    expect(service.debugMessages, isEmpty);
  });

  testWidgets('a failure in a later round keeps the cards of the first', (
    tester,
  ) async {
    final card = AvoWidgetPayload.listChange(
      const AvoListChange(
        kind: AvoListChangeKind.added,
        listId: 'w',
        listName: 'Wocheneinkauf',
        count: 1,
      ),
    );
    serve(
      _Server([
        _toolCall(),
        _status(502, {'code': 'provider_error'}),
      ]),
    );
    service.debugTool = (call, payloads) async {
      payloads.add(card);
      return {'success': true};
    };
    final ref = await _ref(tester);
    final cards = <AvoWidgetPayload>[];
    final r = await _ask(tester, service, ref, 'Milch drauf', cards: cards);
    expect(r.errorCode, 'provider_error');
    expect(cards, [card], reason: 'shown while the answer ran');
    expect(r.payloads, [card], reason: 'and kept with the failure');
    expect(service.debugMessages, isEmpty);
  });
}
