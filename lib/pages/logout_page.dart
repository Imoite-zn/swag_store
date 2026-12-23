import 'package:flutter/material.dart';
import 'package:shoe_app/components/market_scaffold.dart';

class LogoutPage extends StatelessWidget {
  const LogoutPage({super.key});

  @override
  Widget build(BuildContext context) => MarketScaffold(
        slivers: [
          PageSliver.box(
            child: NarrowColumn(children: [
              Text('Log out',
                  style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 8),
              const Text(
                  'Accounts are not available yet, so there is nothing to log out of.'),
            ]),
          ),
        ],
      );
}
