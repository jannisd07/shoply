import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:shoply/core/services/shared_preferences_provider.dart';
import 'package:shoply/presentation/state/auth_provider.dart';

// What is left of "Vielleicht auch" (Konzept 11 §1.1 item 9): the section in
// the list is gone (G4, spec 2026-12-13-artikel-hinzufuegen §4.7); its
// rhythm items are the first start chips above the add field now
// (`addRestockNamesProvider`). Hiding a name for 30 days stays: the chips'
// "Nicht mehr vorschlagen" writes here, `startSuggestionsFor` reads it. The
// storage key keeps its old name, so names hidden before stay hidden.

/// A name hidden with "Nicht mehr vorschlagen" stays away this long.
const Duration kMaybeAlsoHideFor = Duration(days: 30);

const String _hiddenKeyPrefix = 'list_maybe_also_hidden_';

/// Names hidden with "Nicht mehr vorschlagen" and until when, per account
/// on the device.
class MaybeAlsoHiddenNotifier extends StateNotifier<Map<String, DateTime>> {
  MaybeAlsoHiddenNotifier(this._ref, this._userId) : super(const {}) {
    state = _read();
  }

  final Ref _ref;
  final String? _userId;

  String get _key => '$_hiddenKeyPrefix$_userId';

  Map<String, DateTime> _read() {
    if (_userId == null) return const {};
    try {
      final raw = _ref
          .read(sharedPreferencesProvider)
          .valueOrNull
          ?.getString(_key);
      if (raw == null) return const {};
      final json = jsonDecode(raw);
      if (json is! Map) return const {};
      final now = DateTime.now();
      return {
        for (final e in json.entries)
          if (e.value is int)
            if (DateTime.fromMillisecondsSinceEpoch(e.value as int)
                case final until when until.isAfter(now))
              '${e.key}': until,
      };
    } catch (e) {
      debugPrint('⚠️ [MAYBE_ALSO] Hidden rows not read: $e');
      return const {};
    }
  }

  /// Hides [name] for [kMaybeAlsoHideFor].
  void hide(String name) {
    final next = {
      ...state,
      name.trim().toLowerCase(): DateTime.now().add(kMaybeAlsoHideFor),
    };
    state = next;
    if (_userId == null) return;
    try {
      final prefs = _ref.read(sharedPreferencesProvider).valueOrNull;
      prefs?.setString(
        _key,
        jsonEncode({
          for (final e in next.entries) e.key: e.value.millisecondsSinceEpoch,
        }),
      );
    } catch (e) {
      debugPrint('⚠️ [MAYBE_ALSO] Hidden row not stored: $e');
    }
  }
}

final maybeAlsoHiddenProvider =
    StateNotifierProvider<MaybeAlsoHiddenNotifier, Map<String, DateTime>>(
      (ref) => MaybeAlsoHiddenNotifier(ref, ref.watch(authUserIdProvider)),
    );
