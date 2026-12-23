import 'package:flutter/material.dart';
import 'package:shoe_app/components/market_scaffold.dart';

class InfoPage extends StatelessWidget {
  const InfoPage({super.key});

  static const _rules = [
    (
      'Every shop is certified',
      'A vendor needs a current organic certificate from an accredited body. '
          'A person checks it before the shop opens.'
    ),
    (
      'Every product is checked',
      'Vendors list all ingredients. Known synthetic additives are refused '
          'straight away, and a person reviews the rest.'
    ),
    (
      'Certificates must stay current',
      'When a certificate expires, the shop and its products are hidden until '
          'it is renewed.'
    ),
    (
      'You pay the shop directly',
      'Your money goes to the shop’s own M-Pesa or Pesapal account. The shop '
          'delivers your order and handles any refund.'
    ),
    (
      'Ads are always labelled',
      'Paid banners and products say “Sponsored”. Shops pay for them too, and '
          'some banners are for outside businesses. We check every banner, but '
          'the organic standard covers only what is sold here.'
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MarketScaffold(
      slivers: [
        PageSliver.box(
          bottom: 40,
          child: NarrowColumn(children: [
            Text('Our organic standard', style: text.headlineMedium),
            for (final (title, body) in _rules) ...[
              const SizedBox(height: 22),
              Text(title, style: text.titleLarge),
              const SizedBox(height: 4),
              Text(body, style: const TextStyle(fontSize: 16, height: 1.5)),
            ],
          ]),
        ),
      ],
    );
  }
}
