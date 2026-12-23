import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shoe_app/models/ad_banner.dart';
import 'package:shoe_app/models/business.dart';
import 'package:shoe_app/models/money.dart';
import 'package:shoe_app/models/product.dart';
import 'package:shoe_app/models/vendor.dart';
import 'package:shoe_app/services/market_api.dart';

class Account {
  const Account(
      {required this.email,
      required this.isStaff,
      this.mustConfirmEmail = false});

  final String email;
  final bool isStaff;

  /// Whether they still need to open the link we emailed them.
  final bool mustConfirmEmail;
}

/// The app's view of the backend: what's for sale, who is signed in, and their
/// shop. The backend decides what is allowed; methods that change something
/// return the problem to show, or null when it worked.
class Marketplace extends ChangeNotifier {
  Marketplace({MarketApi? api}) : _api = api ?? MarketApi();

  static const _tokenKey = 'session';
  static const _ordersKey = 'orders';

  final MarketApi _api;
  bool _disposed = false;

  /// True once the catalogue has loaded at least once.
  bool loaded = false;

  /// Why the catalogue could not load, while [loaded] is false.
  String? loadProblem;

  List<Vendor> liveVendors = const [];
  List<Product> liveProducts = const [];
  List<AdBanner> _ads = const [];
  final int _adSeed = Random().nextInt(1 << 30);

  List<Plan> plans = const [];

  /// KES cents a week.
  Map<AdPlacement, int> adPrices = const {};

  /// Ways to pay Mezens itself, for stall plans and ads.
  List<PaymentMethod> ownPayments = const [];

  Account? account;
  Vendor? myVendor;
  List<Product> myProducts = const [];
  List<AdBanner> myAds = const [];
  List<PaymentAccount> myPaymentAccounts = const [];

  /// What each plan the shop can move to now would cost, by plan id.
  Map<String, int> planPrices = const {};

  /// Included banner weeks that are still unused.
  int bannerWeeks = 0;

  /// Null until staff open the review desk.
  List<Vendor>? pendingVendors;
  List<Product> pendingProducts = const [];
  List<AdBanner> pendingAds = const [];

  /// Approved, but not paid for.
  List<Vendor> unpaidVendors = const [];
  List<AdBanner> unpaidAds = const [];

  // ---- Loading ----

  /// Restores the last session and loads the store.
  Future<void> start() async {
    loadProblem = null;
    _changed();
    _api.token ??= (await SharedPreferences.getInstance()).getString(_tokenKey);
    try {
      await Future.wait([_loadCatalog(), _loadAccount()]);
    } on ApiException catch (e) {
      loadProblem = e.message;
    }
    _changed();
  }

  /// Fetches the latest catalogue and account. Keeps what's on screen if the
  /// backend can't be reached.
  Future<void> refresh() async {
    try {
      await Future.wait([_loadCatalog(), _loadAccount()]);
    } on ApiException {
      // Stale content beats an error page.
    }
    _changed();
  }

  Future<void> _loadCatalog() async {
    final json = await _api.send('GET', '/v1/catalog');
    liveVendors = _list(json['shops'], Vendor.fromJson);
    liveProducts = _list(json['products'], Product.fromJson);
    // Some spots show fewer ads than are booked, so each visit gets its own
    // order and every advertiser gets a fair share.
    _ads = _list(json['ads'], AdBanner.fromJson)..shuffle(Random(_adSeed));
    plans = _list(json['plans'], Plan.fromJson);
    final prices = json['adPrices'] as Map<String, dynamic>;
    adPrices = {
      for (final p in AdPlacement.values) p: prices[p.name] as int,
    };
    ownPayments = PaymentMethod.listFrom(json['payments']);
    loaded = true;
  }

