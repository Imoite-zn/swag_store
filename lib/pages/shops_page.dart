import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/vendor_card.dart';
import 'package:shoe_app/models/marketplace.dart';

class ShopsPage extends StatelessWidget {
  const ShopsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final vendors = context.watch<Marketplace>().liveVendors;
    return MarketScaffold(
      route: '/shops',
      slivers: [
        PageSliver.box(
          bottom: 16,
          child:
              Text('Shops', style: Theme.of(context).textTheme.headlineMedium),
        ),
        PageSliver(
          top: 0,
          bottom: 40,
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 420,
              mainAxisExtent: vendorCardHeight(context),
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
            ),
            itemCount: vendors.length,
            itemBuilder: (_, i) => VendorCard(vendor: vendors[i]),
          ),
        ),
      ],
    );
  }
}
