import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/product_card.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/models/product.dart';

enum _Sort {
  featured('Featured'),
  priceLow('Price: low to high'),
  priceHigh('Price: high to low'),
  discount('Biggest discount');

  const _Sort(this.label);
  final String label;
}

/// Prices in different currencies can't be compared, so each currency is sorted
/// on its own, Kenyan shillings first.
int _byPrice(Product a, Product b, {bool down = false}) {
  if (a.currency != b.currency) {
    return a.currency.index.compareTo(b.currency.index);
  }
  return down ? b.price.compareTo(a.price) : a.price.compareTo(b.price);
}

class BrowsePage extends StatefulWidget {
  const BrowsePage({super.key, this.category, this.dealsOnly = false});

  final Category? category;
  final bool dealsOnly;

  static void open(BuildContext context,
          {Category? category, bool dealsOnly = false}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) =>
              BrowsePage(category: category, dealsOnly: dealsOnly)));

  @override
  State<BrowsePage> createState() => _BrowsePageState();
}

class _BrowsePageState extends State<BrowsePage> {
  late Category? _category = widget.category;
  late bool _dealsOnly = widget.dealsOnly;
  final Set<Diet> _diets = {};
  _Sort _sort = _Sort.featured;

  @override
  Widget build(BuildContext context) {
    final products = context
        .watch<Marketplace>()
        .liveProducts
        .where((p) =>
            (_category == null || p.category == _category) &&
            (!_dealsOnly || p.onDeal) &&
            p.diets.containsAll(_diets))
        .toList();
    switch (_sort) {
      case _Sort.featured:
        break;
      case _Sort.priceLow:
        products.sort(_byPrice);
      case _Sort.priceHigh:
        products.sort((a, b) => _byPrice(a, b, down: true));
      case _Sort.discount:
        products.sort((a, b) => b.discountPercent.compareTo(a.discountPercent));
    }

    return MarketScaffold(
      route: '/store',
      slivers: [
        PageSliver.box(
          bottom: 16,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  _category?.label ??
                      (_dealsOnly ? 'Deals' : 'Everything organic'),
                  style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in Category.values)
                    ChoiceChip(
                      label: Text(c.label),
                      selected: _category == c,
                      onSelected: (on) =>
                          setState(() => _category = on ? c : null),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilterChip(
                    label: const Text('On offer'),
                    selected: _dealsOnly,
                    onSelected: (on) => setState(() => _dealsOnly = on),
                  ),
                  for (final d in Diet.values)
                    FilterChip(
                      label: Text(d.label),
                      selected: _diets.contains(d),
                      onSelected: (on) =>
                          setState(() => on ? _diets.add(d) : _diets.remove(d)),
                    ),
                  DropdownButton<_Sort>(
                    value: _sort,
                    underline: const SizedBox.shrink(),
                    items: [
                      for (final s in _Sort.values)
                        DropdownMenuItem(value: s, child: Text(s.label)),
                    ],
                    onChanged: (s) => setState(() => _sort = s!),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(products.length == 1
                  ? '1 product'
                  : '${products.length} products'),
            ],
          ),
        ),
        if (products.isEmpty)
          PageSliver.box(
              top: 8,
              child: const Text(
                  'No products match these filters. Remove one to see more.')),
        PageSliver(
            top: 0,
            bottom: 40,
            sliver: ProductSliverGrid(products: products, filter: (
              _category,
              _dealsOnly,
              _sort,
              _diets.map((d) => d.name).join(',')
            ))),
      ],
    );
  }
}
