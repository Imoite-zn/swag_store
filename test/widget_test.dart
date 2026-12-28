import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shoe_app/components/ad_slots.dart';
import 'package:shoe_app/components/async_button.dart';
import 'package:shoe_app/components/motion.dart';
import 'package:shoe_app/main.dart';
import 'package:shoe_app/models/ad_banner.dart';
import 'package:shoe_app/models/business.dart';
import 'package:shoe_app/models/cart.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/models/money.dart';
import 'package:shoe_app/models/product.dart';
import 'package:shoe_app/pages/advertise_page.dart';
import 'package:shoe_app/pages/cart_page.dart';
import 'package:shoe_app/pages/checkout_page.dart';
import 'package:shoe_app/pages/delivery_page.dart';
import 'package:shoe_app/pages/income_page.dart';
import 'package:shoe_app/pages/orders_page.dart';
import 'package:shoe_app/pages/payment_settings_page.dart';
import 'package:shoe_app/pages/plan_page.dart';
import 'package:shoe_app/pages/review_page.dart';
import 'package:shoe_app/pages/sell_page.dart';
import 'package:shoe_app/pages/shop_orders_page.dart';
import 'package:shoe_app/theme/app_theme.dart';

import 'fake_backend.dart';

/// Gives the signed-in account an open shop on the top plan.
void openMyShop(FakeBackend backend) => backend.shop = {
      ...backend.shops.first,
      'id': 'my-shop',
      'email': 'me@example.com',
      'plan': 'premier',
      'planUntil': '2099-01-01',
    };

