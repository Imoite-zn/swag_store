import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shoe_app/models/cart.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/models/money.dart';

import 'fake_backend.dart';

void main() {
  late FakeBackend backend;
  late Marketplace market;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    backend = FakeBackend();
    market = backend.marketplace();
  });

  test('Kenyan shillings are the default', () {
    expect(Currency.standard.code, 'KES');
  });

  test('reads typed prices', () {
    for (final (input, minor) in [
      ('1250', 125000),
      ('1,250', 125000),
      ('1,250,000.50', 125000050),
      (' 3.5 ', 350),
      ('3,50', 350),
      ('0.05', 5),
      ('0', null),
      ('-4', null),
      ('1.234', null),
      ('1,25,0', null),
      ('NaN', null),
      ('', null),
    ]) {
      expect(Currency.kes.parse(input), minor, reason: '"$input"');
    }
    expect(Currency.ugx.parse('5,000'), 5000);
    expect(Currency.ugx.parse('5000.50'), isNull);
  });

  test('writes prices', () {
    expect(Currency.kes.format(125000), 'KES 1,250');
    expect(Currency.kes.format(123456705), 'KES 1,234,567.05');
    expect(Currency.ugx.format(5000), 'UGX 5,000');
  });

  test('basket groups by shop and keeps currencies apart', () async {
    backend.products[1].addAll({'currency': 'USD', 'priceMinor': 160});
    await market.start();
    final cart = Cart(market);
    final [avocados, kale, ...] = market.liveProducts;
    final eggs = market.liveProducts.firstWhere((p) => p.name.contains('eggs'));
    cart
      ..add(avocados)
      ..add(avocados)
      ..add(kale)
      ..add(eggs);
    expect([for (final g in cart.groups) g.items.length], [1, 1, 1],
        reason: 'one shop priced in two currencies is paid in two parts');
    expect(cart.itemCount, 4);
    expect(cart.subtotals, {
      Currency.kes: 2 * avocados.price + eggs.price,
      Currency.usd: 160,
    });
    expect(cart.savings,
        {Currency.kes: 2 * (avocados.oldPrice! - avocados.price)});

    cart.clear(kale.vendorId, Currency.usd);
    expect(cart.itemCount, 3, reason: 'only the paid part leaves the basket');
    cart.add(kale);

    // A product that stops being sold leaves the basket.
    backend.products.removeAt(0);
    await market.refresh();
    expect(cart.itemCount, 2);
  });

  test('the session survives a restart and ends on sign-out', () async {
    expect(await market.signIn('me@example.com', 'wrong'), contains('match'));
    expect(market.account, isNull);
    expect(await market.signIn('me@example.com', 'right'), isNull);

    final restarted = backend.marketplace();
    await restarted.start();
    expect(restarted.account?.email, 'me@example.com');
    await restarted.signOut();
    expect(backend.changes.last, 'POST /v1/auth/logout');

    final again = backend.marketplace();
    await again.start();
    expect(again.account, isNull);
  });

  test('an expired session signs out but still shows the store', () async {
    await market.signIn('me@example.com', 'right');
    backend.sessionValid = false;
    final restarted = backend.marketplace();
    await restarted.start();
    expect(restarted.loaded, isTrue);
    expect(restarted.account, isNull);
  });
}