  Future<void> _loadAccount() async {
    final token = _api.token;
    if (token == null) return;
    final Map<String, dynamic> json;
    try {
      json = await _api.send('GET', '/v1/me');
    } on ApiException catch (e) {
      if (e.status != 401) rethrow;
      if (_api.token == token) await _forgetSession();
      return;
    }
    if (_api.token != token) return; // signed out while this was loading
    account = Account(
        email: json['email'] as String,
        isStaff: json['isStaff'] as bool,
        mustConfirmEmail: json['mustConfirmEmail'] as bool);
    final shop = json['shop'] as Map<String, dynamic>?;
    myVendor = shop == null ? null : Vendor.fromJson(shop);
    myProducts = _list(json['products'], Product.fromJson);
    myAds = _list(json['ads'], AdBanner.fromJson);
    myPaymentAccounts = _list(json['accounts'], PaymentAccount.fromJson);
    planPrices = (json['planPrices'] as Map<String, dynamic>).cast();
    bannerWeeks = json['bannerWeeks'] as int;
  }

  static List<T> _list<T>(
          Object? json, T Function(Map<String, dynamic>) convert) =>
      [for (final item in json as List) convert(item as Map<String, dynamic>)];

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Makes a change, then shows its effect.
  Future<String?> _change(String method, String path,
      [Map<String, dynamic>? body]) async {
    try {
      await _api.send(method, path, body);
    } on ApiException catch (e) {
      if (e.status == 401) {
        await _forgetSession();
        _changed();
      }
      return e.message;
    }
    await refresh();
    return null;
  }

  // ---- Shopping ----

  Vendor? vendorById(String? id) =>
      liveVendors.where((v) => v.id == id).firstOrNull;

  List<Product> liveProductsOf(String vendorId) =>
      liveProducts.where((p) => p.vendorId == vendorId).toList();

  List<AdBanner> adsFor(AdPlacement placement) =>
      _ads.where((a) => a.placement == placement).toList();

  List<Product> searchProducts(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return liveProducts
        .where((p) =>
            p.name.toLowerCase().contains(q) ||
            p.category.label.toLowerCase().contains(q) ||
            p.diets.any((d) => d.label.toLowerCase().contains(q)) ||
            p.vendorName.toLowerCase().contains(q))
        .toList();
  }

  List<Vendor> searchVendors(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return liveVendors.where((v) => v.name.toLowerCase().contains(q)).toList();
  }

  // ---- Orders ----

  /// Places an order with one shop. Returns it unpaid, or throws an
  /// [ApiException] with the problem.
  Future<Order> placeOrder({
    required Vendor vendor,
    required Map<Product, int> items,
    required DeliveryOption delivery,
    required String name,
    required String phone,
    required String email,
    required String address,
    required String note,
    required int total,
  }) async {
    final Order order;
    try {
      order = Order.fromJson(await _api.send('POST', '/v1/orders', {
        'shopId': vendor.id,
        'items': [
          for (final MapEntry(key: p, value: n) in items.entries)
            {'productId': p.id, 'quantity': n},
        ],
        'deliveryId': delivery.id,
        'name': name,
        'phone': phone,
        'email': email,
        'address': address,
        'note': note,
        'totalMinor': total,
      }));
    } on ApiException catch (e) {
      // A price or product changed, so show the current ones.
      if (e.status == 409 || e.status == 422) await refresh();
      rethrow;
    }
    final prefs = await SharedPreferences.getInstance();
    final ids = prefs.getStringList(_ordersKey) ?? [];
    await prefs.setStringList(_ordersKey, [order.id, ...ids.take(49)]);
    return order;
  }

  Future<Order> order(String id) async =>
      Order.fromJson(await _api.send('GET', '/v1/orders/$id'));

  /// Orders placed on this device, newest first.
  Future<List<Order>> myOrders() async {
    final ids =
        (await SharedPreferences.getInstance()).getStringList(_ordersKey) ?? [];
    final found = await Future.wait(ids.map((id) async {
      try {
        return await order(id);
      } on ApiException catch (e) {
        if (e.status != 404) rethrow;
        return null;
      }
    }));
    return found.nonNulls.toList();
  }

  // ---- Payments ----

  Future<Payment> payForOrder(String id, PaymentMethod method, String phone) =>
      _pay('/v1/orders/$id/pay', method, phone);

  Future<Payment> payForPlan(Plan plan, PaymentMethod method, String phone) =>
      _pay('/v1/shop/plan', method, phone, plan.id);

  Future<Payment> payForAd(AdBanner ad, PaymentMethod method, String phone) =>
      _pay('/v1/ads/bookings/${ad.id}/pay', method, phone);