void main() {
  // The home page has a ticking countdown, so pumpAndSettle never settles.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> start(WidgetTester tester, Size size,
      {FakeBackend? backend,
      double textScale = 1,
      Marketplace? marketplace}) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(MyApp(
        marketplace: marketplace ?? (backend ?? FakeBackend()).marketplace()));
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
        '/settings', '/account', '/orders', '/advertise', '/income',
        '/sell/orders', '/reset?token=x', '/confirm?token=x',
      ]) {
        navigator.pushNamed(route);
        await settle(tester);
        navigator.pop();
        await settle(tester);
      }
    });
  }

  for (final (name, size, scale) in [
    ('phone', const Size(360, 760), 1.0),
    ('phone with large text', const Size(360, 760), 1.6),
    ('desktop', const Size(1440, 1000), 1.0),
  ]) {
    testWidgets('checkout and shop pages lay out without overflow on $name',
        (tester) async {
      final backend = FakeBackend();
      openMyShop(backend);
      final farm = backend.shops.first;
      final market = backend.marketplace();
      await start(tester, size,
          backend: backend, textScale: scale, marketplace: market);
      await tester.runAsync(() async {
        await market.signIn('me@example.com', 'right');
        await market.bookAd(
            AdBanner(
                id: '',
                placement: AdPlacement.hero,
                advertiser: 'Savanna Yoga and Pilates Studio',
                headline: 'Stretch out this January with us',
                body: 'Your first class is free.',
                cta: 'Book a class',
                background: AppColors.leaf,
                art: const [(ProductArt.tube, AppColors.citrus)],
                website: Uri.parse('https://savanna.example'),
                weeks: 2),
            DateTime(2027));
        final product =
            market.liveProducts.firstWhere((p) => p.vendorId == farm['id']);
        for (var i = 0; i < 2; i++) {
          await market.placeOrder(
              vendor: market.vendorById(farm['id'] as String)!,
              items: {product: 2},
              delivery: market.vendorById(farm['id'] as String)!.delivery.first,
              name: 'Amina',
              phone: '0712345678',
              email: 'amina@example.com',
              address: 'Ngong Road, second gate',
              note: 'Call first',
              total: 1234567);
        }
        await market.payForOrder('o1', PaymentMethod.mpesa, '0712345678');
        backend.settle();
      });
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.context
          .read<Cart>()
          .add(market.liveProducts.firstWhere((p) => p.vendorId == farm['id']));
      for (final page in [
        CheckoutPage(vendorId: farm['id'] as String, currency: Currency.kes),
        const OrderPage(orderId: 'o0'),
        const OrderPage(orderId: 'o1'),
        const OrdersPage(),
        const ShopOrdersPage(),
        const PlanPage(),
        const PaymentSettingsPage(),
        const DeliveryPage(),
        const AdvertisePage(),
        const IncomePage(),
        const ReviewPage(),
        const SellPage(),
        const CartPage(),
      ]) {
        navigator.push(MaterialPageRoute<void>(builder: (_) => page));
        await settle(tester);
        expect(find.byType(page.runtimeType), findsOneWidget);
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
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
    expect(find.text('Add product'), findsNothing,
        reason: 'the stall is not paid for');

    // Pay for a plan. The first try fails.
    await tester.tap(find.text('Stall plan'));
    await settle(tester);
    await tester.tap(find.text('Choose Growth'));
    await settle(tester);
    await tester.enterText(
        find.widgetWithText(TextField, 'M-Pesa number'), '0712345678');
    await tester.tap(find.text('Pay KES 15,000'));
    await settle(tester);
    expect(find.textContaining('enter your M-Pesa PIN'), findsOneWidget);
    backend.settle(paid: false);
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);
    expect(find.text('The payment was cancelled.'), findsOneWidget);
    await tester.tap(find.text('Pay KES 15,000'));
    await settle(tester);
    backend.settle();
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);
    expect(find.text('This is your plan.'), findsNothing);
    expect(find.textContaining('Your plan runs until'), findsOneWidget);
    await tester.tap(find.text('Sell'));
    await settle(tester);

    // Connect M-Pesa and set a delivery fee.
    await tester.tap(find.text('Getting paid'));
    await settle(tester);
    await tester.tap(find.text('Connect M-Pesa'));
    await settle(tester);
    for (final f in [
      'Till number', 'Store number', 'Consumer key', 'Consumer secret', //
      'Passkey',
    ]) {
      await fill(f, '123456');
    }
    await tester.tap(find.text('Save and switch on'));
    await settle(tester);
    expect(find.text('On'), findsOneWidget);
    await tester.tap(find.text('Sell'));
    await settle(tester);
    await tester.tap(find.text('Delivery'));
    await settle(tester);
    await tester.tap(find.text('Add delivery option'));
    await settle(tester);
    await fill('Name', 'Town rider');
    await fill('Where and when', 'Same day');
    await fill('Fee in KES', '250');
    await tester.tap(find.text('Save option'));
    await settle(tester);
    expect(find.text('Town rider, KES 250'), findsOneWidget);
    expect((backend.shop!['delivery'] as List).single['feeMinor'], 25000);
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

  testWidgets('a shopper chooses delivery, pays and sees the order',
      (tester) async {
    final backend = FakeBackend();
    await start(tester, const Size(1440, 1600), backend: backend);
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
    await tester.tap(find.textContaining('Check out KES'));
    await settle(tester);

    await tester.tap(find.text('Continue to payment'));
    await settle(tester);
    expect(find.text('Required'), findsNWidgets(3));
    await tester.enterText(find.widgetWithText(TextFormField, 'Name'), 'Amina');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Phone number'), '0712345678');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Delivery address'), 'Ngong Road');
    final kale =
        backend.products.firstWhere((p) => p['name'] == 'Rainbow kale');
    final price = kale['priceMinor'] as int;
    await tester.tap(find.text('Continue to payment'));
    await settle(tester);
    expect(backend.orders.single['totalMinor'], price + 30000);
    expect(find.text('Pay for your order'), findsOneWidget);

    await tester.tap(find.textContaining('Pay KES'));
    await settle(tester);
    expect(backend.payments.single['phone'], '0712345678');
    backend.settle();
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);
    expect(find.text('Thank you, it’s paid'), findsOneWidget);
    await tester.tap(find.text('Basket'));
    await settle(tester);
    expect(find.text('Your basket is empty'), findsOneWidget);
    await tester.tap(find.byTooltip('Open menu'));
    await settle(tester);
    await tester.tap(find.text('Your orders'));
    await settle(tester);
    expect(find.textContaining('SGH7KQ2X1M'), findsOneWidget);
  });

  testWidgets('a shop without payments or delivery cannot be ordered from',
      (tester) async {
    final backend = FakeBackend();
    for (final s in backend.shops) {
      s['payments'] = <Object>[];
    }
    await start(tester, const Size(1440, 1600), backend: backend);
    await tester.tap(find.byIcon(Icons.add).first);
    await settle(tester);
    await tester.tap(find.text('Basket'));
    await settle(tester);
    expect(find.textContaining('doesn’t take online orders'), findsOneWidget);
    expect(find.textContaining('Check out'), findsNothing);
  });

  testWidgets('an outside business books a banner, and pays once approved',
      (tester) async {
    final backend = FakeBackend();
    await start(tester, const Size(1440, 2600), backend: backend);
    await tester.tap(find.byTooltip('Open menu'));
    await settle(tester);
    await tester.tap(find.text('Advertise'));
    await settle(tester);
    await tester.enterText(
        find.widgetWithText(TextField, 'Email'), 'me@example.com');
    await tester.enterText(find.widgetWithText(TextField, 'Password'), 'x');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await settle(tester);
    for (final (label, value) in [
      ('Business name', 'Savanna Yoga'),
      ('Website the banner opens', 'http://savanna.example'),
      ('Headline', 'Stretch out this January'),
      ('One line about your offer', 'First class free.'),
      ('Button text', 'Book a class'),
    ]) {
      await tester.enterText(find.widgetWithText(TextFormField, label), value);
    }
    await tester.tap(find.text('Send for approval'));
    await settle(tester);
    expect(find.textContaining('starts with https://'), findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Website the banner opens'),
        'https://savanna.example');
    await tester.tap(find.text('Send for approval'));
    await settle(tester);
    expect(backend.bookings.single['url'], 'https://savanna.example');
    expect(find.text('We are checking it.'), findsOneWidget);

    await tester.tap(find.byTooltip('Open menu'));
    await settle(tester);
    await tester.tap(find.text('Review desk'));
    await settle(tester);
    expect(find.text('Opens https://savanna.example'), findsOneWidget);
    await tester.tap(find.text('Approve'));
    await settle(tester);
    expect(find.text('Record payment'), findsOneWidget);
    await tester.tap(find.byTooltip('Open menu'));
    await settle(tester);
    await tester.tap(find.text('Advertise'));
    await settle(tester);
    await tester.tap(find.text('Pay KES 3,000'));
    await settle(tester);
    await tester.tap(find.text('Pesapal'));
    await settle(tester);
    await tester.tap(find.text('Pay KES 3,000').last);
    await settle(tester);
    expect(find.text('Open Pesapal'), findsOneWidget);
    backend.settle();
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);
    expect(find.textContaining('Running until'), findsOneWidget);
  });

  testWidgets('a vendor can switch the shop to another currency',
      (tester) async {
    final backend = FakeBackend();
    openMyShop(backend);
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

  testWidgets('a vendor changes where order emails go, and opens their link',
      (tester) async {
    final backend = FakeBackend();
    openMyShop(backend);
    await start(tester, const Size(1440, 1600), backend: backend);
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .pushNamed('/sell/orders');
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Password'), 'x');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await settle(tester);
    expect(find.text('No orders yet.'), findsOneWidget);

    await tester.tap(find.text('Sell'));
    await settle(tester);
    await tester.tap(find.text('Order emails'));
    await settle(tester);
    await tester.enterText(
        find.widgetWithText(TextField, 'Email'), 'orders@example.com');
    await tester.tap(find.text('Save email'));
    await settle(tester);
    expect(find.text('Sent to orders@example.com'), findsOneWidget);
  });

  testWidgets('a forgotten password is reset through the emailed link',
      (tester) async {
    final backend = FakeBackend();
    openMyShop(backend);
    await start(tester, const Size(360, 760), backend: backend);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed('/account');
    await settle(tester);
    await tester.tap(find.text('I forgot my password'));
    await settle(tester);
    expect(find.widgetWithText(TextField, 'Password'), findsNothing);
    await tester.enterText(
        find.widgetWithText(TextField, 'Email'), 'me@example.com');
    await tester.tap(find.text('Email me a link'));
    await settle(tester);
    expect(find.textContaining('If me@example.com has an account'),
        findsOneWidget);

    // A stale link offers a new one.
    navigator.pushNamed('/reset?token=stale');
    await settle(tester);
    await tester.enterText(
        find.widgetWithText(TextField, 'New password'), 'a new password');
    await tester.tap(find.text('Save and sign in'));
    await settle(tester);
    expect(find.text('This link has expired.'), findsOneWidget);
    await tester.tap(find.text('Ask for a new link'));
    await settle(tester);
    expect(find.text('Email me a link'), findsOneWidget);

    navigator.pushNamed('/reset?token=good');
    await settle(tester);
    await tester.enterText(
        find.widgetWithText(TextField, 'New password'), 'a new password');
    await tester.tap(find.text('Save and sign in'));
    await settle(tester);
    expect(find.text('Orders'), findsOneWidget, reason: 'the shop opens');
  });

  testWidgets('a new vendor corrects and confirms their email address',
      (tester) async {
    final backend = FakeBackend()..mustConfirmEmail = true;
    await start(tester, const Size(360, 1400), backend: backend);
    await tester.tap(find.text('Sell'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Password'), 'x');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await settle(tester);
    expect(find.text('Open a shop'), findsNothing);
    expect(find.textContaining('me@example.com'), findsOneWidget);
    await tester.tap(find.text('Send again'));
    await settle(tester);
    expect(find.text('Sent. Check your spam folder too.'), findsOneWidget);

    await tester.tap(find.text('Wrong address?'));
    await settle(tester);
    await tester.enterText(
        find.widgetWithText(TextField, 'Correct email'), 'right@example.com');
    await tester.enterText(
        find.widgetWithText(TextField, 'Your password'), 'wrong');
    await tester.tap(find.text('Save and send'));
    await settle(tester);
    expect(find.text('That password is not right.'), findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextField, 'Your password'), 'right');
    await tester.tap(find.text('Save and send'));
    await settle(tester);
    expect(find.textContaining('right@example.com'), findsOneWidget);

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed('/confirm?token=stale');
    await settle(tester);
    expect(find.text('This link has expired.'), findsOneWidget);
    navigator.pushNamed('/confirm?token=good');
    await settle(tester);
    expect(find.text('Your email is confirmed'), findsOneWidget);
    await tester.tap(find.text('Open a shop'));
    await settle(tester);
    expect(find.text('Shop name'), findsOneWidget);
  });

  testWidgets('pages fade under a header that stays still', (tester) async {
    await start(tester, const Size(1200, 900));
    final brand = find.text(appName).first;
    final before = tester.getTopLeft(brand);
    // The background covers the old page, then the content appears.
    List<double> opacities() => tester
        .widgetList<FadeTransition>(find.descendant(
            of: find.byType(PageFade).last,
            matching: find.byType(FadeTransition)))
        .take(2)
        .map((f) => f.opacity.value)
        .toList();

    await tester.tap(find.text('Shops').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(opacities(), [inExclusiveRange(0, 1), 0]);
    expect(find.byType(HeroAds), findsOneWidget, reason: 'still underneath');
    expect(tester.getTopLeft(find.text(appName).last), before);
    await tester.pump(const Duration(milliseconds: 100));
    expect(opacities(), [1, inExclusiveRange(0, 1)]);
    await settle(tester);
    expect(opacities(), [1, 1]);
    expect(find.byType(HeroAds), findsNothing);
  });

  testWidgets('a busy button keeps its size and runs once', (tester) async {
    var runs = 0;
    final work = Completer<void>();
    await tester.pumpWidget(MaterialApp(
      home: Center(
        child: AsyncButton(
            label: 'Save',
            onPressed: () {
              runs++;
              return work.future;
            }),
      ),
    ));
    final size = tester.getSize(find.byType(FilledButton));
    await tester.tap(find.text('Save'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tester.getSize(find.byType(FilledButton)), size);
    await tester.tap(find.byType(FilledButton));
    expect(runs, 1);
    work.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(CircularProgressIndicator), findsNothing);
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
