import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'package:in_app_purchase/in_app_purchase.dart';
// A transitive dependency of in_app_purchase (its iOS implementation); it is
// the only place StoreKit's introductory offers can be read.
// ignore: depend_on_referenced_packages
import 'package:in_app_purchase_storekit/in_app_purchase_storekit.dart';
// ignore: depend_on_referenced_packages
import 'package:in_app_purchase_storekit/store_kit_2_wrappers.dart';
// ignore: depend_on_referenced_packages
import 'package:in_app_purchase_storekit/store_kit_wrappers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:shoply/data/services/supabase_service.dart';

/// Subscription product IDs - must match App Store Connect / Google Play Console
class SubscriptionProducts {
  // Monthly subscription
  static const String monthlyId = 'shoply_premium_monthly';
  // Yearly subscription
  static const String yearlyId = 'shoply_premium_yearly';

  static const Set<String> allIds = {monthlyId, yearlyId};
}

/// Subscription status enum
enum SubscriptionStatus { unknown, notSubscribed, subscribed, expired, pending }

/// Where the store query for the products stands.
enum ProductsLoad {
  /// Not asked yet (the service starts in the background after launch).
  idle,

  /// Waiting for the App Store.
  loading,

  /// The products arrived.
  loaded,

  /// The App Store did not answer in time, answered with an error or
  /// returned no products.
  failed,
}

/// Unit of a [ProTrialOffer].
enum ProTrialUnit { day, week, month, year }

/// A free trial the App Store offers with a subscription (its introductory
/// offer with the payment mode "free trial"), e.g. 2 weeks or 1 month.
@immutable
class ProTrialOffer {
  /// A trial of [count] × [unit].
  const ProTrialOffer({required this.count, required this.unit, this.eligible});

  /// How many [unit]s the trial lasts.
  final int count;

  /// The unit of [count].
  final ProTrialUnit unit;

  /// Apple's answer whether this Apple ID still gets the offer; null when
  /// StoreKit cannot say (StoreKit 1, or the check failed).
  final bool? eligible;

  /// The free trial in [product]'s introductory offer; null without one
  /// (no offer, a paid offer, Android, plain test products).
  static ProTrialOffer? of(ProductDetails product) {
    if (product is AppStoreProduct2Details) {
      for (final offer
          in product.sk2Product.subscription?.promotionalOffers ??
              const <SK2SubscriptionOffer>[]) {
        if (offer.type != SK2SubscriptionOfferType.introductory ||
            offer.paymentMode != SK2SubscriptionOfferPaymentMode.freeTrial) {
          continue;
        }
        final unit = switch (offer.period.unit) {
          SK2SubscriptionPeriodUnit.day => ProTrialUnit.day,
          SK2SubscriptionPeriodUnit.week => ProTrialUnit.week,
          SK2SubscriptionPeriodUnit.month => ProTrialUnit.month,
          SK2SubscriptionPeriodUnit.year => ProTrialUnit.year,
        };
        return _make(offer.period.value * math.max(1, offer.periodCount), unit);
      }
      return null;
    }
    if (product is AppStoreProductDetails) {
      final intro = product.skProduct.introductoryPrice;
      if (intro == null ||
          intro.paymentMode != SKProductDiscountPaymentMode.freeTrail) {
        return null;
      }
      final unit = switch (intro.subscriptionPeriod.unit) {
        SKSubscriptionPeriodUnit.day => ProTrialUnit.day,
        SKSubscriptionPeriodUnit.week => ProTrialUnit.week,
        SKSubscriptionPeriodUnit.month => ProTrialUnit.month,
        SKSubscriptionPeriodUnit.year => ProTrialUnit.year,
      };
      return _make(
        intro.subscriptionPeriod.numberOfUnits *
            math.max(1, intro.numberOfPeriods),
        unit,
      );
    }
    return null;
  }

  static ProTrialOffer? _make(int count, ProTrialUnit unit) =>
      count > 0 ? ProTrialOffer(count: count, unit: unit) : null;

  /// This offer with Apple's eligibility answer.
  ProTrialOffer withEligible(bool? value) =>
      ProTrialOffer(count: count, unit: unit, eligible: value);

  /// Length in days for day and week trials; null for months and years.
  int? get days => switch (unit) {
    ProTrialUnit.day => count,
    ProTrialUnit.week => count * 7,
    _ => null,
  };

