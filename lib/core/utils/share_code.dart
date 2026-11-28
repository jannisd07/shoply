/// Length of a list share code (`ListRepository.generateShareCode`).
const int kShareCodeChars = 6;

final RegExp _shareCodeFormat = RegExp('^[A-Z0-9]{$kShareCodeChars}\$');

/// Spaces (also no-break and zero-width ones) and dashes people type or
/// paste between the groups of a code ("ab3 x9k", "AB3-X9K").
final RegExp _shareCodeSeparators = RegExp(
  '[\\s\\-‐-―−​-‍⁠﻿]',
);

/// The one rule for share codes, used by links, the code field and the
/// repository: separators removed, upper case. Null unless that leaves
/// exactly [kShareCodeChars] letters A-Z or digits, so a typo never reaches
/// the server.
String? parseShareCode(String? input) {
  if (input == null) return null;
  final code = input.replaceAll(_shareCodeSeparators, '').toUpperCase();
  return _shareCodeFormat.hasMatch(code) ? code : null;
}
