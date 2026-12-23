import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/loader.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/models/marketplace.dart';

/// Where the link in a confirmation email leads.
class ConfirmPage extends StatelessWidget {
  const ConfirmPage({super.key, required this.token});

  final String token;

  @override
  Widget build(BuildContext context) => MarketScaffold(
        slivers: [
          PageSliver.box(
            bottom: 40,
            child: Loader(
              load: () => context.read<Marketplace>().confirmEmail(token),
              builder: (context, _, __) => NarrowColumn(children: [
                Text('Your email is confirmed',
                    style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    FilledButton(
                        onPressed: () => goTo(context, '/sell'),
                        child: const Text('Open a shop')),
                    OutlinedButton(
                        onPressed: () => goTo(context, '/store'),
                        child: const Text('Browse products')),
                  ],
                ),
              ]),
            ),
          ),
        ],
      );
}