  Future<Payment> _pay(String path, PaymentMethod method, String phone,
          [String? plan]) async =>
      Payment.fromJson(await _api.send('POST', path, {
        'method': method.name,
        'phone': phone,
        if (plan != null) 'plan': plan,
      }));

  Future<Payment> payment(String id) async =>
      Payment.fromJson(await _api.send('GET', '/v1/payments/$id'));

  // ---- Accounts ----

  Future<String?> signIn(String email, String password) =>
      _startSession('/v1/auth/login', {'email': email, 'password': password});

  Future<String?> createAccount(String email, String password) => _startSession(
      '/v1/auth/register', {'email': email, 'password': password});

  /// Emails a link for choosing a new password, if the account exists.
  Future<String?> forgotPassword(String email) async {
    try {
      await _api.send('POST', '/v1/auth/forgot', {'email': email});
    } on ApiException catch (e) {
      return e.message;
    }
    return null;
  }

  /// Uses the token from a confirmation email. Throws an [ApiException] with
  /// the problem.
  Future<bool> confirmEmail(String token) async {
    await _api.send('POST', '/v1/auth/confirm', {'token': token});
    await refresh();
    return true;
  }

  /// Sends that email again, to a corrected address if one is given.
  Future<String?> resendConfirmation({String? email, String? password}) =>
      _change('POST', '/v1/auth/confirm/send', {
        if (email != null) 'email': email,
        if (password != null) 'password': password,
      });

  /// Uses the token from a reset email, and signs in.
  Future<String?> resetPassword(String token, String password) =>
      _startSession('/v1/auth/reset', {'token': token, 'password': password});

  Future<String?> _startSession(String path, Map<String, dynamic> body) async {
    try {
      final json = await _api.send('POST', path, body);
      _api.token = json['token'] as String;
      await (await SharedPreferences.getInstance())
          .setString(_tokenKey, _api.token!);
      await _loadAccount();
    } on ApiException catch (e) {
      return e.message;
    } finally {
      _changed();
    }
    return null;
  }

  Future<void> signOut() async {
    // Ends the session on the backend too, if it can be reached.
    final ended = _api.send('POST', '/v1/auth/logout');
    await _forgetSession();
    _changed();
    try {
      await ended;
    } on ApiException {
      // The token is already gone from this device.
    }
  }

  Future<void> _forgetSession() async {
    _api.token = null;
    account = null;
    myVendor = null;
    myProducts = const [];
    myAds = const [];
    myPaymentAccounts = const [];
    planPrices = const {};
    bannerWeeks = 0;
    pendingVendors = null;
    pendingProducts = const [];
    pendingAds = const [];
    unpaidVendors = const [];
    unpaidAds = const [];
    await (await SharedPreferences.getInstance()).remove(_tokenKey);
  }

  // ---- Selling ----

  /// Applies to open a shop, or to reopen one after a refusal or an expired
  /// certificate.
  Future<String?> openShop({
    required String name,
    required String tagline,
    required String location,
    required String email,
    required Currency currency,
    required OrganicCertificate certificate,
  }) =>
      _change('PUT', '/v1/shop', {
        'name': name,
        'tagline': tagline,
        'location': location,
        'email': email,
        'currency': currency.code,
        'certificate': certificate.toJson(),
      });

  /// Sets what new products are priced in. Existing products don't change.
  Future<String?> setCurrency(Currency currency) =>
      _change('PATCH', '/v1/shop', {'currency': currency.code});

  /// Sets where emails about new orders go.
  Future<String?> setShopEmail(String email) =>
      _change('PATCH', '/v1/shop', {'email': email});

  Future<String?> submitProduct({
    required String name,
    required String description,
    required String ingredients,
    required Category category,
    required int price,
    required Currency currency,
    required String unit,
    required ProductArt art,
    required Color color,
    Set<Diet> diets = const {},
  }) =>
      _change('POST', '/v1/shop/products', {
        'name': name,
        'description': description,
        'ingredients': ingredients,
        'category': category.name,
        'priceMinor': price,
        'currency': currency.code,
        'unit': unit,
        'art': art.name,
        'color': colorToHex(color),
        'diets': [for (final d in diets) d.name],
      });

