import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/core/constants/app_brand.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/core/localization/localization_helper.dart';
import 'package:shoply/core/services/shared_preferences_provider.dart';
import 'package:shoply/data/services/connectivity_service.dart';
import 'package:shoply/data/services/subscription_service.dart';
import 'package:shoply/presentation/providers/account_status_provider.dart';
import 'package:shoply/presentation/providers/subscription_provider.dart';
import 'package:shoply/presentation/screens/profile/settings/data/settings_services.dart';
import 'package:shoply/presentation/screens/profile/settings/legal_settings_screen.dart';
import 'package:shoply/presentation/screens/subscription/widgets/paywall_view.dart';
import 'package:shoply/presentation/widgets/design/pro_gate.dart';
import 'package:shoply/presentation/widgets/design/success_moment.dart';
import 'package:shoply/presentation/widgets/design/undo_toast.dart';
import 'package:shoply/routes/route_paths.dart';

/// Length of the free trial `activate_trial` grants; only the home hint
/// still uses it. The paywall shows a trial only when StoreKit reports one
/// for the plan ([ProTrialOffer]).
const int kProTrialDays = 14;

/// Apple's page for managing subscriptions ("Abo verwalten").
final Uri kManageSubscriptionsUrl = Uri.parse(
  'https://apps.apple.com/account/subscriptions',
);

/// Whether the device is online, following every change while the paywall
/// is open; overridden in tests.
final paywallOnlineProvider = StreamProvider.autoDispose<bool>((ref) async* {
  final connectivity = ConnectivityService.instance;
  yield connectivity.isOnline;
  yield* connectivity.onStatusChanged;
});

/// The Avo Pro paywall (`/pro?feature=<id>`, Konzept 18 §8). Pops with
/// `true` after a purchase so [ProGate.run] can continue the action.
class PaywallScreen extends ConsumerStatefulWidget {
  /// Creates the paywall; [feature] is the `?feature=` id.
  const PaywallScreen({super.key, this.feature});

  final String? feature;

  @override
  ConsumerState<PaywallScreen> createState() => _PaywallScreenState();
}

class _PaywallScreenState extends ConsumerState<PaywallScreen> {
  PaywallPlan _plan = PaywallPlan.yearly;
  bool _purchasing = false;
  bool _restoring = false;
  PaywallProblem? _problem;

  /// Whether this paywall already asked the store itself.
  bool _askedStore = false;

