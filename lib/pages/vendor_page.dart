import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/product_card.dart';
import 'package:shoe_app/components/vendor_card.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/theme/app_theme.dart';

/// A vendor's public storefront.
class VendorPage extends StatelessWidget {
  const VendorPage({super.key, required this.vendorId});

  final String vendorId;

  static void open(BuildContext context, String vendorId) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => VendorPage(vendorId: vendorId)));

  @override
  Widget build(BuildContext context) {
    final market = context.watch<Marketplace>();
    final vendor =
        market.liveVendors.where((v) => v.id == vendorId).firstOrNull;
    if (vendor == null) {
      return MarketScaffold(slivers: [
        PageSliver.box(child: const Text('This shop is not open right now.')),
      ]);
    }
    final products = market.liveProductsOf(vendorId);
    final c = vendor.certificate;
    return MarketScaffold(
      slivers: [
        SliverToBoxAdapter(
          child: Container(
            color: Colors.white,
            padding:
                EdgeInsets.symmetric(vertical: 28, horizontal: gutter(context)),
            child: Row(
              children: [
                VendorAvatar(vendor: vendor, radius: 40),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(vendor.name,
                          style: Theme.of(context).textTheme.headlineMedium),
                      Text(vendor.tagline,
                          style: const TextStyle(fontSize: 16)),
                      const SizedBox(height: 4),
                      Text(vendor.location),
                      const SizedBox(height: 8),
                      CertificateLine(vendor: vendor),
                      Text('Certificate ${c.number}, valid until '
                          '${MaterialLocalizations.of(context).formatMediumDate(c.expires)}'),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (products.isEmpty)
          PageSliver.box(child: const Text('No products listed yet.')),
        PageSliver(bottom: 40, sliver: ProductSliverGrid(products: products)),
      ],
    );
  }
}
