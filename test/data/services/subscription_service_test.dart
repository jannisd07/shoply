import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
// The iOS implementation of in_app_purchase (transitive), for its product
// types.
// ignore: depend_on_referenced_packages
import 'package:in_app_purchase_storekit/in_app_purchase_storekit.dart';
// ignore: depend_on_referenced_packages
import 'package:in_app_purchase_storekit/store_kit_2_wrappers.dart';
// ignore: depend_on_referenced_packages
import 'package:in_app_purchase_storekit/store_kit_wrappers.dart';
import 'package:shoply/data/services/subscription_service.dart';

/// A store that answers with [answer] (null: never answers) and restores
/// with [restore].
class _FakeIap implements InAppPurchase {
  _FakeIap({this.answer, this.restore});

  final Future<ProductDetailsResponse>? answer;
  final Future<void> Function()? restore;
  int queries = 0;

  @override
  Future<ProductDetailsResponse> queryProductDetails(Set<String> identifiers) {
    queries++;
    return answer ?? Completer<ProductDetailsResponse>().future;
  }

  @override
  Future<void> restorePurchases({String? applicationUserName}) =>
      restore?.call() ?? Future.value();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

AppStoreProduct2Details _sk2(String id, {List<SK2SubscriptionOffer>? offers}) =>
    AppStoreProduct2Details.fromSK2Product(
      SK2Product(
        id: id,
        displayName: id,
        displayPrice: '29,99 €',
        description: '',
        price: 29.99,
        type: SK2ProductType.autoRenewable,
        priceLocale: SK2PriceLocale(currencyCode: 'EUR', currencySymbol: '€'),
        subscription: SK2SubscriptionInfo(
          subscriptionGroupID: 'pro',
          promotionalOffers: offers ?? const [],
          subscriptionPeriod: const SK2SubscriptionPeriod(
            value: 1,
            unit: SK2SubscriptionPeriodUnit.year,
          ),
        ),
      ),
    );

SK2SubscriptionOffer _offer({
  SK2SubscriptionOfferType type = SK2SubscriptionOfferType.introductory,
  SK2SubscriptionOfferPaymentMode mode =
      SK2SubscriptionOfferPaymentMode.freeTrial,
  int value = 2,
  SK2SubscriptionPeriodUnit unit = SK2SubscriptionPeriodUnit.week,
}) => SK2SubscriptionOffer(
  price: 0,
  type: type,
  period: SK2SubscriptionPeriod(value: value, unit: unit),
  periodCount: 1,
  paymentMode: mode,
);

AppStoreProductDetails _sk1(SKProductDiscountWrapper? intro) =>
    AppStoreProductDetails.fromSKProduct(
      SKProductWrapper(
        productIdentifier: SubscriptionProducts.monthlyId,
        localizedTitle: 'Monthly',
        localizedDescription: '',
        priceLocale: SKPriceLocaleWrapper(
          currencySymbol: '€',
          currencyCode: 'EUR',
          countryCode: 'DE',
        ),
        price: '2.99',
        introductoryPrice: intro,
      ),
    );

SKProductDiscountWrapper _sk1Intro(SKProductDiscountPaymentMode mode) =>
    SKProductDiscountWrapper(
      price: '0',
      priceLocale: SKPriceLocaleWrapper(
        currencySymbol: '€',
        currencyCode: 'EUR',
        countryCode: 'DE',
      ),
      numberOfPeriods: 1,
      paymentMode: mode,
      subscriptionPeriod: SKProductSubscriptionPeriodWrapper(
        numberOfUnits: 1,
        unit: SKSubscriptionPeriodUnit.month,
      ),
      identifier: null,
      type: SKProductDiscountType.introductory,
    );

void main() {
  group('ProTrialOffer.of', () {
    test('StoreKit 2: the free introductory offer', () {
      final offer = ProTrialOffer.of(
        _sk2(SubscriptionProducts.yearlyId, offers: [_offer()]),
      );
      expect(offer, const ProTrialOffer(count: 2, unit: ProTrialUnit.week));
      expect(offer!.days, 14);
    });

    test('StoreKit 2: no offer, a paid or a promotional one is no trial', () {
      expect(ProTrialOffer.of(_sk2(SubscriptionProducts.yearlyId)), isNull);
      expect(
        ProTrialOffer.of(
          _sk2(
            SubscriptionProducts.yearlyId,
            offers: [_offer(mode: SK2SubscriptionOfferPaymentMode.payUpFront)],
          ),
        ),
        isNull,
      );
      expect(
        ProTrialOffer.of(
          _sk2(
            SubscriptionProducts.yearlyId,
            offers: [_offer(type: SK2SubscriptionOfferType.promotional)],
          ),
        ),
        isNull,
      );
    });

    test('StoreKit 1: the free introductory price', () {
      expect(
        ProTrialOffer.of(_sk1(_sk1Intro(SKProductDiscountPaymentMode.freeTrail))),
        const ProTrialOffer(count: 1, unit: ProTrialUnit.month),
      );
      expect(
        ProTrialOffer.of(
          _sk1(_sk1Intro(SKProductDiscountPaymentMode.payAsYouGo)),
        ),
        isNull,
      );
      expect(ProTrialOffer.of(_sk1(null)), isNull);
    });

    test('plain products (Android, tests) have no trial', () {
      expect(
        ProTrialOffer.of(
          ProductDetails(
            id: SubscriptionProducts.yearlyId,
            title: '',
            description: '',
            price: '29,99 €',
            rawPrice: 29.99,
            currencyCode: 'EUR',
          ),
        ),
        isNull,
      );
    });

    test('a month ends on the same day, or the last day of a short month', () {
      const month = ProTrialOffer(count: 1, unit: ProTrialUnit.month);
      expect(month.endFrom(DateTime(2026, 11, 7)), DateTime(2026, 12, 7));
      expect(month.endFrom(DateTime(2027, 1, 31)), DateTime(2027, 2, 28));
      const week = ProTrialOffer(count: 2, unit: ProTrialUnit.week);
      expect(week.endFrom(DateTime(2026, 11, 7)), DateTime(2026, 11, 21));
    });
  });

  group('loading the products', () {
    test('no answer: loading, then failed after the timeout', () async {
      final service = SubscriptionService.test(_FakeIap());
      expect(service.productsLoad.value, ProductsLoad.idle);
      final done = service.loadProducts();
      expect(service.productsLoad.value, ProductsLoad.loading);
      await done;
      expect(service.productsLoad.value, ProductsLoad.failed);
      expect(service.products, isEmpty);
    });

    test('an answer: loaded, with the trials and Apple\'s eligibility', () async {
      final service = SubscriptionService.test(
        _FakeIap(
          answer: Future.value(
            ProductDetailsResponse(
              productDetails: [
                _sk2(SubscriptionProducts.yearlyId, offers: [_offer()]),
                _sk2(SubscriptionProducts.monthlyId),
              ],
              notFoundIDs: const [],
            ),
          ),
        ),
        introEligible: (id) async => false,
      );
      await service.loadProducts();
      expect(service.productsLoad.value, ProductsLoad.loaded);
      expect(service.products, hasLength(2));
      expect(service.trialOffers.value, {
        SubscriptionProducts.yearlyId: const ProTrialOffer(
          count: 2,
          unit: ProTrialUnit.week,
          eligible: false,
        ),
      });
    });

    test('an empty answer counts as failed', () async {
      final service = SubscriptionService.test(
        _FakeIap(
          answer: Future.value(
            ProductDetailsResponse(
              productDetails: const [],
              notFoundIDs: SubscriptionProducts.allIds.toList(),
            ),
          ),
        ),
      );
      await service.loadProducts();
      expect(service.productsLoad.value, ProductsLoad.failed);
    });

    test('a second call while one runs joins it', () async {
      final iap = _FakeIap();
      final service = SubscriptionService.test(iap);
      await Future.wait([service.loadProducts(), service.retryLoadProducts()]);
      expect(iap.queries, 1);
    });
  });

  group('restoring', () {
    test('nothing to restore: false, not subscribed', () async {
      final service = SubscriptionService.test(_FakeIap());
      expect(await service.restorePurchases(), isFalse);
      expect(service.status, SubscriptionStatus.notSubscribed);
      expect(service.isLoading, isFalse);
    });

    test('a StoreKit error reaches the caller', () async {
      final service = SubscriptionService.test(
        _FakeIap(restore: () async => throw Exception('store')),
      );
      await expectLater(service.restorePurchases(), throwsException);
      expect(service.isLoading, isFalse);
    });
  });
}
