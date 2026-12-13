import 'package:flutter_test/flutter_test.dart';
import 'package:shoply/data/repositories/item_repository.dart';

/// G9 fix round: the item pushes to the other list members ("added",
/// "checked off", "unchecked", "removed") were fixed English. They now go in
/// the sender's app language, like the join and split pushes.
void main() {
  String body(String language, String key, String? actor) =>
      ItemRepository.itemPushBody(
        language: language,
        textKey: key,
        actorName: actor,
        itemName: 'Milch',
      );

  test('German sender: German text', () {
    expect(
      body('de', 'notif_item_added', 'Kim'),
      'Kim hat „Milch“ hinzugefügt',
    );
    expect(body('de', 'notif_item_checked', 'Kim'), 'Kim hat „Milch“ abgehakt');
    expect(
      body('de', 'notif_item_unchecked', 'Kim'),
      'Kim hat den Haken bei „Milch“ entfernt',
    );
    expect(body('de', 'notif_item_removed', 'Kim'), 'Kim hat „Milch“ gelöscht');
  });

  test('English sender: English text', () {
    expect(body('en', 'notif_item_added', 'Kim'), 'Kim added "Milch"');
    expect(body('en', 'notif_item_checked', 'Kim'), 'Kim checked off "Milch"');
    expect(body('en', 'notif_item_unchecked', 'Kim'), 'Kim unchecked "Milch"');
    expect(body('en', 'notif_item_removed', 'Kim'), 'Kim removed "Milch"');
  });

  test('no usable name: "Jemand" / "Someone", never an e-mail address', () {
    for (final name in [null, '', '  ', 'kim@example.org']) {
      expect(
        body('de', 'notif_item_checked', name),
        'Jemand hat „Milch“ abgehakt',
        reason: '$name',
      );
      expect(
        body('en', 'notif_item_checked', name),
        'Someone checked off "Milch"',
        reason: '$name',
      );
    }
  });
}