  /// Length in months for month and year trials; null for days and weeks.
  int? get months => switch (unit) {
    ProTrialUnit.month => count,
    ProTrialUnit.year => count * 12,
    _ => null,
  };

  /// The day the subscription starts when the trial begins on [start]
  /// (calendar months; the 31st becomes the last day of a shorter month).
  DateTime endFrom(DateTime start) {
    final d = days;
    if (d != null) return DateTime(start.year, start.month, start.day + d);
    final month = start.month + months!;
    final lastDay = DateTime(start.year, month + 1, 0).day;
    return DateTime(start.year, month, math.min(start.day, lastDay));
  }

  @override
  bool operator ==(Object other) =>
      other is ProTrialOffer &&
      other.count == count &&
      other.unit == unit &&
      other.eligible == eligible;

  @override
  int get hashCode => Object.hash(count, unit, eligible);
}

/// Asks StoreKit 2 whether this Apple ID may still use [productId]'s
/// introductory offer.
typedef IntroEligibilityCheck = Future<bool> Function(String productId);

/// Service for handling in-app subscriptions (iOS & Android)
class SubscriptionService {
  static final SubscriptionService instance = SubscriptionService._(
    InAppPurchase.instance,
  );

  SubscriptionService._(
    this._iap, {
    this.productsTimeout = const Duration(seconds: 10),
    this.serverTimeout = const Duration(seconds: 15),
    this.restoreSettle = const Duration(seconds: 1),
    IntroEligibilityCheck? introEligible,
  }) : _introEligible =
           introEligible ?? SK2Product.isIntroductoryOfferEligible;

  /// A service on [iap] with short waits, for tests.
  @visibleForTesting
  factory SubscriptionService.test(
    InAppPurchase iap, {
    Duration productsTimeout = const Duration(milliseconds: 50),
    Duration serverTimeout = const Duration(milliseconds: 50),
    Duration restoreSettle = const Duration(milliseconds: 10),
    IntroEligibilityCheck? introEligible,
  }) => SubscriptionService._(
    iap,
    productsTimeout: productsTimeout,
    serverTimeout: serverTimeout,
    restoreSettle: restoreSettle,
    introEligible: introEligible ?? (_) async => true,
  );

  final InAppPurchase _iap;

  /// How long the App Store may take for the products before the paywall
  /// says it cannot be reached.
  final Duration productsTimeout;

  /// How long Apple may take to say whether the trial is still open; the
  /// shorter of 3 s and [productsTimeout].
  Duration get _eligibilityTimeout {
    const cap = Duration(seconds: 3);
    return productsTimeout < cap ? productsTimeout : cap;
  }

  /// How long a call to the account (`activate_subscription`, the status
  /// row) may take; the purchase stays valid in StoreKit either way.
  final Duration serverTimeout;

  /// How long a restore waits for StoreKit to replay a transaction after
  /// `restorePurchases()` returned (it sends them before it returns, the
  /// stream delivers them a moment later). Only "nothing found" waits it out.
  final Duration restoreSettle;

  final IntroEligibilityCheck _introEligible;

  // Stream subscription for purchase updates
  StreamSubscription<List<PurchaseDetails>>? _subscription;

  // Available products from store
  List<ProductDetails> _products = [];
  List<ProductDetails> get products => _products;

  // Products stream for reactive UI updates
  final _productsController =
      StreamController<List<ProductDetails>>.broadcast();
  Stream<List<ProductDetails>> get productsStream => _productsController.stream;

  // Current subscription status
  SubscriptionStatus _status = SubscriptionStatus.unknown;
  SubscriptionStatus get status => _status;

  // Callbacks for UI updates
  final _statusController = StreamController<SubscriptionStatus>.broadcast();
  Stream<SubscriptionStatus> get statusStream => _statusController.stream;

  // Error callback
  final _errorController = StreamController<String>.broadcast();
  Stream<String> get errorStream => _errorController.stream;

  // Loading state
  bool _isLoading = false;
  bool get isLoading => _isLoading;

  /// Where the product query stands; the paywall shows "loading" until it
  /// is [ProductsLoad.loaded] or [ProductsLoad.failed].
  final ValueNotifier<ProductsLoad> productsLoad = ValueNotifier(
    ProductsLoad.idle,
  );
  Future<void>? _productsInFlight;

