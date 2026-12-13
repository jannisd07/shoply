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
    expect(cached, user);
    expect(cached?.allergies, ['nuts', 'lactose']);
    expect(cached?.dietPreferences, ['vegetarian']);
    // The router's fields stay where they were.
    expect(cache.getCachedUserProfileSync('u1')?.onboardingCompleted, isTrue);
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
