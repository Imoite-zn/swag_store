import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/ad_slots.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/product_card.dart';
import 'package:shoe_app/components/vendor_card.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/models/product.dart';
import 'package:shoe_app/pages/browse_page.dart';
import 'package:shoe_app/theme/app_theme.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Diet? _diet;

  @override
  Widget build(BuildContext context) {
    final market = context.watch<Marketplace>();
    final products = market.liveProducts;
    final deals = products.where((p) => p.onDeal).toList()
      ..sort((a, b) => b.discountPercent.compareTo(a.discountPercent));
    final sponsored = products.where((p) => p.sponsored).toList();
    final picks = products
        .where((p) => _diet == null || p.diets.contains(_diet))
        .toList();
    final text = Theme.of(context).textTheme;

    return MarketScaffold(
      route: '/',
      slivers: [
        PageSliver.box(top: 16, child: const HeroAds()),
        const SliverToBoxAdapter(child: _CategoryTiles()),
        if (deals.isNotEmpty) ...[
          PageSliver.box(
            top: 32,
            bottom: 12,
            child: SectionHeader(
              title: 'Today’s deals',
              trailing: const DealCountdown(),
              onSeeAll: () => BrowsePage.open(context, dealsOnly: true),
            ),
          ),
          SliverToBoxAdapter(child: ProductRow(products: deals)),
        ],
        PageSliver.box(top: 32, child: const InlineAd()),
        PageSliver.box(
          top: 32,
          bottom: 12,
          child: SectionHeader(
            title: 'Shops, each one certified',
            onSeeAll: () => goTo(context, '/shops'),
          ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: vendorCardHeight(context),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: gutter(context)),
              itemCount: market.liveVendors.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (_, i) => SizedBox(
                  width: 290, child: VendorCard(vendor: market.liveVendors[i])),
            ),
          ),
        ),
        if (sponsored.isNotEmpty) ...[
          PageSliver.box(
            top: 32,
            bottom: 12,
            child: const SectionHeader(title: 'Sponsored products'),
          ),
          SliverToBoxAdapter(child: ProductRow(products: sponsored)),
        ],
        PageSliver.box(
          top: 32,
          bottom: 16,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Find what suits you', style: text.titleLarge),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final d in Diet.values)
                    FilterChip(
                      label: Text(d.label),
                      selected: _diet == d,
                      onSelected: (on) => setState(() => _diet = on ? d : null),
                    ),
                ],
              ),
            ],
          ),
        ),
        PageSliver(
            top: 0, sliver: ProductSliverGrid(products: picks, filter: _diet)),
        PageSliver.box(top: 40, bottom: 40, child: const _SellBanner()),
      ],
    );
  }
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(
      {super.key, required this.title, this.trailing, this.onSeeAll});

  final String title;
  final Widget? trailing;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleLarge),
                if (trailing != null) trailing!,
              ],
            ),
          ),
          if (onSeeAll != null)
            TextButton(onPressed: onSeeAll, child: const Text('See all')),
        ],
      );
}

/// Counts down to midnight, when the day's deals end.
class DealCountdown extends StatefulWidget {
  const DealCountdown({super.key});

  @override
  State<DealCountdown> createState() => _DealCountdownState();
}

class _DealCountdownState extends State<DealCountdown> {
  late final Timer _timer =
      Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final left = DateTime(now.year, now.month, now.day + 1).difference(now);
    String two(int n) => n.toString().padLeft(2, '0');
    return Tag(
      'Ends in ${two(left.inHours)}:${two(left.inMinutes % 60)}:${two(left.inSeconds % 60)}',
      color: AppColors.citrus,
      textColor: Colors.white,
    );
  }
}

class _CategoryTiles extends StatelessWidget {
  const _CategoryTiles();

  @override
  Widget build(BuildContext context) {
    Widget tile(Category c) => Semantics(
          button: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => BrowsePage.open(context, category: c),
            child: Column(
              children: [
                CircleAvatar(
                  radius: 36,
                  backgroundColor: c.tint,
                  child: Icon(c.icon, size: 32, color: AppColors.leafDark),
                ),
                const SizedBox(height: 8),
                Text(c.label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        );
    final side = gutter(context);
    if (isWide(context)) {
      return Padding(
        padding: EdgeInsets.fromLTRB(side, 20, side, 0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [for (final c in Category.values) Expanded(child: tile(c))],
        ),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.fromLTRB(side, 20, side, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final c in Category.values) SizedBox(width: 92, child: tile(c)),
        ],
      ),
    );
  }
}

class _SellBanner extends StatelessWidget {
  const _SellBanner();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
            color: AppColors.sprout, borderRadius: BorderRadius.circular(20)),
        child: Wrap(
          spacing: 24,
          runSpacing: 16,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Grow or make something organic? Sell it here.',
                      style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 6),
                  const Text(
                      'Open a shop with your organic certificate. We check it, '
                      'then you can list products.',
                      style: TextStyle(fontSize: 16)),
                ],
              ),
            ),
            FilledButton(
                onPressed: () => goTo(context, '/sell'),
                child: const Text('Open a shop')),
          ],
        ),
      );
}