  /// The free trial per product id, as StoreKit reports it (set together
  /// with the products).
  final ValueNotifier<Map<String, ProTrialOffer>> trialOffers = ValueNotifier(
    const {},
  );

  /// Purchases being written to the account right now.
  final Set<Future<void>> _activations = {};

  /// Completed when a restore sees its first replayed transaction.
  Completer<void>? _restoreSeen;

  // SharedPreferences key
  static const String _subscriptionKey = 'subscription_status';
  static const String _subscriptionExpiryKey = 'subscription_expiry';

  /// Initialize the subscription service
  Future<void> initialize() async {
    debugPrint('💳 [SUBSCRIPTION] Initializing subscription service...');

    // Check if IAP is available
    final available = await _iap.isAvailable();
    if (!available) {
      debugPrint('⚠️ [SUBSCRIPTION] In-app purchases not available');
      productsLoad.value = ProductsLoad.failed;
      _status = SubscriptionStatus.notSubscribed;
      _statusController.add(_status);
      await refreshStatusForCurrentUser();
      return;
    }

    // Load cached subscription status
    await _loadCachedStatus();

    // Listen to purchase updates
    _subscription = _iap.purchaseStream.listen(
      _onPurchaseUpdate,
      onDone: _onPurchaseStreamDone,
      onError: _onPurchaseStreamError,
    );

    // Load products from store
    await loadProducts();

    // The account entitlement (users.subscription_*) is the source of truth.
    // No silent restorePurchases() here: StoreKit restore also returns lapsed
    // subscriptions, which would re-grant premium on every launch. Renewals
    // still arrive on purchaseStream as `purchased`; restoring is the user's
    // explicit "Restore purchases" action.
    await refreshStatusForCurrentUser();

    debugPrint('✅ [SUBSCRIPTION] Subscription service initialized');
  }

  /// Loads the products (and their free trials) from the store; a call
  /// while one runs joins it. Ends in [ProductsLoad.loaded] or
  /// [ProductsLoad.failed], at the latest after [productsTimeout].
  Future<void> loadProducts() =>
      _productsInFlight ??= _loadProducts().whenComplete(
        () => _productsInFlight = null,
      );

  Future<void> _loadProducts() async {
    productsLoad.value = ProductsLoad.loading;
    debugPrint('💳 [SUBSCRIPTION] Loading products...');
    debugPrint(
      '💳 [SUBSCRIPTION] Requesting IDs: ${SubscriptionProducts.allIds}',
    );

    try {
      final stopwatch = Stopwatch()..start();
      final response = await _iap
          .queryProductDetails(SubscriptionProducts.allIds)
          .timeout(productsTimeout);
      stopwatch.stop();

      debugPrint(
        '💳 [SUBSCRIPTION] Query took ${stopwatch.elapsedMilliseconds}ms',
      );
      debugPrint(
        '💳 [SUBSCRIPTION] Found: ${response.productDetails.length}, Not found: ${response.notFoundIDs}',
      );

      if (response.notFoundIDs.isNotEmpty) {
        debugPrint(
          '⚠️ [SUBSCRIPTION] Products not found: ${response.notFoundIDs}',
        );
        debugPrint(
          '⚠️ [SUBSCRIPTION] Hint: Ensure IDs match App Store Connect AND StoreKit config',
        );
      }

      if (response.error != null) {
        debugPrint(
          '❌ [SUBSCRIPTION] Error loading products: ${response.error}',
        );
        debugPrint(
          '❌ [SUBSCRIPTION] Error code: ${response.error?.code}, source: ${response.error?.source}',
        );
        debugPrint(
          '❌ [SUBSCRIPTION] Error message: ${response.error?.message}',
        );
        debugPrint(
          '❌ [SUBSCRIPTION] Error details: ${response.error?.details}',
        );
        productsLoad.value = ProductsLoad.failed;
        return;
      }

      if (response.productDetails.isEmpty) {
        productsLoad.value = ProductsLoad.failed;
      } else {
        // Trials first, so the paywall switches its label only once.
        trialOffers.value = await _trialOffersOf(response.productDetails);
        _products = response.productDetails;
        _productsController.add(_products);
        productsLoad.value = ProductsLoad.loaded;
      }
      debugPrint(
        '✅ [SUBSCRIPTION] Loaded ${response.productDetails.length} products',
      );

      for (final product in _products) {
        debugPrint(
          '   - ${product.id}: ${product.title} - ${product.price} (${product.rawPrice} ${product.currencyCode})',
        );
      }

      if (_products.isEmpty &&
          response.notFoundIDs.isEmpty &&
          response.error == null) {
        debugPrint(
          '⚠️ [SUBSCRIPTION] No products AND no errors — StoreKit config may not be linked to scheme',
        );
      }
    } on TimeoutException {
      debugPrint('❌ [SUBSCRIPTION] Product query timed out');
      productsLoad.value = ProductsLoad.failed;
    } catch (e, st) {
      debugPrint('❌ [SUBSCRIPTION] Exception in _loadProducts: $e');
      debugPrint('❌ [SUBSCRIPTION] Stack trace: $st');
      productsLoad.value = ProductsLoad.failed;
    }
  }

