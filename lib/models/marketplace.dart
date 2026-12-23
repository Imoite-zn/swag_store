import 'package:flutter/material.dart';
import 'package:shoe_app/data/demo_data.dart';
import 'package:shoe_app/models/ad_banner.dart';
import 'package:shoe_app/models/product.dart';
import 'package:shoe_app/models/vendor.dart';
import 'package:shoe_app/services/organic_policy.dart';

/// Shops, listings and ads. Held in memory: replace the seed data and the
/// mutating methods with backend calls to go live.
class Marketplace extends ChangeNotifier {
  Marketplace({
    List<Vendor>? vendors,
    List<Product>? products,
    List<AdBanner>? ads,
    DateTime Function()? clock,
  })  : _clock = clock ?? DateTime.now,
        _vendors = vendors ?? demoVendors((clock ?? DateTime.now)()),
        _products = products ?? demoProducts(),
        _ads = ads ?? demoAds();

  final DateTime Function() _clock;
  final List<Vendor> _vendors;
  final List<Product> _products;
  final List<AdBanner> _ads;
  int _nextId = 1;

  String? _myVendorId;

  /// The shop opened from this device, whatever its review status.
  Vendor? get myVendor => vendorById(_myVendorId);

  Vendor? vendorById(String? id) =>
      _vendors.where((v) => v.id == id).firstOrNull;

  // ---- What shoppers see ----

  List<Vendor> get liveVendors {
    final now = _clock();
    return _vendors.where((v) => v.canTradeOn(now)).toList();
  }

  List<Product> get liveProducts {
    final trading = {for (final v in liveVendors) v.id};
    return _products
        .where((p) =>
            p.status == ReviewStatus.approved && trading.contains(p.vendorId))
        .toList();
  }

  List<Product> liveProductsOf(String vendorId) =>
      liveProducts.where((p) => p.vendorId == vendorId).toList();

  /// Ads running now. An ad never outlives the shop it points to.
  List<AdBanner> adsFor(AdPlacement placement) {
    final now = _clock();
    return _ads
        .where((a) =>
            a.placement == placement &&
            a.isRunning(now) &&
            (a.vendorId == null ||
                (vendorById(a.vendorId)?.canTradeOn(now) ?? false)))
        .toList();
  }

  List<Product> searchProducts(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return liveProducts
        .where((p) =>
            p.name.toLowerCase().contains(q) ||
            p.category.label.toLowerCase().contains(q) ||
            p.diets.any((d) => d.label.toLowerCase().contains(q)) ||
            vendorById(p.vendorId)!.name.toLowerCase().contains(q))
        .toList();
  }

  List<Vendor> searchVendors(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return liveVendors.where((v) => v.name.toLowerCase().contains(q)).toList();
  }

  // ---- What vendors do ----

  /// Applies to open a shop. Returns the problem, or null once submitted.
  String? openShop({
    required String name,
    required String tagline,
    required String location,
    required String email,
    required OrganicCertificate certificate,
  }) {
    final previous = myVendor;
    if (previous != null && previous.status != ReviewStatus.rejected) {
      return 'You already have a shop.';
    }
    if (name.trim().isEmpty) return 'Enter a shop name.';
    if (_vendors.any((v) =>
        v.id != previous?.id &&
        v.name.toLowerCase() == name.trim().toLowerCase())) {
      return 'Another shop already uses this name.';
    }
    final problem = OrganicPolicy.certificateProblem(certificate, _clock());
    if (problem != null) return problem;

    final vendor = Vendor(
      id: previous?.id ?? 'shop-${_nextId++}',
      name: name.trim(),
      tagline: tagline.trim(),
      location: location.trim(),
      email: email.trim(),
      certificate: certificate,
      color: const Color(0xFF0B5D3B),
    );
    _vendors.removeWhere((v) => v.id == vendor.id);
    _vendors.add(vendor);
    _myVendorId = vendor.id;
    notifyListeners();
    return null;
  }

  List<Product> productsOf(String vendorId) =>
      _products.where((p) => p.vendorId == vendorId).toList();

  /// Submits a listing for my shop. Returns the problem, or null once
  /// submitted.
  String? submitProduct({
    required String name,
    required String description,
    required String ingredients,
    required Category category,
    required double price,
    required String unit,
    required ProductArt art,
    required Color color,
    Set<Diet> diets = const {},
  }) {
    final vendor = myVendor;
    if (vendor == null || !vendor.canTradeOn(_clock())) {
      return 'Your shop must be approved before you can list products.';
    }
    final product = Product(
      id: 'product-${_nextId++}',
      vendorId: vendor.id,
      name: name.trim(),
      description: description.trim(),
      ingredients: ingredients.trim(),
      category: category,
      price: price,
      unit: unit.trim(),
      art: art,
      color: color,
      diets: diets,
    );
    final problem = OrganicPolicy.productProblem(product);
    if (problem != null) return problem;
    _products.add(product);
    notifyListeners();
    return null;
  }

  void removeMyProduct(Product product) {
    if (product.vendorId != _myVendorId) return;
    _products.removeWhere((p) => p.id == product.id);
    notifyListeners();
  }

  // ---- What reviewers do ----

  List<Vendor> get pendingVendors =>
      _vendors.where((v) => v.status == ReviewStatus.pending).toList();

  List<Product> get pendingProducts =>
      _products.where((p) => p.status == ReviewStatus.pending).toList();

  void reviewVendor(String id, {required bool approve}) {
    final i = _vendors.indexWhere((v) => v.id == id);
    if (i < 0) return;
    _vendors[i] = _vendors[i]
        .withStatus(approve ? ReviewStatus.approved : ReviewStatus.rejected);
    notifyListeners();
  }

  void reviewProduct(String id, {required bool approve}) {
    final i = _products.indexWhere((p) => p.id == id);
    if (i < 0) return;
    _products[i] = _products[i]
        .withStatus(approve ? ReviewStatus.approved : ReviewStatus.rejected);
    notifyListeners();
  }
}
