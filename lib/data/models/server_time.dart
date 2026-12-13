/// A time from Supabase as a local [DateTime] (G11).
///
/// `shopping_lists` and `shopping_items` keep `created_at`/`updated_at` as
/// `timestamp` without a zone, filled by `now()` in UTC, so the text has no
/// offset and [DateTime.parse] took it as local time: a list made a minute ago
/// said "vor 1 Std." and an item added at 4:01 "heute, 3:01" in Germany.
/// Text without an offset is UTC; text with one (timestamptz, the offline
/// cache) keeps it.
DateTime parseServerTime(String text) {
  final hasZone = RegExp(
    r'[ T]\d\d:\d\d.*(Z|[+-]\d\d(:?\d\d)?)$',
  ).hasMatch(text.trim());
  return DateTime.parse(hasZone ? text : '${text}Z').toLocal();
}
