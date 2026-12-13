import 'package:flutter/material.dart';

/// The localizations delegate and the app's current language. Texts come
/// from `context.tr(...)` (localization_helper.dart); the old typed getters
/// had no callers left and are gone (G9).
class AppLocalizations {
  final Locale locale;

  AppLocalizations(this.locale);

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// Language of the locale the delegate last loaded (i.e. the app's current
  /// language), for code without a BuildContext such as form validators.
  static String currentLanguageCode = 'en';

  static const List<Locale> supportedLocales = [
    Locale('en', ''), // English (default)
    Locale('de', ''), // German
  ];
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) {
    return ['en', 'de'].contains(locale.languageCode);
  }

  @override
  Future<AppLocalizations> load(Locale locale) async {
    AppLocalizations.currentLanguageCode = locale.languageCode;
    return AppLocalizations(locale);
  }

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}