  @override
  void initState() {
    super.initState();
    // Opened before the service asked the store (it starts in the
    // background after launch): ask now instead of waiting.
    ref.listenManual(subscriptionProductsLoadProvider, (_, next) {
      if (_askedStore || next.valueOrNull != ProductsLoad.idle) return;
      _askedStore = true;
      unawaited(ref.read(subscriptionServiceProvider).loadProducts());
    }, fireImmediately: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _savePrices(ref.read(subscriptionProductsProvider).valueOrNull);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(subscriptionNotifierProvider, (_, next) {
      if (!_purchasing || next is AsyncLoading) return;
      final status = next.valueOrNull;
      if (status == SubscriptionStatus.pending) {
        setState(() => _purchasing = false);
        return;
      }
      setState(() => _purchasing = false);
      if (status == SubscriptionStatus.subscribed) _purchased();
      if (next is AsyncError) _failed();
    });
    ref.listen(subscriptionErrorProvider, (_, next) {
      final error = next.valueOrNull;
      if (error == null || error.isEmpty || !_purchasing) return;
      setState(() => _purchasing = false);
      _failed();
    });
    // StoreKit's answer is saved for the next opening (K18-10).
    ref.listen(
      subscriptionProductsProvider,
      (_, next) => _savePrices(next.valueOrNull),
    );

    final products =
        ref.watch(subscriptionProductsProvider).valueOrNull ??
        const <ProductDetails>[];
    final load =
        ref.watch(subscriptionProductsLoadProvider).valueOrNull ??
        ProductsLoad.idle;
    final offers =
        ref.watch(subscriptionTrialOffersProvider).valueOrNull ??
        const <String, ProTrialOffer>{};
    final online = ref.watch(paywallOnlineProvider).valueOrNull ?? true;
    final active = ref.watch(isSubscribedProvider);
    final status = ref.watch(subscriptionStatusProvider).valueOrNull;
    final details = ref.watch(proSubscriptionDetailsProvider).valueOrNull;

    final locale = Localizations.localeOf(context).toLanguageTag();
    final live = PaywallPrices.from(products, locale);
    // The last store prices at once (K18-10) until StoreKit answers.
    final cached = live.isComplete
        ? null
        : ref.watch(paywallPriceCacheProvider)?.read(locale);
    final prices = cached ?? live;

    final storeFailed = products.isEmpty && load == ProductsLoad.failed;
    final problem =
        _problem ??
        (!online
            ? PaywallProblem.offline
            : storeFailed
            ? PaywallProblem.store
            : null);
    // Waiting for StoreKit: no error before its answer or the timeout.
    final loading = online && products.isEmpty && !storeFailed;
    final trial = paywallTrial(offers[_productId(_plan)], details);

    final data = PaywallData(
      feature: ProFeatures.info(widget.feature),
      plan: _plan,
      yearlyPrice: prices.yearly,
      yearlyPerMonth: prices.yearlyPerMonth,
      monthlyPrice: prices.monthly,
      savingPercent: prices.savingPercent,
      pricesCached: cached != null,
      loading: loading,
      trial: trial.offer,
      trialUsed: trial.used,
      problem: problem,
      purchasing: _purchasing,
      restoring: _restoring,
      pending: status == SubscriptionStatus.pending,
      active: active,
      activeStatus: active ? paywallActiveStatus(context, details) : null,
    );

    return PaywallView(
      data: data,
      actions: PaywallActions(
        onClose: () => _leave(),
        onPlan: _choosePlan,
        onBuy: () => _buy(products),
        onRestore: _restore,
        onRetry: _retry,
        onTerms: () => _openLegal(LegalDocument.terms),
        onPrivacy: () => _openLegal(LegalDocument.privacy),
        onManage: () => unawaited(
          ref
              .read(settingsExternalActionsProvider)
              .openUrl(kManageSubscriptionsUrl),
        ),
      ),
    );
  }

  static String _productId(PaywallPlan plan) => plan == PaywallPlan.yearly
      ? SubscriptionProducts.yearlyId
      : SubscriptionProducts.monthlyId;

  void _savePrices(List<ProductDetails>? products) {
    if (!mounted || products == null || products.isEmpty) return;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final live = PaywallPrices.from(products, locale);
    if (live.isComplete) ref.read(paywallPriceCacheProvider)?.write(locale, live);
  }

  /// Back to where the paywall came from; opened by a deep link
  /// (`shoply://pro`) it is the only page, then home.
  void _leave([bool? result]) {
    if (GoRouter.maybeOf(context) == null) {
      unawaited(Navigator.of(context).maybePop(result));
    } else if (context.canPop()) {
      context.pop(result);
    } else {
      context.go(RoutePaths.home);
    }
  }

  void _choosePlan(PaywallPlan plan) {
    if (plan == _plan) return;
    unawaited(AvoHaptics.selection());
    setState(() => _plan = plan);
  }

  Future<void> _buy(List<ProductDetails> products) async {
    final id = _productId(_plan);
    ProductDetails? product;
    for (final p in products) {
      if (p.id == id) product = p;
    }
    if (product == null) return;
    setState(() {
      _purchasing = true;
      _problem = null;
    });
    final opened = await ref
        .read(subscriptionNotifierProvider.notifier)
        .purchase(product);
    // The store sheet did not open; the error listener may already have
    // reported it.
    if (!opened && mounted && _purchasing) {
      setState(() => _purchasing = false);
      _failed();
    }
  }

  void _purchased() {
    // SuccessMoment brings its own success haptic. It lives on the root
    // overlay, so it stays after the pop.
    unawaited(
      showSuccessMoment(
        context,
        title: context.tr(
          'pro_success_title',
          params: {'pro': AppBrand.proName},
        ),
      ),
    );
    _leave(true);
  }

  void _failed() {
    unawaited(AvoHaptics.error());
    setState(() => _problem = PaywallProblem.purchase);
  }

  Future<void> _restore() async {
    setState(() {
      _restoring = true;
      _problem = null;
    });
    final bool restored;
    try {
      restored = await ref.read(subscriptionNotifierProvider.notifier).restore();
    } catch (e) {
      debugPrint('❌ [PAYWALL] Restore failed: ${e.runtimeType}');
      if (mounted) {
        unawaited(AvoHaptics.error());
        setState(() {
          _restoring = false;
          _problem = PaywallProblem.restore;
        });
      }
      return;
    }
    if (!mounted) return;
    setState(() => _restoring = false);
    if (restored) unawaited(AvoHaptics.success());
    AvoToast.show(
      context,
      message: context.tr(
        restored ? 'pro_restored' : 'pro_restore_none',
        params: {'pro': AppBrand.proName},
      ),
    );
  }

  void _retry() {
    final problem = _problem;
    setState(() => _problem = null);
    if (problem == PaywallProblem.restore) {
      unawaited(_restore());
    } else {
      unawaited(ref.read(subscriptionServiceProvider).retryLoadProducts());
    }
  }

  void _openLegal(LegalDocument document) {
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => LegalDocumentScreen(document: document),
      ),
    );
  }
}

/// The trial the paywall may promise for a plan: StoreKit's free [offer]
/// for it, if Apple says this Apple ID still gets it (StoreKit 1 cannot
/// say; then the account decides). Without an offer nothing about a trial.
({ProTrialOffer? offer, bool used}) paywallTrial(
  ProTrialOffer? offer,
  ProSubscriptionDetails? details,
) {
  if (offer == null) return (offer: null, used: false);
  final eligible = offer.eligible ?? details?.trialEligible;
  if (eligible == true) return (offer: offer, used: false);
  final used =
      offer.eligible == false || (details != null && details.trialEndsAt != null);
  return (offer: null, used: used);
}

