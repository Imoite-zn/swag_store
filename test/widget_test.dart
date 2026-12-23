import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shoe_app/components/ad_slots.dart';
import 'package:shoe_app/main.dart';
import 'package:shoe_app/models/product.dart';

import 'fake_backend.dart';

void main() {
  // The home page has a ticking countdown, so pumpAndSettle never settles.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> start(WidgetTester tester, Size size,
      {FakeBackend? backend, double textScale = 1}) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
        MyApp(marketplace: (backend ?? FakeBackend()).marketplace()));
    await settle(tester);
  }

  for (final (name, size, scale) in [
    ('phone', const Size(360, 760), 1.0),
    ('phone with large text', const Size(360, 760), 1.6),
    ('tablet', const Size(900, 1100), 1.0),
    ('small desktop', const Size(1100, 900), 1.0),
    ('desktop', const Size(1440, 1000), 1.0),
  ]) {
    testWidgets('every page lays out without overflow on $name',
        (tester) async {
      await start(tester, size, textScale: scale);
      expect(find.byType(HeroAds), findsOneWidget);
      expect(find.textContaining('Sponsored by'), findsWidgets);
      for (var i = 0; i < 12; i++) {
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -500));
        await tester.pump(const Duration(milliseconds: 50));
      }
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      for (final route in [
        '/store', '/shops', '/cart', '/sell', '/review', '/info', //
        '/settings', '/account',
      ]) {
        navigator.pushNamed(route);
        await settle(tester);
        navigator.pop();
        await settle(tester);
      }
    });
  }

  testWidgets('a product can be added from its page and shows in the basket',
      (tester) async {
    await start(tester, const Size(1440, 1000));
    await tester.tap(find.text('Shops'));
    await settle(tester);
    await tester.tap(find.text('Green Ridge Farm'));
    await settle(tester);
    await tester.tap(find.text('Rainbow kale'));
    await settle(tester);
    await tester.tap(find.text('Add to basket'));
    await settle(tester);
    await tester.tap(find.text('Basket'));
    await settle(tester);
    expect(find.text('From Green Ridge Farm'), findsOneWidget);
    expect(find.text('Subtotal'), findsOneWidget);
  });

  testWidgets('a vendor opens a shop and lists a product through review',
      (tester) async {
    final backend = FakeBackend();
    await start(tester, const Size(1440, 1600), backend: backend);
    Future<void> fill(String label, String value) =>
        tester.enterText(find.widgetWithText(TextFormField, label), value);
    Future<void> approve() async {
      await tester.tap(find.byTooltip('Open menu'));
      await settle(tester);
      await tester.tap(find.text('Review desk'));
      await settle(tester);
      await tester.tap(find.text('Approve'));
      await settle(tester);
      expect(find.text('Nothing is waiting for review.'), findsOneWidget);
    }

    // Apply to open a shop.
    await tester.tap(find.text('Sell'));
    await settle(tester);
    await tester.enterText(
        find.widgetWithText(TextField, 'Email'), 'me@example.com');
    await tester.enterText(
        find.widgetWithText(TextField, 'Password'), 'correct horse');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await settle(tester);
    expect(find.text('KES, Kenyan shilling'), findsOneWidget);
    await fill('Shop name', 'Bean Co');
    await fill('What you sell, in a few words', 'Beans');
    await fill('Where you are based', 'Here');
    await fill('Contact email', 'b@example.com');
    await fill('Certificate number', 'ABC-12345');
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await settle(tester);
    await tester.tap(find.text('Ecocert').last);
    await settle(tester);
    await tester.tap(find.text('Send for approval'));
    await settle(tester);
    expect(find.text('Choose when your certificate expires.'), findsOneWidget);
    await tester.tap(find.text('Choose expiry date'));
    await settle(tester);
    await tester.tap(find.text('OK'));
    await settle(tester);
    await tester.tap(find.byType(CheckboxListTile));
    await tester.tap(find.text('Send for approval'));
    await settle(tester);
    expect(find.text('In review'), findsOneWidget);
    expect(find.text('Add product'), findsNothing);

    await approve();
    await tester.tap(find.text('Sell'));
    await settle(tester);
    await tester.tap(find.text('Add product'));
    await settle(tester);
    await fill('Product name', 'Black beans');
    await fill('Size or weight', '1 kg');
    await fill('Price in KES', '1,350');
    await fill('Description', 'Dry beans');
    await fill('Full ingredient list', 'Organic beans, aspartame');
    await tester.tap(find.byType(DropdownButtonFormField<Category>));
    await settle(tester);
    await tester.tap(find.text('Pantry').last);
    await settle(tester);
    await tester.tap(find.text('Send for review'));
    await settle(tester);
    expect(find.textContaining('Not allowed in organic products: aspartame'),
        findsOneWidget);
    expect(backend.mine, isEmpty);

    await fill('Full ingredient list', 'Organic beans');
    await tester.tap(find.text('Send for review'));
    await settle(tester);
    expect(backend.mine.single['priceMinor'], 135000);
    expect(backend.mine.single['currency'], 'KES');
    expect(find.text('KES 1,350'), findsOneWidget);

    await approve();
    expect(backend.mine.single['status'], 'approved');
  });

  testWidgets('a vendor can switch the shop to another currency',
      (tester) async {
    final backend = FakeBackend();
    backend.shop = {
      ...backend.shops.first,
      'id': 'my-shop',
      'email': 'me@example.com'
    };
    await start(tester, const Size(1440, 1600), backend: backend);
    await tester.tap(find.text('Sell'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Password'), 'x');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await settle(tester);
    await tester.tap(find.text('KES, Kenyan shilling'));
    await settle(tester);
    await tester.tap(find.text('USD, US dollar').last);
    await settle(tester);
    expect(backend.shop!['currency'], 'USD');
    await tester.tap(find.text('Add product'));
    await settle(tester);
    expect(find.text('Price in USD'), findsOneWidget);
  });

  testWidgets('says when the store cannot be reached, and recovers',
      (tester) async {
    final backend = FakeBackend()..offline = true;
    await start(tester, const Size(360, 760), backend: backend);
    expect(find.textContaining('Can’t reach the store'), findsOneWidget);
    backend.offline = false;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(find.byType(HeroAds), findsOneWidget);
  });
}
