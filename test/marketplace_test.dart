import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shoe_app/models/ad_banner.dart';
import 'package:shoe_app/models/cart.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/models/product.dart';
import 'package:shoe_app/models/vendor.dart';
import 'package:shoe_app/services/organic_policy.dart';

void main() {
  late DateTime now;
  late Marketplace market;

  setUp(() {
    now = DateTime(2030, 6, 15, 12);
    market = Marketplace(clock: () => now);
  });

  String? openShop({String name = 'Test Farm', DateTime? expires}) =>
      market.openShop(
        name: name,
        tagline: 'Beans',
        location: 'Here',
        email: 'farm@example.com',
        certificate: OrganicCertificate(
            body: 'Ecocert',
            number: 'ABC-12345',
            expires: expires ?? DateTime(2030, 6, 20)),
      );

  String? submit({String ingredients = 'Organic beans', double price = 2}) =>
      market.submitProduct(
        name: 'Test beans',
        description: 'Beans',
        ingredients: ingredients,
        category: Category.pantry,
        price: price,
        unit: '1 kg',
        art: ProductArt.pouch,
        color: Colors.green,
      );

  bool onSale() => market.liveProducts.any((p) => p.name == 'Test beans');

  test('a shop and its products go live only after both are approved', () {
    expect(openShop(), isNull);
    final id = market.myVendor!.id;
    expect(market.liveVendors.any((v) => v.id == id), isFalse);
    expect(submit(), contains('must be approved'));

    market.reviewVendor(id, approve: true);
    expect(submit(), isNull);
    expect(onSale(), isFalse);

    market.reviewProduct(market.pendingProducts.single.id, approve: true);
    expect(onSale(), isTrue);
  });

  test('refuses expired certificates, duplicate names and a second shop', () {
    expect(openShop(expires: DateTime(2030, 6, 14)), contains('expired'));
    expect(openShop(name: 'hive & home'), contains('already uses'));
    expect(openShop(expires: DateTime(2030, 6, 15)), isNull);
    expect(openShop(name: 'Another'), contains('already have'));
  });

  test('a rejected shop can apply again', () {
    openShop();
    market.reviewVendor(market.myVendor!.id, approve: false);
    expect(openShop(), isNull);
    expect(market.pendingVendors, hasLength(1));
  });

  test('refuses synthetic ingredients and bad prices', () {
    openShop();
    market.reviewVendor(market.myVendor!.id, approve: true);
    expect(submit(ingredients: 'Beans, Sodium Benzoate'),
        contains('sodium benzoate'));
    expect(submit(ingredients: ' '), isNotNull);
    expect(submit(price: 0), isNotNull);
    expect(submit(price: double.nan), isNotNull);
    expect(market.pendingProducts, isEmpty);
  });

  test('ingredient screen matches whole words', () {
    expect(OrganicPolicy.prohibitedIn('Organic abhatta flour'), isEmpty);
    expect(OrganicPolicy.prohibitedIn('BHT'), ['bht']);
  });

  test('demo listings meet the policy', () {
    for (final p in market.liveProducts) {
      expect(OrganicPolicy.productProblem(p), isNull, reason: p.name);
    }
  });

  test('an expired certificate takes shop, products, ads and basket offline',
      () {
    final cart = Cart(market)..add(market.liveProducts.first);
    expect(cart.itemCount, 1);
    now = DateTime(2040);
    expect(market.liveVendors, isEmpty);
    expect(market.liveProducts, isEmpty);
    expect(market.adsFor(AdPlacement.hero), isEmpty);
    expect(cart.itemCount, 0);
    expect(cart.subtotal, 0);
  });

  test('basket groups by shop and totals quantities', () {
    final cart = Cart(market);
    final a = market.liveProductsOf('greenridge').first; // 3.20, was 4.50
    final b = market.liveProductsOf('meadow').first; // 2.90
    cart
      ..add(a)
      ..add(a)
      ..add(b);
    expect(cart.byVendor.keys.map((v) => v.id), ['greenridge', 'meadow']);
    expect(cart.subtotal, closeTo(9.30, 1e-9));
    expect(cart.savings, closeTo(2.60, 1e-9));
    cart.setQuantity(a, 0);
    expect(cart.itemCount, 1);
  });

  test('ads run only inside their booked dates', () {
    AdBanner ad(DateTime? start, DateTime? end) => AdBanner(
          id: 'x',
          placement: AdPlacement.inline,
          advertiser: 'x',
          headline: 'x',
          body: 'x',
          cta: 'x',
          background: Colors.green,
          art: const [],
          category: Category.baby,
          startsAt: start,
          endsAt: end,
        );
    expect(ad(null, null).isRunning(now), isTrue);
    expect(ad(DateTime(2030, 7), null).isRunning(now), isFalse);
    expect(ad(null, DateTime(2030, 6)).isRunning(now), isFalse);
  });
}