/// The status line of "Du hast {pro}" (Konzept 18 §8.6). A renewing
/// subscription shows only "Aktiv": its end date is the app's own estimate.
String paywallActiveStatus(
  BuildContext context,
  ProSubscriptionDetails? details,
) {
  final locale = Localizations.localeOf(context).toLanguageTag();
  final date = DateFormat.yMMMEd(locale);
  final trialEnd = details?.trialEndsAt;
  final expires = details?.expiresAt;
  if (details != null && details.isTrial && trialEnd != null) {
    return context.tr(
      'pro_active_trial',
      params: {'date': date.format(trialEnd)},
    );
  }
  if (details?.status == 'cancelled' && expires != null) {
    return context.tr(
      'pro_active_cancelled',
      params: {'date': date.format(expires)},
    );
  }
  return context.tr('pro_active');
}

/// The prices the plan rows show, from the StoreKit products.
class PaywallPrices {
  /// Creates the prices.
  const PaywallPrices({
    this.yearly,
    this.yearlyPerMonth,
    this.monthly,
    this.savingPercent,
  });

  /// Reads [products] (store-formatted prices; the monthly share of the
  /// yearly plan rounded down to the cent, the saving rounded down).
  factory PaywallPrices.from(List<ProductDetails> products, String locale) {
    ProductDetails? yearly;
    ProductDetails? monthly;
    for (final p in products) {
      if (p.id == SubscriptionProducts.yearlyId) yearly = p;
      if (p.id == SubscriptionProducts.monthlyId) monthly = p;
    }
    String? perMonth;
    int? saving;
    if (yearly != null) {
      final format = NumberFormat.simpleCurrency(
        locale: locale,
        name: yearly.currencyCode,
      );
      perMonth = format.format((yearly.rawPrice / 12 * 100).floor() / 100);
    }
    if (yearly != null && monthly != null && monthly.rawPrice > 0) {
      final percent = ((1 - yearly.rawPrice / (monthly.rawPrice * 12)) * 100)
          .floor();
      if (percent > 0) saving = percent;
    }
    return PaywallPrices(
      yearly: yearly?.price,
      yearlyPerMonth: perMonth,
      monthly: monthly?.price,
      savingPercent: saving,
    );
  }

  final String? yearly;
  final String? yearlyPerMonth;
  final String? monthly;
  final int? savingPercent;

  /// Both plans have a price.
  bool get isComplete => yearly != null && monthly != null;

  Map<String, Object?> _toJson(String locale) => {
    'locale': locale,
    'yearly': yearly,
    'yearlyPerMonth': yearlyPerMonth,
    'monthly': monthly,
    'savingPercent': savingPercent,
  };

  @override
  bool operator ==(Object other) =>
      other is PaywallPrices &&
      other.yearly == yearly &&
      other.yearlyPerMonth == yearlyPerMonth &&
      other.monthly == monthly &&
      other.savingPercent == savingPercent;

  @override
  int get hashCode =>
      Object.hash(yearly, yearlyPerMonth, monthly, savingPercent);
}

/// The prices of the last StoreKit answer on this device (Konzept 18 §8.5,
/// K18-10), so the paywall never opens with "…" twice. Kept per language:
/// another locale formats differently and is read as no cache. The prices
/// belong to the App Store country, not the account, so they survive a
/// sign-out (`account_local_data.dart`).
class PaywallPriceCache {
  /// A cache in [prefs].
  PaywallPriceCache(this._prefs);

  /// The SharedPreferences key.
  static const key = 'pro_price_cache_v1';

  final SharedPreferences _prefs;

  /// The cached prices for [locale], or null.
  PaywallPrices? read(String locale) {
    final raw = _prefs.getString(key);
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      if (json['locale'] != locale) return null;
      final prices = PaywallPrices(
        yearly: json['yearly'] as String?,
        yearlyPerMonth: json['yearlyPerMonth'] as String?,
        monthly: json['monthly'] as String?,
        savingPercent: json['savingPercent'] as int?,
      );
      return prices.isComplete ? prices : null;
    } catch (e) {
      debugPrint('⚠️ [PAYWALL] Price cache unreadable: ${e.runtimeType}');
      return null;
    }
  }

  /// Saves [prices] for [locale] when they are complete and changed.
  void write(String locale, PaywallPrices prices) {
    if (!prices.isComplete || read(locale) == prices) return;
    unawaited(_prefs.setString(key, jsonEncode(prices._toJson(locale))));
  }
}

/// The price cache once the preferences are loaded (null before).
final paywallPriceCacheProvider = Provider<PaywallPriceCache?>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider).valueOrNull;
  return prefs == null ? null : PaywallPriceCache(prefs);
});
