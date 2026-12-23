import 'package:flutter/material.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/models/money.dart';
import 'package:shoe_app/models/product.dart';
import 'package:shoe_app/models/vendor.dart';

/// One basket across many shops. Items that stop being for sale drop out.
class Cart extends ChangeNotifier {
  Cart(this._marketplace) {
    _marketplace.addListener(notifyListeners);
  }

  static const deliveryWindows = [
    'Today, 4 to 6 pm',
    'Tomorrow, 8 to 10 am',
    'Tomorrow, 4 to 6 pm',
  ];

  final Marketplace _marketplace;
  final Map<String, int> _quantities = {};

  String deliveryArea = '';
  String deliveryWindow = deliveryWindows[1];

  void setDelivery({required String area, required String window}) {
    deliveryArea = area.trim();
    deliveryWindow = window;
    notifyListeners();
  }

  int quantityOf(Product product) => _quantities[product.id] ?? 0;

  void add(Product product) => setQuantity(product, quantityOf(product) + 1);

  void setQuantity(Product product, int quantity) {
    if (quantity <= 0) {
      _quantities.remove(product.id);
    } else {
      _quantities[product.id] = quantity;
    }
    notifyListeners();
  }

  List<Product> get _products => _marketplace.liveProducts
      .where((p) => _quantities.containsKey(p.id))
      .toList();

  Map<Vendor, List<Product>> get byVendor {
    final groups = <Vendor, List<Product>>{};
    for (final p in _products) {
      groups.putIfAbsent(_marketplace.vendorById(p.vendorId)!, () => []).add(p);
    }
    return groups;
  }

  int get itemCount => _products.fold(0, (sum, p) => sum + quantityOf(p));

  /// Totals per currency. Shops can price in different currencies, and amounts
  /// in different currencies can't be added together.
  Map<Currency, int> get subtotals => _totals((p) => p.price);

  Map<Currency, int> get savings =>
      _totals((p) => p.onDeal ? p.oldPrice! - p.price : 0);

  Map<Currency, int> _totals(int Function(Product) each) {
    final totals = <Currency, int>{};
    for (final p in _products) {
      final amount = each(p) * quantityOf(p);
      if (amount > 0) {
        totals.update(p.currency, (t) => t + amount, ifAbsent: () => amount);
      }
    }
    return totals;
  }

  @override
  void dispose() {
    _marketplace.removeListener(notifyListeners);
    super.dispose();
  }
}
