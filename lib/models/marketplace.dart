import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shoe_app/models/ad_banner.dart';
import 'package:shoe_app/models/money.dart';
import 'package:shoe_app/models/product.dart';
import 'package:shoe_app/models/vendor.dart';
import 'package:shoe_app/services/market_api.dart';

class Account {
  const Account({required this.email, required this.isStaff});

  final String email;
  final bool isStaff;
}

/// The app's view of the backend: what's for sale, who is signed in, and their
/// shop. The backend decides what is allowed; methods that change something
/// return the problem to show, or null when it worked.
class Marketplace extends ChangeNotifier {
  Marketplace({MarketApi? api}) : _api = api ?? MarketApi();

  static const _tokenKey = 'session';

  final MarketApi _api;
  bool _disposed = false;

  /// True once the catalogue has loaded at least once.
  bool loaded = false;

  /// Why the catalogue could not load, while [loaded] is false.
  String? loadProblem;

  List<Vendor> liveVendors = const [];
  List<Product> liveProducts = const [];
  List<AdBanner> _ads = const [];

  Account? account;
  Vendor? myVendor;
  List<Product> myProducts = const [];

  /// Null until staff open the review desk.
  List<Vendor>? pendingVendors;
  List<Product> pendingProducts = const [];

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
    _ads = _list(json['ads'], AdBanner.fromJson);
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
        email: json['email'] as String, isStaff: json['isStaff'] as bool);
    final shop = json['shop'] as Map<String, dynamic>?;
    myVendor = shop == null ? null : Vendor.fromJson(shop);
    myProducts = _list(json['products'], Product.fromJson);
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

  // ---- Accounts ----

  Future<String?> signIn(String email, String password) =>
      _startSession('/v1/auth/login', email, password);

  Future<String?> createAccount(String email, String password) =>
      _startSession('/v1/auth/register', email, password);

  Future<String?> _startSession(
      String path, String email, String password) async {
    try {
      final json =
          await _api.send('POST', path, {'email': email, 'password': password});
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
    pendingVendors = null;
    pendingProducts = const [];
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

  // ---- Reviewing ----

  Future<String?> loadReviews() async {
    try {
      final json = await _api.send('GET', '/v1/review');
      pendingVendors = _list(json['shops'], Vendor.fromJson);
      pendingProducts = _list(json['products'], Product.fromJson);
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

  Future<String?> _review(String item, bool approve) async {
    final problem =
        await _change('POST', '/v1/review/$item', {'approve': approve});
    return await loadReviews() ?? problem;
  }
}
