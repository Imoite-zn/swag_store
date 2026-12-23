import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/models/product.dart';
import 'package:shoe_app/pages/cart_page.dart';

/// Where staff approve shops and products.
///
/// TODO: put this behind a staff sign-in. The app has no accounts yet, so
/// anyone who opens the app can reach it.
class ReviewPage extends StatelessWidget {
  const ReviewPage({super.key});

  @override
  Widget build(BuildContext context) {
    final market = context.watch<Marketplace>();
    final vendors = market.pendingVendors;
    final products = market.pendingProducts;
    final text = Theme.of(context).textTheme;
    final dates = MaterialLocalizations.of(context);

    Widget entry(String title, List<String> facts,
            void Function(bool approve) decide) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text.titleLarge),
                const SizedBox(height: 6),
                for (final f in facts) Text(f),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton(
                        onPressed: () => decide(true),
                        child: const Text('Approve')),
                    OutlinedButton(
                        onPressed: () => decide(false),
                        child: const Text('Turn down')),
                  ],
                ),
              ],
            ),
          ),
        );

    return MarketScaffold(
      slivers: [
        PageSliver.box(
          bottom: 40,
          child: NarrowColumn(children: [
            Text('Review desk', style: text.headlineMedium),
            const SizedBox(height: 8),
            const Text(
                'Check each certificate number with the body that issued it '
                'before approving a shop.',
                style: TextStyle(fontSize: 16)),
            const SizedBox(height: 20),
            if (vendors.isEmpty && products.isEmpty)
              const Text('Nothing is waiting for review.'),
            for (final v in vendors)
              entry(
                v.name,
                [
                  'New shop in ${v.location}',
                  v.email,
                  '${v.certificate.body}, ${v.certificate.number}',
                  'Expires ${dates.formatMediumDate(v.certificate.expires)}',
                ],
                (ok) => market.reviewVendor(v.id, approve: ok),
              ),
            for (final p in products)
              entry(
                p.name,
                [
                  'New product from ${market.vendorById(p.vendorId)!.name}',
                  '${p.category.label}, ${p.unit}, ${money(p.price)}',
                  'Ingredients: ${p.ingredients}',
                ],
                (ok) => market.reviewProduct(p.id, approve: ok),
              ),
          ]),
        ),
      ],
    );
  }
}
