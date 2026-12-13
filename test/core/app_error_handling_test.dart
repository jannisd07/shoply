// G10: no red or grey error boxes for people using the app, and errors
// outside the framework do not end it. Every handler is put back after each
// test, so other tests keep Flutter's own.
import 'dart:ui' show ErrorCallback;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:shoply/core/utils/app_error_handling.dart';

class _Throws extends StatelessWidget {
  const _Throws();

  @override
  Widget build(BuildContext context) => throw StateError('Milch');
}

void main() {
  late ErrorWidgetBuilder builder;
  late FlutterExceptionHandler? flutterError;
  late ErrorCallback? platformError;
  late DebugPrintCallback printer;

  void restore() {
    ErrorWidget.builder = builder;
    FlutterError.onError = flutterError;
    PlatformDispatcher.instance.onError = platformError;
    debugPrint = printer;
  }

  setUp(() {
    builder = ErrorWidget.builder;
    flutterError = FlutterError.onError;
    platformError = PlatformDispatcher.instance.onError;
    printer = debugPrint;
  });

  tearDown(restore);

  final details = FlutterErrorDetails(exception: StateError('Milch'));

  test('release: the builder gives a calm empty space, no exception', () {
    installAppErrorHandling(debug: false);
    final widget = ErrorWidget.builder(details);
    expect(widget, isA<SizedBox>());
    expect(widget, isNot(isA<ErrorWidget>()));
  });

  test("debug: Flutter's own error box stays", () {
    const original = SizedBox(key: Key('original'));
    ErrorWidget.builder = (_) => original;
    installAppErrorHandling(debug: true);
    expect(ErrorWidget.builder(details), same(original));
  });

  testWidgets('release: a widget that throws in build leaves no error box', (
    tester,
  ) async {
    // The test binding checks its own handlers before tearDown runs.
    installAppErrorHandling(debug: false);
    try {
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: Center(child: _Throws()),
        ),
      );
      expect(tester.takeException(), isA<StateError>());
      expect(find.byType(ErrorWidget), findsNothing);
      expect(find.byType(SizedBox), findsOneWidget);
    } finally {
      restore();
    }
  });

  test('FlutterError.onError: the handler before still runs', () {
    final seen = <FlutterErrorDetails>[];
    FlutterError.onError = seen.add;
    debugPrint = (message, {wrapWidth}) {};
    installAppErrorHandling(debug: true);
    FlutterError.onError!(details);
    expect(seen, [same(details)]);
  });

  test('the log line names the type, never the message', () {
    final lines = <String?>[];
    FlutterError.onError = (_) {};
    PlatformDispatcher.instance.onError = (_, _) => false;
    debugPrint = (message, {wrapWidth}) => lines.add(message);
    installAppErrorHandling(debug: true);
    FlutterError.onError!(details);
    PlatformDispatcher.instance.onError!(StateError('Brot'), StackTrace.empty);
    expect(lines, hasLength(2));
    for (final line in lines) {
      expect(line, contains('StateError'));
      expect(line, isNot(contains('Milch')));
      expect(line, isNot(contains('Brot')));
    }
  });

  test('PlatformDispatcher.onError: chained, handled in release', () {
    final seen = <Object>[];
    PlatformDispatcher.instance.onError = (error, _) {
      seen.add(error);
      return false;
    };
    debugPrint = (message, {wrapWidth}) {};
    installAppErrorHandling(debug: false);
    final error = StateError('x');
    expect(
      PlatformDispatcher.instance.onError!(error, StackTrace.empty),
      isTrue,
    );
    expect(seen, [same(error)]);
  });

  test('PlatformDispatcher.onError in debug: the engine still prints it', () {
    PlatformDispatcher.instance.onError = null;
    debugPrint = (message, {wrapWidth}) {};
    installAppErrorHandling(debug: true);
    expect(
      PlatformDispatcher.instance.onError!(StateError('x'), StackTrace.empty),
      isFalse,
    );
  });
}
