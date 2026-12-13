// G7 round 2: `get_list_contents` without a list reads the list on screen,
// and `get_challenge_status` no longer sends the person to a screen that
// is gone (F6).
import 'package:flutter_test/flutter_test.dart';

import 'package:shoply/data/services/avo_assistant_service.dart';

void main() {
  group('avoListArgs (get_list_contents)', () {
    test('the list the model named stays', () {
      expect(
        avoListArgs(
          const {'list_id': 'named'},
          screenListId: 'screen',
          currentListId: 'current',
        ),
        {'list_id': 'named'},
      );
    });

    test('no list named: the list on screen comes first', () {
      expect(
        avoListArgs(const {}, screenListId: 'screen', currentListId: 'current'),
        {'list_id': 'screen'},
      );
    });

    test('an empty list_id counts as none', () {
      expect(avoListArgs(const {'list_id': ''}, screenListId: 'screen'), {
        'list_id': 'screen',
      });
    });

    test("not on a list: the context's current list", () {
      expect(avoListArgs(const {}, currentListId: 'current'), {
        'list_id': 'current',
      });
      expect(
        avoListArgs(const {}, screenListId: '', currentListId: 'current'),
        {'list_id': 'current'},
      );
    });

    test('nothing known: unchanged, the tool takes the first list', () {
      expect(avoListArgs(const {}), isEmpty);
    });

    test('other arguments are kept', () {
      expect(avoListArgs(const {'limit': 5}, screenListId: 'screen'), {
        'limit': 5,
        'list_id': 'screen',
      });
    });
  });

  test('summarizeChallengeStatus without a challenge promises no screen', () {
    final note =
        AvoAssistantService.summarizeChallengeStatus(const [])['note']!
            as String;
    expect(note, contains('No active diet challenge'));
    expect(note, isNot(contains('Challenges screen')));
    expect(note, isNot(contains('dashboard')));
    expect(note, contains('cannot start one'));
  });
}
