import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shoply/data/models/user_model.dart';
import 'package:shoply/data/services/offline_cache_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final user = UserModel(
    id: 'u1',
    email: 'test@example.com',
    displayName: 'Testperson',
    age: 30,
    allergies: const ['nuts', 'lactose'],
    dietPreferences: const ['vegetarian'],
    fcmToken: 'token-1',
    onboardingCompleted: true,
    createdAt: DateTime.utc(2026, 1, 2),
    updatedAt: DateTime.utc(2026, 12, 1),
  );

  final cache = OfflineCacheService.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await cache.clearCache();
  });

  test('the whole profile comes back for the same account', () async {
    await cache.cacheUserProfile(
      userId: 'u1',
      displayName: user.displayName,
      onboardingCompleted: true,
      user: user,
    );

    final cached = await cache.getCachedUserModel('u1');
    // Everything the offline paths read; e-mail and push token stay out.
    expect(
      cached,
      UserModel.fromJson({
        ...user.toJson(),
        'email': '',
        'fcm_token': null,
        'auth_provider': null,
        'last_login': null,
      }),
    );
    expect(cached?.allergies, ['nuts', 'lactose']);
    expect(cached?.dietPreferences, ['vegetarian']);
    // The router's fields stay where they were.
    expect(cache.getCachedUserProfileSync('u1')?.onboardingCompleted, isTrue);
  });

  test('e-mail and push token never reach the device cache (G10)', () async {
    await cache.cacheUserProfile(userId: 'u1', user: user);
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString('cached_user_profile')!;
    expect(stored, isNot(contains('test@example.com')));
    expect(stored, isNot(contains('token-1')));
    expect(stored, contains('lactose'));
  });

  test('an old cache with every column is cut down and replaced', () async {
    final prefs = await SharedPreferences.getInstance();
    cache.usePreferences(prefs);
    // Written by the G10 build before this fix: the whole row.
    await prefs.setString(
      'cached_user_profile',
      jsonEncode({
        'user_id': 'u1',
        'display_name': 'Testperson',
        'onboarding_completed': true,
        'user': user.toJson(),
      }),
    );
    final cached = await cache.getCachedUserModel('u1');
    expect(cached?.email, isEmpty);
    expect(cached?.fcmToken, isNull);
    expect(cached?.allergies, ['nuts', 'lactose']);

    // The next write without a row (name saved) keeps only the needed part.
    await cache.cacheUserProfile(userId: 'u1', displayName: 'Neu');
    final stored = prefs.getString('cached_user_profile')!;
    expect(stored, isNot(contains('test@example.com')));
    expect(stored, isNot(contains('token-1')));
    expect(stored, contains('lactose'));
  });

  test('another account gets nothing', () async {
    await cache.cacheUserProfile(userId: 'u1', user: user);
    expect(await cache.getCachedUserModel('u2'), isNull);
  });

  test('a row of another account is never stored under this one', () async {
    await cache.cacheUserProfile(userId: 'u2', user: user);
    expect(await cache.getCachedUserModel('u2'), isNull);
  });

  test('saving only the name keeps the row and shows the new name', () async {
    await cache.cacheUserProfile(
      userId: 'u1',
      displayName: 'Testperson',
      onboardingCompleted: true,
      user: user,
    );
    // Like SupabaseProfileEditor.saveName: no row passed.
    await cache.cacheUserProfile(
      userId: 'u1',
      displayName: 'Neuer Name',
      onboardingCompleted: true,
    );

    final cached = await cache.getCachedUserModel('u1');
    expect(cached?.displayName, 'Neuer Name');
    expect(cached?.allergies, ['nuts', 'lactose']);
  });

  test('a cache from before the row was stored gives null', () async {
    await cache.cacheUserProfile(userId: 'u1', displayName: 'Alt');
    expect(await cache.getCachedUserModel('u1'), isNull);
    expect(cache.getCachedUserProfileSync('u1')?.displayName, 'Alt');
  });
}
