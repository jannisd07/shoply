import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show MaterialApp, ThemeData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shoply/core/design/design.dart';
import 'package:shoply/data/services/subscription_service.dart';
import 'package:shoply/presentation/providers/account_status_provider.dart';
import 'package:shoply/presentation/providers/subscription_provider.dart';
import 'package:shoply/presentation/screens/subscription/paywall_screen.dart';

import '../../layout/layout_matrix.dart';

/// The parts of [SubscriptionService] the paywall touches.
class _FakeService implements SubscriptionService {
  int loads = 0;
  int retries = 0;
  final _status = StreamController<SubscriptionStatus>.broadcast();

  @override
  SubscriptionStatus get status => SubscriptionStatus.notSubscribed;

  @override
  Stream<SubscriptionStatus> get statusStream => _status.stream;

  @override
  Stream<String> get errorStream => const Stream.empty();

  @override
  Future<void> loadProducts() async => loads++;

  @override
  Future<void> retryLoadProducts() async => retries++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ProductDetails _product(String id, String price, double raw) => ProductDetails(
  id: id,
  title: id,
  description: '',
  price: price,
  rawPrice: raw,
  currencyCode: 'EUR',
);

final _products = [
  _product(SubscriptionProducts.yearlyId, '29,99 €', 29.99),
  _product(SubscriptionProducts.monthlyId, '2,99 €', 2.99),
];

/// An account that never had a trial.
const _fresh = ProSubscriptionDetails(status: 'inactive');

const _storeError = 'The App Store can’t be reached right now.';
const _offline = 'You’re offline. Buying needs a connection.';

class _Store {
  _Store({
    List<ProductDetails>? products,
    this.load = ProductsLoad.loaded,
    this.offers = const {},
  }) : products = products ?? _products;

  final List<ProductDetails> products;
  final ProductsLoad load;
  final Map<String, ProTrialOffer> offers;
  final ProSubscriptionDetails details = _fresh;
  final service = _FakeService();
  final online = StreamController<bool>.broadcast();
  final loadStates = StreamController<ProductsLoad>.broadcast();

  List<Override> get overrides => [
    subscriptionServiceProvider.overrideWithValue(service),
    subscriptionProductsProvider.overrideWith((ref) => Stream.value(products)),
    subscriptionProductsLoadProvider.overrideWith(
      (ref) => Stream.multi((c) {
        c.add(load);
        final sub = loadStates.stream.listen(c.add);
        c.onCancel = sub.cancel;
      }),
    ),
    subscriptionTrialOffersProvider.overrideWith((ref) => Stream.value(offers)),
    subscriptionStatusProvider.overrideWith(
      (ref) => Stream.value(SubscriptionStatus.notSubscribed),
    ),
    subscriptionErrorProvider.overrideWith((ref) => const Stream.empty()),
    isSubscribedProvider.overrideWithValue(false),
    proSubscriptionDetailsProvider.overrideWith((ref) async => details),
    paywallPriceCacheProvider.overrideWithValue(null),
    paywallOnlineProvider.overrideWith(
      (ref) => Stream.multi((c) {
        c.add(true);
        final sub = online.stream.listen(c.add);
        c.onCancel = sub.cancel;
      }),
    ),
  ];

