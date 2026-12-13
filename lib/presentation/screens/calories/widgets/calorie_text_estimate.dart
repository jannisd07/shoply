import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/data/services/claude_service.dart';
import 'package:shoply/data/services/connectivity_service.dart';
import 'package:shoply/presentation/state/calorie_entry_provider.dart';
import 'package:shoply/presentation/widgets/design/status_row.dart';

/// "Kalorien schätzen lassen" (task `nutrition_estimate`) on S8 and S10.
///
/// One estimate at a time, never longer than [kCalorieTextEstimateDeadline];
/// a failure becomes [estimateProblem] and leaves every field as it is.
/// `quota_exceeded` is remembered for the day
/// ([calorieTextEstimateLimitReachedProvider]); after `rate_limited` the
/// estimate waits as long as the server asked before it may run again.
mixin CalorieTextEstimate<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  /// An estimate is running ("Wird geschätzt …").
  bool estimating = false;

  /// What went wrong with the last estimate; null after a result or while
  /// one runs. Never [CalorieAiProblem.limit] (the day's limit sentence
  /// takes over).
  CalorieAiProblem? estimateProblem;

  bool _waiting = false;
  int _estimateRun = 0;
  Timer? _deadline;
  Timer? _wait;

  /// The button may start an estimate now: none is running and the wait
  /// after `rate_limited` is over.
  bool get canRunEstimate => !estimating && !_waiting;

  /// The button gives way to a sentence ([CalorieEstimateNote]): estimates
  /// are off or the sign-in has expired, so pressing again cannot help.
  bool get estimateBlocked =>
      estimateProblem == CalorieAiProblem.off || estimateProblem == CalorieAiProblem.signIn;

  /// Runs the estimate for [text] and hands the result to [apply] (inside
  /// `setState`). [tag] names the screen in debug output.
  Future<void> runTextEstimate(
    String text, {
    int? servings,
    required String tag,
    required void Function(CalorieNutritionEstimate estimate) apply,
  }) async {
    if (!canRunEstimate) return;
    final run = ++_estimateRun;
    _deadline?.cancel();
    _deadline = Timer(kCalorieTextEstimateDeadline, () {
      if (!mounted || run != _estimateRun) return;
      // A late answer of this run no longer counts.
      _estimateRun++;
      _failed(tag, 'timeout', null);
    });
    setState(() {
      estimating = true;
      estimateProblem = null;
    });
    try {
      final estimate = await ref.read(calorieNutritionEstimatorProvider)(text, servings: servings);
      if (!mounted || run != _estimateRun) return;
      _deadline?.cancel();
      setState(() {
        estimating = false;
        apply(estimate);
      });
    } on ClaudeException catch (e) {
      if (!mounted || run != _estimateRun) return;
      _failed(tag, e.code, e.retryAfterS);
    } catch (e) {
      debugPrint('❌ [$tag] Estimate failed unexpectedly: ${e.runtimeType}');
      if (!mounted || run != _estimateRun) return;
      _failed(tag, 'provider_error', null);
    }
  }

  void _failed(String tag, String code, int? retryAfterS) {
    _deadline?.cancel();
    debugPrint('⚠️ [$tag] Estimate failed: $code');
    final problem = calorieAiProblemOf(code);
    if (problem == CalorieAiProblem.limit) {
      // A retry cannot work today: the limit sentence instead.
      ref.read(calorieTextEstimateLimitReachedProvider.notifier).markReached();
    }
    final busy = problem == CalorieAiProblem.busy;
    if (busy) {
      _wait?.cancel();
      _wait = Timer(calorieAiWait(retryAfterS), () {
        if (mounted) setState(() => _waiting = false);
      });
    }
    if (problem.canRetry) unawaited(AvoHaptics.error());
    setState(() {
      estimating = false;
      _waiting = busy;
      estimateProblem = problem == CalorieAiProblem.limit ? null : problem;
    });
  }

  /// "Erneut versuchen" for the status row: null while it cannot help (yet).
  VoidCallback? retryEstimate(VoidCallback run) {
    final problem = estimateProblem;
    if (problem == null || !problem.canRetry || !canRunEstimate) return null;
    return run;
  }

  @override
  void dispose() {
    _estimateRun++;
    _deadline?.cancel();
    _wait?.cancel();
    super.dispose();
  }
}

/// What went wrong with "Kalorien schätzen lassen", under the button: the
/// sentence for [problem] and "Erneut versuchen" when [onRetry] is set.
/// For a recipe ([recipe]) "no food" reads like a refusal, since there is no
/// name to check. A broken connection says "Offline" only when the device
/// is offline.
class CalorieEstimateStatus extends ConsumerWidget {
  const CalorieEstimateStatus({super.key, required this.problem, this.onRetry, this.recipe = false});

  final CalorieAiProblem problem;
  final VoidCallback? onRetry;
  final bool recipe;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offline = problem == CalorieAiProblem.offline && ref.watch(isOfflineProvider);
    final key = switch (problem) {
      CalorieAiProblem.timeout => 'cal_estimate_timeout',
      CalorieAiProblem.offline => offline ? 'cal_estimate_offline' : 'cal_estimate_no_connection',
      CalorieAiProblem.busy => 'cal_estimate_busy',
      CalorieAiProblem.limit => 'cal_estimate_limit',
      CalorieAiProblem.off => 'cal_estimate_off',
      CalorieAiProblem.signIn => 'cal_estimate_sign_in',
      CalorieAiProblem.refused || CalorieAiProblem.unreadable => 'cal_estimate_refused',
      CalorieAiProblem.noFood => recipe ? 'cal_estimate_refused' : 'cal_estimate_no_food',
      CalorieAiProblem.failed => 'cal_estimate_error',
    };
    final retry = onRetry;
    return StatusRow(
      kind: offline ? StatusKind.offline : StatusKind.sectionError,
      text: context.tr(key),
      actionLabel: retry == null ? null : context.tr('common_try_again'),
      onAction: retry,
    );
  }
}

/// A footnote in place of "Kalorien schätzen lassen" when it cannot be used
/// today: the daily limit, estimates off, or the sign-in expired.
class CalorieEstimateNote extends StatelessWidget {
  const CalorieEstimateNote({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(AvoSpacing.screen + AvoSpacing.l, AvoSpacing.s, AvoSpacing.screen, 0),
        child: Semantics(
          liveRegion: true,
          child: Text(text, style: context.text(AvoTextStyle.footnote, color: context.colors.secondaryLabel)),
        ),
      );
}

/// The footnote's text for a blocking [problem] ([CalorieTextEstimate.estimateBlocked]).
String calorieEstimateNoteText(BuildContext context, CalorieAiProblem problem) => context.tr(switch (problem) {
      CalorieAiProblem.signIn => 'cal_estimate_sign_in',
      CalorieAiProblem.off => 'cal_estimate_off',
      _ => 'cal_estimate_limit',
    });
