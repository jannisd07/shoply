import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/data/services/fcm_service.dart';
import 'package:shoply/data/services/supabase_service.dart';

// G8 follow-up: the push function withholds a token that sits in more than
// one users row, so a device must give its token up before its account
// signs out; otherwise the next account on the device gets no pushes.

void main() {
  test('the token is cleared before signing out', () async {
    final calls = <String>[];
    await signOutReleasingPushToken(
      clearToken: () async => calls.add('clear'),
      signOut: () async => calls.add('signOut'),
    );
    expect(calls, ['clear', 'signOut']);
  });

  test('a failing clear is only logged; sign-out still happens', () async {
    final calls = <String>[];
    await signOutReleasingPushToken(
      clearToken: () async => throw Exception('offline'),
      signOut: () async => calls.add('signOut'),
    );
    expect(calls, ['signOut']);
  });

  test('a hanging clear does not block sign-out past the timeout', () async {
    final calls = <String>[];
    final never = Completer<void>();
    final watch = Stopwatch()..start();
    await signOutReleasingPushToken(
      clearToken: () => never.future,
      signOut: () async => calls.add('signOut'),
      timeout: const Duration(milliseconds: 50),
    );
    expect(calls, ['signOut']);
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });

  test('an error of the sign-out itself reaches the caller', () async {
    await expectLater(
      signOutReleasingPushToken(
        clearToken: () async {},
        signOut: () async => throw StateError('server down'),
      ),
      throwsStateError,
    );
  });

  // G8-Folge-Fix: signing out releases only this device's token; the
  // unconditional clear would take another device's pushes away.
  test('signOut releases this device\'s token, not every token', () async {
    expect(
      SupabaseService.pushTokenRelease,
      FCMService.instance.releaseDeviceToken,
    );
    expect(
      SupabaseService.pushTokenRelease,
      isNot(FCMService.instance.removeTokenForCurrentUser),
    );

    final calls = <String>[];
    final original = SupabaseService.pushTokenRelease;
    addTearDown(() {
      SupabaseService.pushTokenRelease = original;
      SupabaseService.instance.authSignOutForTesting = null;
    });
    SupabaseService.pushTokenRelease = () async => calls.add('release');
    SupabaseService.instance.authSignOutForTesting = () async =>
        calls.add('signOut');
    await SupabaseService.instance.signOut();
    expect(calls, ['release', 'signOut']);
  });
}
