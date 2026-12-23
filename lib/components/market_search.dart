import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/product_art.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/models/product.dart';
import 'package:shoe_app/pages/browse_page.dart';
import 'package:shoe_app/pages/product_page.dart';
import 'package:shoe_app/pages/vendor_page.dart';

/// Live search across products and shops.
class MarketSearch extends SearchDelegate<void> {
  MarketSearch() : super(searchFieldLabel: 'Search products and shops');

  @override
  List<Widget>? buildActions(BuildContext context) => [
        if (query.isNotEmpty)
          IconButton(
            tooltip: 'Clear search',
            icon: const Icon(Icons.clear),
            onPressed: () => query = '',
          ),
      ];

  @override
  Widget? buildLeading(BuildContext context) =>
      BackButton(onPressed: () => close(context, null));

  @override
  Widget buildResults(BuildContext context) => buildSuggestions(context);

  @override
  Widget buildSuggestions(BuildContext context) {
    final market = context.watch<Marketplace>();
    if (query.trim().isEmpty) {
      return ListView(
        children: [
          const ListTile(title: Text('Browse a category')),
          for (final c in Category.values)
            ListTile(
              leading: Icon(c.icon),
              title: Text(c.label),
              onTap: () => BrowsePage.open(context, category: c),
            ),
        ],
      );
    }
    final vendors = market.searchVendors(query);
    final products = market.searchProducts(query);
    if (vendors.isEmpty && products.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Nothing matches “${query.trim()}”. Try a shorter word.',
              textAlign: TextAlign.center),
        ),
      );
    }
    return ListView(
      children: [
        for (final v in vendors)
          ListTile(
            leading: const Icon(Icons.storefront_outlined),
            title: Text(v.name),
            subtitle: const Text('Shop'),
            onTap: () => VendorPage.open(context, v.id),
          ),
        for (final p in products)
          ListTile(
            leading: SizedBox(
                width: 40, child: ProductArtView(art: p.art, color: p.color)),
            title: Text(p.name),
            subtitle: Text(market.vendorById(p.vendorId)!.name),
            trailing: Text(money(p.price),
                style: Theme.of(context).textTheme.titleMedium),
            onTap: () => ProductPage.open(context, p),
          ),
      ],
    );
  }
}
