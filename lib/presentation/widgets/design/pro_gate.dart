import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shoply/presentation/providers/subscription_provider.dart';
import 'package:shoply/routes/route_paths.dart';

/// Runs a Pro feature or shows the paywall (Teil A; used by both parts).
///
/// ```dart
/// await ProGate.run(context, ref, feature: 'meal_plan_to_list',
///     action: () => addWeekToList());
/// ```
/// With Pro the action runs at once. Without, the paywall opens at
/// `/pro?feature=<feature>`; when it closes with an active subscription the
/// action runs then (the original request is not lost). Offers are never Pro.
abstract final class ProGate {
  /// Whether the user has Pro right now.
  static bool hasPro(WidgetRef ref) => ref.read(isSubscribedProvider);

  static Future<void> run(
    BuildContext context,
    WidgetRef ref, {
    required String feature,
    required FutureOr<void> Function() action,
  }) async {
    if (hasPro(ref)) {
      await action();
      return;
    }
    await context.push(paywallPath(feature));
    if (!context.mounted) return;
    if (hasPro(ref)) await action();
  }

  /// The paywall path for [feature].
  static String paywallPath(String feature) => Uri(
        path: RoutePaths.pro,
        queryParameters: {'feature': feature},
      ).toString();
}