  void dispose() {
    online.close();
    loadStates.close();
  }
}

const _std = LayoutCase(width: 390, scale: 1);

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> _pump(WidgetTester tester, _Store store) async {
  await loadLayoutFonts();
  tester.view.physicalSize = const Size(390 * 3, kLayoutHeight * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  addTearDown(store.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: store.overrides,
      child: layoutHarness(
        _std,
        const SizedBox(height: kLayoutHeight, child: PaywallScreen()),
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _pumpRouted(
  WidgetTester tester,
  _Store store,
  GoRouter router,
) async {
  await loadLayoutFonts();
  tester.view.physicalSize = const Size(390 * 3, kLayoutHeight * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  addTearDown(store.dispose);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: store.overrides,
      child: MediaQuery(
        data: const MediaQueryData(
          size: Size(390, kLayoutHeight),
          devicePixelRatio: 3,
          padding: EdgeInsets.only(top: 47, bottom: 34),
          viewPadding: EdgeInsets.only(top: 47, bottom: 34),
        ),
        child: MaterialApp.router(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            platform: TargetPlatform.iOS,
            fontFamily: 'CupertinoSystemText',
          ),
          routerConfig: router,
          builder: (context, child) => AvoDesignScope(child: child!),
        ),
      ),
    ),
  );
  await _settle(tester);
}

GoRouter _router(String initial) => GoRouter(
  initialLocation: initial,
  routes: [
    GoRoute(
      path: '/home',
      builder: (context, state) => const Center(child: Text('home screen')),
    ),
    GoRoute(path: '/pro', builder: (context, state) => const PaywallScreen()),
  ],
);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder, warnIfMissed: false);
  await _settle(tester);
}

void main() {
  group('P1-1 connection', () {
    testWidgets('the offline hint follows the connection while open', (
      tester,
    ) async {
      final store = _Store();
      await _pump(tester, store);
      expect(find.text(_offline), findsNothing);

      store.online.add(false);
      await _settle(tester);
      expect(find.text(_offline), findsOneWidget);

      store.online.add(true);
      await _settle(tester);
      expect(find.text(_offline), findsNothing);
    });
  });

  group('P1-2 closing', () {
    testWidgets('opened by a deep link (no page below) the X goes home', (
      tester,
    ) async {
      final router = _router('/pro');
      await _pumpRouted(tester, _Store(), router);
      expect(find.text('home screen'), findsNothing);
      await _tap(tester, find.bySemanticsLabel('Close'));
      expect(find.text('home screen'), findsOneWidget);
    });

    testWidgets('pushed over a page the X goes back to it', (tester) async {
      final router = _router('/home');
      await _pumpRouted(tester, _Store(), router);
      unawaited(router.push('/pro'));
      await _settle(tester);
      await _tap(tester, find.bySemanticsLabel('Close'));
      expect(find.text('home screen'), findsOneWidget);
      expect(router.canPop(), isFalse);
    });
  });

  group('P1-3 loading the products', () {
    testWidgets('while StoreKit loads: loading state, no error', (
      tester,
    ) async {
      final store = _Store(products: const [], load: ProductsLoad.loading);
      await _pump(tester, store);
      expect(find.text(_storeError), findsNothing);
      expect(find.byType(CupertinoActivityIndicator), findsWidgets);
    });

    testWidgets('the error shows once the query failed (answer or timeout)', (
      tester,
    ) async {
      final store = _Store(products: const [], load: ProductsLoad.loading);
      await _pump(tester, store);
      expect(find.text(_storeError), findsNothing);

      store.loadStates.add(ProductsLoad.failed);
      await _settle(tester);
      expect(find.text(_storeError), findsOneWidget);

      await _tap(tester, find.text('Try again'));
      expect(store.service.retries, 1);
    });

    testWidgets('opened before the service asked the store, it asks', (
      tester,
    ) async {
      final store = _Store(products: const [], load: ProductsLoad.idle);
      await _pump(tester, store);
      expect(store.service.loads, 1);
      expect(find.text(_storeError), findsNothing);
    });
  });

  group('P1-4 trial only with a StoreKit offer', () {
    testWidgets('no offer from StoreKit: no trial, "Subscribe"', (
      tester,
    ) async {
      await _pump(tester, _Store());
      expect(find.text('Subscribe'), findsOneWidget);
      expect(find.textContaining('days free'), findsNothing);
      expect(find.text('HOW THE TRIAL WORKS'), findsNothing);
    });

    testWidgets('StoreKit offers two weeks: "Try 14 days free"', (
      tester,
    ) async {
      await _pump(
        tester,
        _Store(
          offers: {
            SubscriptionProducts.yearlyId: const ProTrialOffer(
              count: 2,
              unit: ProTrialUnit.week,
              eligible: true,
            ),
          },
        ),
      );
      expect(find.text('Try 14 days free'), findsOneWidget);
      expect(find.text('HOW THE TRIAL WORKS'), findsOneWidget);

      // The monthly plan has no offer: no trial for it.
      await _tap(tester, find.text('Monthly'));
      expect(find.textContaining('days free'), findsNothing);
      expect(find.text('Subscribe for 2,99 € a month'), findsOneWidget);
    });

    testWidgets('Apple says the offer was used: no trial promise', (
      tester,
    ) async {
      await _pump(
        tester,
        _Store(
          offers: {
            SubscriptionProducts.yearlyId: const ProTrialOffer(
              count: 2,
              unit: ProTrialUnit.week,
              eligible: false,
            ),
          },
        ),
      );
      expect(find.textContaining('days free'), findsNothing);
      expect(find.text('You have already used the trial.'), findsOneWidget);
      expect(find.text('Subscribe'), findsOneWidget);
    });
  });

  test('paywallTrial: StoreKit 1 (eligibility unknown) asks the account', () {
    const offer = ProTrialOffer(count: 2, unit: ProTrialUnit.week);
    expect(paywallTrial(offer, _fresh).offer, offer);
    final used = paywallTrial(
      offer,
      ProSubscriptionDetails(
        status: 'expired',
        trialEndsAt: DateTime(2026, 1, 1),
      ),
    );
    expect(used.offer, isNull);
    expect(used.used, isTrue);
    expect(paywallTrial(null, _fresh), (offer: null, used: false));
  });
}
