import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shoply/presentation/screens/profile/profile_root_data.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<String?> read() {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    return container.read(appVersionProvider.future);
  }

  test('liest Version und Build aus package_info_plus', () async {
    PackageInfo.setMockInitialValues(
      appName: 'Avo',
      packageName: 'com.dominik.shoply',
      version: '9.8.7',
      buildNumber: '654',
      buildSignature: '',
    );
    expect(await read(), '9.8.7 (654)');
  });

  test('ohne Build nur die Version', () async {
    PackageInfo.setMockInitialValues(
      appName: 'Avo',
      packageName: 'com.dominik.shoply',
      version: '9.8.7',
      buildNumber: '',
      buildSignature: '',
    );
    expect(await read(), '9.8.7');
  });
}
