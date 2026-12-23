import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/product_art.dart';
import 'package:shoe_app/components/product_card.dart';
import 'package:shoe_app/components/vendor_card.dart';
import 'package:shoe_app/models/cart.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/models/product.dart';
import 'package:shoe_app/theme/app_theme.dart';

class ProductPage extends StatelessWidget {
  const ProductPage({super.key, required this.product});

  final Product product;

  static void open(BuildContext context, Product product) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => ProductPage(product: product)));

  @override
  Widget build(BuildContext context) {
    final market = context.watch<Marketplace>();
    if (!market.liveProducts.any((p) => p.id == product.id)) {
      return MarketScaffold(slivers: [
        PageSliver.box(
            child: const Text('This product is no longer for sale.')),
      ]);
    }
    final vendor = market.vendorById(product.vendorId)!;
    final inBasket = context.watch<Cart>().quantityOf(product);
    final more = market
        .liveProductsOf(vendor.id)
        .where((p) => p.id != product.id)
        .toList();
    final text = Theme.of(context).textTheme;

    final picture = Container(
      height: isWide(context) ? 440 : 280,
      width: double.infinity,
      decoration: BoxDecoration(
          color: product.category.tint,
          borderRadius: BorderRadius.circular(20)),
      padding: const EdgeInsets.all(32),
      child:
          Center(child: ProductArtView(art: product.art, color: product.color)),
    );
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(product.name, style: text.headlineMedium),
        const SizedBox(height: 4),
        Text(product.unit, style: const TextStyle(fontSize: 16)),
        const SizedBox(height: 14),
        PriceText(product: product, size: 28),
        const SizedBox(height: 18),
        Row(
          children: [
            Flexible(
              child: FilledButton.icon(
                onPressed: () => context.read<Cart>().add(product),
                icon: const Icon(Icons.add),
                label: const Text('Add to basket'),
              ),
            ),
            if (inBasket > 0)
              Padding(
                padding: const EdgeInsets.only(left: 14),
                child: Text('$inBasket in basket'),
              ),
          ],
        ),
        const SizedBox(height: 22),
        Text(product.description,
            style: const TextStyle(fontSize: 16, height: 1.5)),
        const SizedBox(height: 18),
        Text('Ingredients', style: text.titleMedium),
        Text(product.ingredients,
            style: const TextStyle(fontSize: 16, height: 1.5)),
        if (product.diets.isNotEmpty) ...[
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final d in product.diets)
                Tag(d.label, color: AppColors.sprout),
            ],
          ),
        ],
        const SizedBox(height: 22),
        SizedBox(
            height: vendorCardHeight(context),
            child: VendorCard(vendor: vendor)),
      ],
    );

    return MarketScaffold(
      slivers: [
        PageSliver.box(
          child: isWide(context)
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: picture),
                    const SizedBox(width: 40),
                    Expanded(child: details),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [picture, const SizedBox(height: 20), details],
                ),
        ),
        if (more.isNotEmpty) ...[
          PageSliver.box(
              top: 36,
              bottom: 12,
              child: Text('More from ${vendor.name}', style: text.titleLarge)),
          SliverToBoxAdapter(child: ProductRow(products: more)),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 40)),
      ],
    );
  }
}
