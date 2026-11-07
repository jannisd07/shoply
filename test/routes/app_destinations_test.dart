import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/presentation/widgets/design/pro_gate.dart';
import 'package:shoply/routes/app_destinations.dart';

void main() {
  test('destination ids map to app paths', () {
    expect(appDestinationPath('home'), '/home');
    expect(appDestinationPath('list:abc'), '/lists/abc');
    expect(appDestinationPath('list:'), isNull);
    expect(appDestinationPath('recipe:r1'), '/recipes/r1');
    expect(appDestinationPath('settings:offers'), '/settings/offers');
    expect(appDestinationPath('settings'), '/settings');
    expect(appDestinationPath('calories'), '/calories');
    expect(appDestinationPath('nonsense'), isNull);
  });

  test('paywall path carries the feature', () {
    final uri = Uri.parse(ProGate.paywallPath('meal_plan_to_list'));
    expect(uri.path, '/pro');
    expect(uri.queryParameters['feature'], 'meal_plan_to_list');
  });
}
