import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/async_button.dart';
import 'package:shoe_app/components/loader.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/order_card.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/models/money.dart';
import 'package:shoe_app/pages/advertise_page.dart';
import 'package:shoe_app/pages/cart_page.dart';

/// What the marketplace earns, and every ad it runs. For staff.
class IncomePage extends StatelessWidget {
  const IncomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final market = context.watch<Marketplace>();
    final text = Theme.of(context).textTheme;
    if (!(market.account?.isStaff ?? false)) {
      return MarketScaffold(slivers: [
        PageSliver.box(child: const Text('Only staff can see this page.')),
      ]);
    }
    final day = MaterialLocalizations.of(context).formatShortDate;
    final money = Currency.kes.format;
    return MarketScaffold(
      slivers: [
        PageSliver.box(
          bottom: 40,
          child: NarrowColumn(children: [
            Text('Income and ads', style: text.headlineMedium),
            const SizedBox(height: 18),
            Loader(
              load: market.income,
              builder: (context, income, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Panel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Last 365 days', style: text.titleLarge),
                        const SizedBox(height: 10),
                        AmountRow('Stall plans', money(income.stalls)),
                        AmountRow('Ads', money(income.ads)),
                        const Divider(height: 20),
                        AmountRow('Total', money(income.stalls + income.ads),
                            strong: true),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text('Latest payments', style: text.titleLarge),
                  const SizedBox(height: 10),
                  if (income.payments.isEmpty) const Text('None yet.'),
                  for (final p in income.payments)
                    AmountRow(
                        '${p.subject}. ${day(p.paidAt!)}, '
                        '${p.method?.label ?? 'recorded by staff'}'
                        '${p.receipt.isEmpty ? '' : ', ${p.receipt}'}',
                        money(p.amount)),
                ],
              ),
            ),
            const SizedBox(height: 28),
            Text('Banners', style: text.titleLarge),
            const SizedBox(height: 10),
            Loader(
              load: market.allAds,
              builder: (context, ads, reload) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (ads.isEmpty) const Text('None yet.'),
                  for (final ad in ads)
                    Padding(
                      key: ValueKey(ad.id),
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Panel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(ad.headline, style: text.titleMedium),
                            Text('${ad.advertiser}, ${ad.placement.label}'),
                            if (ad.website != null) Text('${ad.website}'),
                            Text(adState(context, ad)),
                            const SizedBox(height: 10),
                            AsyncButton(
                              onPressed: () async {
                                final messenger = ScaffoldMessenger.of(context);
                                final sure = await showDialog<bool>(
                                  context: context,
                                  builder: (context) => AlertDialog(
                                    title: Text('Take down ${ad.headline}?'),
                                    content: const Text(
                                        'This deletes the banner. If it was '
                                        'paid for, agree a refund with the '
                                        'advertiser.'),
                                    actions: [
                                      TextButton(
                                          onPressed: () =>
                                              Navigator.pop(context, false),
                                          child: const Text('Keep it')),
                                      FilledButton(
                                          onPressed: () =>
                                              Navigator.pop(context, true),
                                          child: const Text('Take it down')),
                                    ],
                                  ),
                                );
                                if (sure != true) return;
                                final problem = await market.removeAd(ad);
                                if (problem != null) {
                                  messenger.showSnackBar(
                                      SnackBar(content: Text(problem)));
                                }
                                await reload();
                              },
                              label: 'Take down',
                              outlined: true,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ]),
        ),
      ],
    );
  }
}
