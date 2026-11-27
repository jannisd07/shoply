import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/design/avo_haptics.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const haptics = MethodChannel('shoply/haptics');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final channelCalls = <MethodCall>[];
  final platformCalls = <MethodCall>[];

  void answerHaptics(Object? Function(MethodCall call) reply) {
    messenger.setMockMethodCallHandler(haptics, (call) async {
      channelCalls.add(call);
      return reply(call);
    });
  }

  setUp(() {
    channelCalls.clear();
    platformCalls.clear();
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      platformCalls.add(call);
      return null;
    });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(haptics, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  test('sends notification with the type as a plain string', () async {
    answerHaptics((_) => null);

    await AvoHaptics.success();
    await AvoHaptics.warning();
    await AvoHaptics.error();

    expect(channelCalls.map((c) => c.method), everyElement('notification'));
    expect(channelCalls.map((c) => c.arguments),
        ['success', 'warning', 'error']);
    expect(platformCalls, isEmpty);
  });

  test('falls back to an impact when the channel is not registered', () async {
    await AvoHaptics.success();
    await AvoHaptics.error();

    expect(platformCalls.map((c) => c.method),
        everyElement('HapticFeedback.vibrate'));
    expect(platformCalls.map((c) => c.arguments), [
      'HapticFeedbackType.mediumImpact',
      'HapticFeedbackType.heavyImpact',
    ]);
  });

  test('falls back to an impact on a native error', () async {
    answerHaptics((_) => throw PlatformException(code: 'invalid_args'));

    await AvoHaptics.warning();

    expect(platformCalls.map((c) => c.arguments),
        ['HapticFeedbackType.mediumImpact']);
  });

  test('does not touch the native channel off iOS', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    answerHaptics((_) => null);

    await AvoHaptics.success();

    expect(channelCalls, isEmpty);
    expect(platformCalls, hasLength(1));
  });
}
