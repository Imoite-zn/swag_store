import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/motion.dart';
import 'package:shoe_app/components/product_art.dart';
import 'package:shoe_app/models/cart.dart';
import 'package:shoe_app/models/product.dart';
import 'package:shoe_app/pages/product_page.dart';
import 'package:shoe_app/theme/app_theme.dart';

const productCardWidth = 206.0;

/// Tall enough for the card's text at the reader's chosen text size. The price
/// row is at least as tall as its 40 px button.
double productCardHeight(BuildContext context) {
  final scaler = MediaQuery.textScalerOf(context);
  final priceRow = math.max(40.0, scaler.scale(38));
  return 168 + scaler.scale(84) + priceRow;
}

class ProductCard extends StatelessWidget {
  const ProductCard({super.key, required this.product});

  final Product product;

  @override
  Widget build(BuildContext context) {
    const small = TextStyle(fontSize: 13, color: AppColors.muted);
    return Material(
      color: Colors.white,
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: () => ProductPage.open(context, product),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 140,
              width: double.infinity,
              child: ColoredBox(
                color: product.category.tint,
                child: Stack(
                  children: [
                    Center(
                      child: SizedBox(
                        width: 108,
                        child: ProductArtView(
                            art: product.art, color: product.color),
                      ),
                    ),
                    Positioned(
                      left: 10,
                      top: 10,
                      child: Row(
                        spacing: 6,
                        children: [
                          if (product.onDeal)
                            Tag('-${product.discountPercent}%',
                                color: AppColors.citrus,
                                textColor: Colors.white),
                          if (product.sponsored) const Tag('Sponsored'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(product.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text(product.unit,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: small),
                    Text(product.vendorName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: small),
                    const Spacer(),
                    Row(
                      children: [
                        Expanded(
                            child: PriceText(product: product, stacked: true)),
                        QuantityButton(product: product),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PriceText extends StatelessWidget {
  const PriceText(
      {super.key, required this.product, this.size = 18, this.stacked = false});

  final Product product;
  final double size;

  /// Puts the old price underneath and shrinks to fit, for tight spaces.
  final bool stacked;

  @override
  Widget build(BuildContext context) {
    final currency = product.currency;
    final price = Text(
      currency.format(product.price),
      style: TextStyle(
        fontSize: size,
        height: 1.2,
        fontWeight: FontWeight.w800,
        color: product.onDeal ? AppColors.citrus : AppColors.ink,
      ),
    );
    final old = product.onDeal
        ? Text(
            currency.amount(product.oldPrice!),
            semanticsLabel: 'was ${currency.format(product.oldPrice!)}',
            style: TextStyle(
              fontSize: size * 0.72,
              height: 1.2,
              color: AppColors.muted,
              decoration: TextDecoration.lineThrough,
            ),
          )
        : null;
    if (stacked) {
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [price, if (old != null) old],
        ),
      );
    }
    return Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [price, if (old != null) old],
    );
  }
}

/// A plus button that turns into a stepper once the item is in the basket.
class QuantityButton extends StatelessWidget {
  const QuantityButton({super.key, required this.product});

  final Product product;

  @override
  Widget build(BuildContext context) {
    final quantity = context.select<Cart, int>((c) => c.quantityOf(product));
    final cart = context.read<Cart>();
    final add = IconButton.filled(
      tooltip: 'Add ${product.name} to basket',
      constraints: const BoxConstraints.tightFor(width: 40, height: 40),
      padding: EdgeInsets.zero,
      iconSize: 20,
      onPressed: () => cart.add(product),
      icon: const Icon(Icons.add),
    );
    if (quantity == 0) return add;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Remove one ${product.name}',
          constraints: const BoxConstraints.tightFor(width: 32, height: 40),
          padding: EdgeInsets.zero,
          iconSize: 20,
          onPressed: () => cart.setQuantity(product, quantity - 1),
          icon: const Icon(Icons.remove),
        ),
        Text('$quantity',
            semanticsLabel: '$quantity in basket',
            style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(width: 6),
        add,
      ],
    );
  }
}

class Tag extends StatelessWidget {
  const Tag(this.text,
      {super.key, this.color = Colors.white, this.textColor = AppColors.ink});

  final String text;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration:
            BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)),
        child: Text(text,
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w600, color: textColor)),
      );
}

/// Lazily built grid used wherever a list of products fills the page.
class ProductSliverGrid extends StatelessWidget {
  const ProductSliverGrid({super.key, required this.products, this.filter});

  final List<Product> products;

  /// How the products were chosen. They fade when this changes.
  final Object? filter;

  @override
  Widget build(BuildContext context) => FadeOnChange.sliver(
      when: filter,
      child: SliverGrid.builder(
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 240,
          mainAxisExtent: productCardHeight(context),
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
        ),
        itemCount: products.length,
        itemBuilder: (context, i) => ProductCard(product: products[i]),
      ));
}

class ProductRow extends StatelessWidget {
  const ProductRow({super.key, required this.products});

  final List<Product> products;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: productCardHeight(context),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: gutter(context)),
          itemCount: products.length,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (context, i) => SizedBox(
              width: productCardWidth,
              child: ProductCard(product: products[i])),
        ),
      );
}
