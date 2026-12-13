import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/routes/areas/lists_routes.dart';

/// F2: `/invite/:listId` and `/list/:listId` with a share code join first.
void main() {
  String target(String location, String listId) =>
      sharedListTargetFor(Uri.parse(location), listId);

  test('a valid code goes to the join screen', () {
    expect(target('/invite/l1?code=AB12CD', 'l1'), '/join/AB12CD');
    expect(target('/invite/l1?code=ab12cd', 'l1'), '/join/AB12CD');
    expect(target('/list/l1?code=AB12CD', 'l1'), '/join/AB12CD');
  });

  test('without a valid code the list opens as before', () {
    // Without a name the list screen shows a translated title (G9).
    expect(target('/invite/l1', 'l1'), '/lists/l1');
    expect(target('/invite/l1?code=', 'l1'), '/lists/l1');
    expect(target('/invite/l1?code=a-b', 'l1'), '/lists/l1');
    expect(target('/list/l1?name=Familie', 'l1'), '/lists/l1?name=Familie');
  });
}