  /// The free trials of [products], with Apple's eligibility where
  /// StoreKit 2 can tell it.
  Future<Map<String, ProTrialOffer>> _trialOffersOf(
    List<ProductDetails> products,
  ) async {
    // All products at once, with one short wait: the prices are already
    // there, so an unknown eligibility must not hold the paywall.
    final entries = await Future.wait(
      products.map((product) async {
        final offer = ProTrialOffer.of(product);
        if (offer == null) return null;
        bool? eligible;
        if (product is AppStoreProduct2Details) {
          try {
            eligible = await _introEligible(
              product.id,
            ).timeout(_eligibilityTimeout);
          } catch (e) {
            debugPrint(
              '⚠️ [SUBSCRIPTION] Trial eligibility unknown: ${e.runtimeType}',
            );
          }
        }
        return MapEntry(product.id, offer.withEligible(eligible));
      }),
    );
    final offers = <String, ProTrialOffer>{
      for (final entry in entries)
        if (entry != null) entry.key: entry.value,
    };
    return offers;
  }

  /// Handle purchase updates
  void _onPurchaseUpdate(List<PurchaseDetails> purchaseDetailsList) {
    debugPrint(
      '💳 [SUBSCRIPTION] Purchase update received: ${purchaseDetailsList.length} items',
    );

    for (final purchase in purchaseDetailsList) {
      debugPrint('   - ${purchase.productID}: ${purchase.status}');

      switch (purchase.status) {
        case PurchaseStatus.pending:
          _status = SubscriptionStatus.pending;
          _statusController.add(_status);
          break;

        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          final activation = _handleSuccessfulPurchase(purchase);
          _activations.add(activation);
          unawaited(
            activation.whenComplete(() => _activations.remove(activation)),
          );
          final seen = _restoreSeen;
          if (seen != null && !seen.isCompleted) seen.complete();
          break;

        case PurchaseStatus.error:
          _handlePurchaseError(purchase);
          break;

        case PurchaseStatus.canceled:
          debugPrint('💳 [SUBSCRIPTION] Purchase canceled');
          _isLoading = false;
          // Re-emit the unchanged status so listeners (paywall spinner,
          // SubscriptionNotifier) learn the purchase flow has ended.
          _statusController.add(_status);
          break;
      }

      // Complete the purchase
      if (purchase.pendingCompletePurchase) {
        _iap.completePurchase(purchase);
      }
    }
  }

  /// Handle successful purchase
  Future<void> _handleSuccessfulPurchase(PurchaseDetails purchase) async {
    debugPrint('✅ [SUBSCRIPTION] Purchase successful: ${purchase.productID}');

    _status = SubscriptionStatus.subscribed;
    _isLoading = false;

    await _activateSubscriptionForCurrentUser(purchase);

    // Cache the subscription status
    await _cacheSubscriptionStatus(
      true,
      expiry: _expiryForProduct(purchase.productID),
    );

    _statusController.add(_status);
  }

  /// Handle purchase error
  void _handlePurchaseError(PurchaseDetails purchase) {
    debugPrint('❌ [SUBSCRIPTION] Purchase error: ${purchase.error}');

    _status = SubscriptionStatus.notSubscribed;
    _isLoading = false;

    final errorMessage = purchase.error?.message ?? 'Purchase failed';
    _errorController.add(errorMessage);
    _statusController.add(_status);
  }

