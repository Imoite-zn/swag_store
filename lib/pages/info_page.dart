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
      'Ads are always labelled',
      'Paid banners and products say “Sponsored”. Only shops that meet the '
          'organic standard can be advertised.'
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
