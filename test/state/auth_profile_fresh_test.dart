import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shoply/data/services/user_service.dart';
import 'package:shoply/presentation/state/auth_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

User _user(String id) => User(
  id: id,
  appMetadata: const {},
  userMetadata: const {},
  aud: 'authenticated',
  createdAt: '2026-12-13T00:00:00Z',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('sign-out and account switch end the read-only profile (G10)', () async {
    SharedPreferences.setMockInitialValues({});
    final auth = StreamController<User?>();
    addTearDown(auth.close);
    final container = ProviderContainer(
      overrides: [authUserProvider.overrideWith((ref) => auth.stream)],
    );
    addTearDown(container.dispose);
    final ids = <String?>[];
    container.listen(authUserIdProvider, (_, id) => ids.add(id));

    auth.add(_user('u-fresh-1'));
    await pumpEventQueue();
    expect(ids.last, 'u-fresh-1');
    // Offline: the profile came from the device cache.
    UserService.profileIsFresh = false;

    auth.add(null); // signed out
    await pumpEventQueue();
    expect(ids.last, isNull);
    expect(UserService.profileIsFresh, isTrue);

    auth.add(_user('u-fresh-1'));
    await pumpEventQueue();
    UserService.profileIsFresh = false;
    auth.add(_user('u-fresh-2')); // another account
    await pumpEventQueue();
    expect(ids.last, 'u-fresh-2');
    expect(UserService.profileIsFresh, isTrue);
  });
}
