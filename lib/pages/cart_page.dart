import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/product_art.dart';
import 'package:shoe_app/components/product_card.dart';
import 'package:shoe_app/models/cart.dart';
import 'package:shoe_app/models/product.dart';
import 'package:shoe_app/theme/app_theme.dart';

class CartPage extends StatelessWidget {
  const CartPage({super.key});

  @override
  Widget build(BuildContext context) {
    final cart = context.watch<Cart>();
    final groups = cart.byVendor;
    final text = Theme.of(context).textTheme;
    if (groups.isEmpty) {
      return MarketScaffold(route: '/cart', slivers: [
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
        for (final MapEntry(key: vendor, value: products) in groups.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('From ${vendor.name}', style: text.titleMedium),
                  for (final p in products) _CartLine(product: p),
                ],
              ),
            ),
          ),
      ],
    );
    Widget row(String label, String value, {bool strong = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: DefaultTextStyle.merge(
            style: TextStyle(
                fontSize: strong ? 20 : 15,
                fontWeight: strong ? FontWeight.w800 : FontWeight.w400),
            child: Row(children: [Expanded(child: Text(label)), Text(value)]),
          ),
        );
    final summary = Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Summary', style: text.titleLarge),
          const SizedBox(height: 10),
          row('Items', '${cart.itemCount}'),
          row('Shops', '${groups.length}'),
          for (final MapEntry(key: c, value: v) in cart.savings.entries)
            row('You save', c.format(v)),
          if (cart.deliveryArea.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Deliver to ${cart.deliveryArea}. ${cart.deliveryWindow}.'),
          ],
          const Divider(height: 24),
          for (final MapEntry(key: c, value: v) in cart.subtotals.entries)
            row('Subtotal', c.format(v), strong: true),
          if (cart.subtotals.length > 1)
            const Text('Your shops charge in different currencies.'),
          const SizedBox(height: 10),
          const Text('Checkout is not available yet.',
              style: TextStyle(color: AppColors.muted)),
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
        child: Padding(padding: const EdgeInsets.all(18), child: child),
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