  void _onPurchaseStreamDone() {
    debugPrint('💳 [SUBSCRIPTION] Purchase stream closed');
    _subscription?.cancel();
  }

  void _onPurchaseStreamError(dynamic error) {
    debugPrint('❌ [SUBSCRIPTION] Purchase stream error: $error');
    _errorController.add('Purchase stream error');
  }

  /// Purchase a subscription
  Future<bool> purchaseSubscription(ProductDetails product) async {
    debugPrint('💳 [SUBSCRIPTION] Purchasing: ${product.id}');

    _isLoading = true;

    try {
      final purchaseParam = PurchaseParam(productDetails: product);

      // For subscriptions, use buyNonConsumable
      final success = await _iap.buyNonConsumable(purchaseParam: purchaseParam);

      if (!success) {
        debugPrint('❌ [SUBSCRIPTION] Purchase initiation failed');
        _isLoading = false;
        _errorController.add('Could not initiate purchase');
        return false;
      }

      return true;
    } catch (e) {
      debugPrint('❌ [SUBSCRIPTION] Purchase error: $e');
      _isLoading = false;
      _errorController.add('Purchase failed: $e');
      return false;
    }
  }

  /// Restore previous purchases (user-initiated "Restore purchases").
  ///
  /// Waits until the replayed transactions are written to the account
  /// (each call has [serverTimeout]) and returns whether Avo Pro is active
  /// then. Throws when StoreKit fails, so the paywall can say so.
  ///
  /// Note: until receipts are validated server-side, a restored transaction
  /// is trusted as an active subscription for one period from now.
  Future<bool> restorePurchases() async {
    debugPrint('💳 [SUBSCRIPTION] Restoring purchases...');

    _isLoading = true;
    final seen = _restoreSeen = Completer<void>();
    try {
      await _iap.restorePurchases();
      // StoreKit sends the transactions before restorePurchases() returns;
      // the stream delivers them a moment later.
      if (!seen.isCompleted) {
        await seen.future.timeout(restoreSettle, onTimeout: () {});
      }
      await Future.wait(List.of(_activations));

      // If no subscription was restored, mark as not subscribed
      if (_status == SubscriptionStatus.unknown) {
        _status = SubscriptionStatus.notSubscribed;
        _statusController.add(_status);
      }
      debugPrint('✅ [SUBSCRIPTION] Restore complete. Status: $_status');
      return _status == SubscriptionStatus.subscribed;
    } catch (e) {
      debugPrint('❌ [SUBSCRIPTION] Restore error: ${e.runtimeType}');
      rethrow;
    } finally {
      if (identical(_restoreSeen, seen)) _restoreSeen = null;
      _isLoading = false;
    }
  }

  /// Check if user is subscribed
  bool get isSubscribed => _status == SubscriptionStatus.subscribed;

  /// Refresh entitlement state from the signed-in Supabase account.
  Future<void> refreshStatusForCurrentUser() async {
    final user = SupabaseService.instance.currentUser;
    if (user == null) {
      _status = SubscriptionStatus.notSubscribed;
      await _cacheSubscriptionStatus(false);
      _statusController.add(_status);
      return;
    }

    try {
      final response = await SupabaseService.instance.client
          .from('users')
          .select('subscription_status, subscription_expires_at')
          .eq('id', user.id)
          .maybeSingle()
          .timeout(serverTimeout);

      final subscriptionStatus = response?['subscription_status'] as String?;
      final expiry = _parseExpiry(response?['subscription_expires_at']);
      final hasAccountPremium = _isRemoteSubscriptionActive(
        subscriptionStatus,
        expiry,
      );

      if (hasAccountPremium) {
        _status = SubscriptionStatus.subscribed;
        await _cacheSubscriptionStatus(true, expiry: expiry);
        debugPrint('✅ [SUBSCRIPTION] Account entitlement active');
      } else {
        _status = _status == SubscriptionStatus.pending
            ? SubscriptionStatus.pending
            : SubscriptionStatus.notSubscribed;
        await _cacheSubscriptionStatus(false);
        debugPrint('💳 [SUBSCRIPTION] No active account entitlement');
      }

      _statusController.add(_status);
    } catch (e) {
      debugPrint('⚠️ [SUBSCRIPTION] Could not refresh account entitlement: $e');
      _statusController.add(_status);
    }
  }

