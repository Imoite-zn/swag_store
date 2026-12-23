import 'package:flutter/material.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/models/money.dart';
import 'package:shoe_app/models/product.dart';
import 'package:shoe_app/models/vendor.dart';

class CartGroup {
  CartGroup(this.vendor, this.currency);

  final Vendor vendor;
  final Currency currency;
  final Map<Product, int> items = {};

  int get subtotal =>
      items.entries.fold(0, (sum, e) => sum + e.key.price * e.value);
}

/// One basket across many shops. Items that stop being for sale drop out.
class Cart extends ChangeNotifier {
  Cart(this._marketplace) {
    _marketplace.addListener(notifyListeners);
  }

  final Marketplace _marketplace;
  final Map<String, int> _quantities = {};

  /// Typed at checkout, and kept so that a second shop doesn't ask again.
  ({String name, String phone, String email, String address}) contact =
      (name: '', phone: '', email: '', address: '');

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

  /// What will be paid for together: one shop's products in one currency.
  List<CartGroup> get groups {
    final found = <(String, Currency), CartGroup>{};
    for (final p in _products) {
      found.putIfAbsent(
              (p.vendorId, p.currency),
              () => CartGroup(
                  _marketplace.vendorById(p.vendorId)!, p.currency)).items[p] =
          quantityOf(p);
    }
    return found.values.toList();
  }

  CartGroup? group(String vendorId, Currency currency) => groups
      .where((g) => g.vendor.id == vendorId && g.currency == currency)
      .firstOrNull;

  /// Empties one shop's part of the basket once it is paid for.
  void clear(String vendorId, Currency currency) {
    for (final p in group(vendorId, currency)?.items.keys ?? <Product>[]) {
      _quantities.remove(p.id);
    }
    notifyListeners();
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
