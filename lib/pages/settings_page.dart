import 'package:flutter/material.dart';
import 'package:shoe_app/components/market_scaffold.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) => MarketScaffold(
        slivers: [
          PageSliver.box(
            child: NarrowColumn(children: [
              Text('Settings',
                  style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 8),
              const Text('There are no settings yet.'),
            ]),
          ),
        ],
      );
}