  Future<String?> removeMyProduct(Product product) =>
      _change('DELETE', '/v1/shop/products/${product.id}');

  Future<String?> promote(Product product, bool on) =>
      _change('PATCH', '/v1/shop/products/${product.id}', {'sponsored': on});

  Future<String?> setDelivery(List<DeliveryOption> options) =>
      _change('PUT', '/v1/shop/delivery', {
        'options': [for (final o in options) o.toJson()],
      });

  /// Saves the shop's own keys for a way to get paid, and switches it on.
  Future<String?> setPaymentKeys(
          PaymentMethod method, Map<String, String> keys) =>
      _change('PUT', '/v1/shop/payments/${method.name}', keys);

  Future<String?> switchPayments(PaymentMethod method, bool on) =>
      _change('PATCH', '/v1/shop/payments/${method.name}', {'enabled': on});

  Future<String?> removePaymentKeys(PaymentMethod method) =>
      _change('DELETE', '/v1/shop/payments/${method.name}');

  /// The shop's paid orders, newest first.
  Future<List<Order>> shopOrders() async => _list(
      (await _api.send('GET', '/v1/shop/orders'))['orders'], Order.fromJson);

  Future<String?> moveOrder(Order order, OrderStatus status) =>
      _change('POST', '/v1/shop/orders/${order.id}', {'status': status.name});

  // ---- Advertising ----

  /// Books a banner for [ad]'s shop or website, starting on [startsOn].
  Future<String?> bookAd(AdBanner ad, DateTime startsOn) =>
      _change('POST', '/v1/ads/bookings', {
        'placement': ad.placement.name,
        'advertiser': ad.advertiser,
        'headline': ad.headline,
        'body': ad.body,
        'cta': ad.cta,
        'background': colorToHex(ad.background),
        'art': [
          for (final (kind, color) in ad.art)
            {'kind': kind.name, 'color': colorToHex(color)},
        ],
        'shopId': ad.vendorId,
        'url': ad.website?.toString(),
        'weeks': ad.weeks,
        'startsOn': dayToJson(startsOn),
      });

  Future<String?> cancelAd(AdBanner ad) =>
      _change('DELETE', '/v1/ads/bookings/${ad.id}');

  // ---- Reviewing ----

  Future<String?> loadReviews() async {
    try {
      final json = await _api.send('GET', '/v1/review');
      pendingVendors = _list(json['shops'], Vendor.fromJson);
      pendingProducts = _list(json['products'], Product.fromJson);
      pendingAds = _list(json['ads'], AdBanner.fromJson);
      unpaidVendors = _list(json['unpaidShops'], Vendor.fromJson);
      unpaidAds = _list(json['unpaidAds'], AdBanner.fromJson);
    } on ApiException catch (e) {
      return e.message;
    }
    _changed();
    return null;
  }

  Future<String?> reviewVendor(String id, {required bool approve}) =>
      _review('shops/$id', approve);

  Future<String?> reviewProduct(String id, {required bool approve}) =>
      _review('products/$id', approve);

  Future<String?> reviewAd(String id, {required bool approve}) =>
      _review('ads/$id', approve);

  /// Records money that reached Mezens another way, such as by bank transfer.
  Future<String?> recordPayment(
      {Vendor? vendor,
      Plan? plan,
      AdBanner? ad,
      required String reference}) async {
    final problem = await _change('POST', '/v1/review/payments', {
      if (vendor != null) 'shopId': vendor.id,
      if (plan != null) 'plan': plan.id,
      if (ad != null) 'adId': ad.id,
      'reference': reference,
    });
    return problem ?? await loadReviews();
  }

  Future<Income> income() async =>
      Income.fromJson(await _api.send('GET', '/v1/income'));

  /// Every ad, including ones that have ended or are waiting.
  Future<List<AdBanner>> allAds() async =>
      _list((await _api.send('GET', '/v1/ads'))['ads'], AdBanner.fromJson);

  Future<String?> removeAd(AdBanner ad) =>
      _change('DELETE', '/v1/ads/${ad.id}');

  Future<String?> _review(String item, bool approve) async {
    final problem =
        await _change('POST', '/v1/review/$item', {'approve': approve});
    return await loadReviews() ?? problem;
  }
}