  /// Cache subscription status locally
  Future<void> _cacheSubscriptionStatus(
    bool isSubscribed, {
    DateTime? expiry,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_subscriptionKey, isSubscribed);

    if (isSubscribed) {
      // Cache expiry date (30 days for monthly, 365 for yearly)
      final expiryDate = expiry ?? DateTime.now().add(const Duration(days: 30));
      await prefs.setString(
        _subscriptionExpiryKey,
        expiryDate.toIso8601String(),
      );
    } else {
      await prefs.remove(_subscriptionExpiryKey);
    }
  }

  Future<void> _activateSubscriptionForCurrentUser(
    PurchaseDetails purchase,
  ) async {
    final user = SupabaseService.instance.currentUser;
    if (user == null) {
      debugPrint('⚠️ [SUBSCRIPTION] Purchase restored without signed-in user');
      return;
    }

    final expiry = _expiryForProduct(purchase.productID);
    final tier = _tierForProduct(purchase.productID);
    final transactionId =
        purchase.purchaseID ??
        '${purchase.productID}-${purchase.verificationData.serverVerificationData.hashCode}';

    try {
      await SupabaseService.instance.client
          .rpc(
            'activate_subscription',
            params: {
              'user_uuid': user.id,
              'tier': tier,
              'transaction_id_param': transactionId,
              'platform_param': _platformForCurrentDevice(),
              'expiry_date_param': expiry.toIso8601String(),
            },
          )
          .timeout(serverTimeout);
      await refreshStatusForCurrentUser();
      debugPrint('✅ [SUBSCRIPTION] Account entitlement saved');
    } catch (e) {
      // No client-side fallback write to users.subscription_*: entitlements
      // must only be granted by the server-side RPC.
      debugPrint('⚠️ [SUBSCRIPTION] Could not save account entitlement: $e');
    }
  }

  bool _isRemoteSubscriptionActive(String? status, DateTime? expiry) {
    if (status != 'active' && status != 'trial') return false;
    return expiry == null || expiry.isAfter(DateTime.now());
  }

  DateTime? _parseExpiry(dynamic value) {
    if (value == null) return null;
    return DateTime.tryParse(value.toString());
  }

  DateTime _expiryForProduct(String productId) {
    final days = productId == SubscriptionProducts.yearlyId ? 365 : 30;
    return DateTime.now().add(Duration(days: days));
  }

  String _tierForProduct(String productId) {
    return productId == SubscriptionProducts.yearlyId
        ? 'premium_yearly'
        : 'premium_monthly';
  }

  String _platformForCurrentDevice() {
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      _ => 'web',
    };
  }

  /// Load cached subscription status
  Future<void> _loadCachedStatus() async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getBool(_subscriptionKey) ?? false;

    if (cached) {
      // Check if subscription has expired
      final expiryString = prefs.getString(_subscriptionExpiryKey);
      if (expiryString != null) {
        final expiry = DateTime.tryParse(expiryString);
        if (expiry != null && expiry.isAfter(DateTime.now())) {
          _status = SubscriptionStatus.subscribed;
          debugPrint(
            '💳 [SUBSCRIPTION] Loaded cached subscription (valid until $expiry)',
          );
        } else {
          _status = SubscriptionStatus.expired;
          debugPrint('💳 [SUBSCRIPTION] Cached subscription expired');
        }
      }
    } else {
      _status = SubscriptionStatus.notSubscribed;
    }

    _statusController.add(_status);
  }

  /// Get product by ID
  ProductDetails? getProduct(String productId) {
    try {
      return _products.firstWhere((p) => p.id == productId);
    } catch (_) {
      return null;
    }
  }

  /// Get monthly product
  ProductDetails? get monthlyProduct =>
      getProduct(SubscriptionProducts.monthlyId);

  /// Get yearly product
  ProductDetails? get yearlyProduct =>
      getProduct(SubscriptionProducts.yearlyId);

  /// Retry loading products (for UI retry button)
  Future<void> retryLoadProducts() async {
    debugPrint('💳 [SUBSCRIPTION] Retrying product load...');
    await loadProducts();
  }

  /// Dispose resources
  void dispose() {
    _subscription?.cancel();
    _statusController.close();
    _errorController.close();
    _productsController.close();
    productsLoad.dispose();
    trialOffers.dispose();
  }
}
