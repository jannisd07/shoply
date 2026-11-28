import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/core/modules/app_modules.dart';
import 'package:shoply/core/modules/module_descriptors.dart';
import 'package:shoply/presentation/state/auth_provider.dart';

class _Store implements ModuleStore {
  _Store(this.local, this.remote);
  final Map<String, dynamic>? local;
  final Map<String, dynamic>? remote;
  @override
  Future<Map<String, dynamic>?> readLocal() async => local;
  @override
  Future<void> writeLocal(Map<String, bool> json) async {}
  @override
  Future<bool?> readLegacyCalories() async => null;
  @override
  Future<Map<String, dynamic>?> readRemote() async => remote;
  @override
  Future<void> writeRemote(Map<String, bool> json) async {}
}

Future<ProviderContainer> _loaded(_Store store) async {
  final c = ProviderContainer(
    overrides: [
      moduleStoreProvider.overrideWithValue(store),
      authUserIdProvider.overrideWith((ref) => null),
    ],
  );
  addTearDown(c.dispose);
  await c.read(appModulesProvider.notifier).ready;
  return c;
}

void main() {
  test('Wochenplan stays off for an old account that stored meal_plan', () async {
    for (final store in [
      _Store({'meal_plan': true}, null),
      _Store(null, {'meal_plan': true}),
    ]) {
      final c = await _loaded(store);
      expect(c.read(moduleEnabledProvider(AppModule.mealPlan)), isFalse);
      // Turning it on from anywhere (settings, Avo, undo) changes nothing.
      await c.read(appModulesProvider.notifier).setEnabled(AppModule.mealPlan, true);
      expect(c.read(moduleEnabledProvider(AppModule.mealPlan)), isFalse);
    }
  });

  test('onboarding and settings list Kalorien (off by default), not Wochenplan', () {
    final shown = visibleModuleDescriptors().map((d) => d.module).toList();
    expect(shown, contains(AppModule.calories));
    expect(shown, isNot(contains(AppModule.mealPlan)));
    expect(AppModule.calories.onboardingDefault, isFalse);
  });

  test('the Kalorien switch takes effect at once', () async {
    final c = await _loaded(_Store(null, null));
    expect(c.read(moduleEnabledProvider(AppModule.calories)), isFalse);
    await c.read(appModulesProvider.notifier).setEnabled(AppModule.calories, true);
    expect(c.read(moduleEnabledProvider(AppModule.calories)), isTrue);
  });
}
