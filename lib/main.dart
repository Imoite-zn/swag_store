import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/models/cart.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/pages/advertise_page.dart';
import 'package:shoe_app/pages/browse_page.dart';
import 'package:shoe_app/pages/cart_page.dart';
import 'package:shoe_app/pages/confirm_page.dart';
import 'package:shoe_app/pages/home_page.dart';
import 'package:shoe_app/pages/income_page.dart';
import 'package:shoe_app/pages/info_page.dart';
import 'package:shoe_app/pages/orders_page.dart';
import 'package:shoe_app/pages/account_page.dart';
import 'package:shoe_app/pages/reset_page.dart';
import 'package:shoe_app/pages/review_page.dart';
import 'package:shoe_app/pages/sell_page.dart';
import 'package:shoe_app/pages/settings_page.dart';
import 'package:shoe_app/pages/shop_orders_page.dart';
import 'package:shoe_app/pages/shops_page.dart';
import 'package:shoe_app/theme/app_theme.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key, this.marketplace});

  /// Supplied by tests; the app creates its own.
  final Marketplace? marketplace;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(
            create: (_) => (marketplace ?? Marketplace())..start()),
        ChangeNotifierProvider(
            create: (context) => Cart(context.read<Marketplace>())),
      ],
      child: MaterialApp(
        title: appName,
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        routes: {
          '/': (context) => const HomePage(),
          '/store': (context) => const BrowsePage(),
          '/shops': (context) => const ShopsPage(),
          '/cart': (context) => const CartPage(),
          '/sell': (context) => const SellPage(),
          '/sell/orders': (context) => const ShopOrdersPage(),
          '/review': (context) => const ReviewPage(),
          '/info': (context) => const InfoPage(),
          '/settings': (context) => const SettingsPage(),
          '/orders': (context) => const OrdersPage(),
          '/advertise': (context) => const AdvertisePage(),
          '/income': (context) => const IncomePage(),
          '/account': (context) => const AccountPage(),
        },
        onGenerateRoute: (settings) {
          // Links in our emails.
          final uri = Uri.tryParse(settings.name ?? '');
          final token = uri?.queryParameters['token'] ?? '';
          final Widget? page = switch (uri?.path) {
            '/reset' => ResetPage(token: token),
            '/confirm' => ConfirmPage(token: token),
            _ => null,
          };
          if (page == null) return null;
          return MaterialPageRoute<void>(
              settings: settings, builder: (_) => page);
        },
      ),
    );
  }
}
