import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/order_card.dart';
import 'package:shoe_app/components/product_art.dart';
import 'package:shoe_app/components/product_card.dart';
import 'package:shoe_app/models/cart.dart';
import 'package:shoe_app/models/product.dart';
import 'package:shoe_app/pages/checkout_page.dart';
import 'package:shoe_app/theme/app_theme.dart';

class CartPage extends StatelessWidget {
  const CartPage({super.key});

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<Cart>();
    final groups = cart.groups;
    final text = Theme.of(context).textTheme;
    if (groups.isEmpty) {
      return MarketScaffold(route: '/cart', view: 'empty', slivers: [
        PageSliver.box(
          child: NarrowColumn(children: [
            Text('Your basket is empty', style: text.headlineMedium),
            const SizedBox(height: 8),
            const Text(
                'You can fill one basket from as many shops as you like.',
                style: TextStyle(fontSize: 16)),
            const SizedBox(height: 18),
            FilledButton(
                onPressed: () => goTo(context, '/store'),
                child: const Text('Browse products')),
          ]),
        ),
      ]);
    }

    final lines = Column(
      children: [
        for (final group in groups)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('From ${group.vendor.name}', style: text.titleMedium),
                  for (final p in group.items.keys) _CartLine(product: p),
                  const SizedBox(height: 18),
                  if (group.vendor.takesOrders(group.currency))
                    Wrap(
                      spacing: 14,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilledButton(
                          onPressed: () => CheckoutPage.open(
                              context, group.vendor.id, group.currency),
                          child: Text('Check out '
                              '${group.currency.format(group.subtotal)}'),
                        ),
                        const Text('Delivery is added next.'),
                      ],
                    )
                  else
                    const Text('This shop doesn’t take online orders yet.',
                        style: TextStyle(color: AppColors.muted)),
                ],
              ),
            ),
          ),
      ],
    );
    final summary = Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Summary', style: text.titleLarge),
          const SizedBox(height: 10),
          AmountRow('Items', '${cart.itemCount}'),
          AmountRow(
              'Shops', '${groups.map((g) => g.vendor.id).toSet().length}'),
          for (final MapEntry(key: c, value: v) in cart.savings.entries)
            AmountRow('You save', c.format(v)),
          const Divider(height: 24),
          for (final MapEntry(key: c, value: v) in cart.subtotals.entries)
            AmountRow('Subtotal', c.format(v), strong: true),
          if (cart.subtotals.length > 1)
            const Text('Your shops charge in different currencies.'),
          if (groups.length > 1) ...[
            const SizedBox(height: 10),
            const Text('Each shop delivers and is paid separately, so check '
                'out with them one at a time.'),
          ],
        ],
      ),
    );
    return MarketScaffold(
      route: '/cart',
      slivers: [
        PageSliver.box(
            bottom: 16, child: Text('Basket', style: text.headlineMedium)),
        PageSliver.box(
          top: 0,
          bottom: 40,
          child: isWide(context)
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 2, child: lines),
                    const SizedBox(width: 20),
                    Expanded(child: summary),
                  ],
                )
              : Column(children: [lines, summary]),
        ),
      ],
    );
  }
}

/// White rounded surface that groups related rows.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(18),
            child: child),
      );
}

class _CartLine extends StatelessWidget {
  const _CartLine({required this.product});

  final Product product;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Row(
          children: [
            Container(
              width: 60,
              height: 60,
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                  color: product.category.tint,
                  borderRadius: BorderRadius.circular(12)),
              child: ProductArtView(art: product.art, color: product.color),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(product.name,
                      style: Theme.of(context).textTheme.titleMedium),
                  Text(product.unit),
                  PriceText(product: product, size: 16),
                ],
              ),
            ),
            QuantityButton(product: product),
          ],
        ),
      );
}
