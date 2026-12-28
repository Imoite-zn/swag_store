import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/async_button.dart';
import 'package:shoe_app/components/confirm_email.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/sign_in_form.dart';
import 'package:shoe_app/models/marketplace.dart';

class AccountPage extends StatelessWidget {
  const AccountPage({super.key});

  @override
  Widget build(BuildContext context) {
    final market = context.watch<Marketplace>();
    final account = market.account;
    return MarketScaffold(
      view: account == null,
      slivers: [
        PageSliver.box(
          bottom: 40,
          child: account == null
              ? const SignInForm(title: 'Your account')
              : NarrowColumn(children: [
                  Text('Your account',
                      style: Theme.of(context).textTheme.headlineMedium),
                  const SizedBox(height: 8),
                  Text('Signed in as ${account.email}',
                      style: const TextStyle(fontSize: 16)),
                  const SizedBox(height: 20),
                  if (account.mustConfirmEmail) ...[
                    const ConfirmEmail(),
                    const SizedBox(height: 28),
                  ],
                  AsyncButton(
                      onPressed: market.signOut,
                      label: 'Sign out',
                      outlined: true),
                ]),
        ),
      ],
    );
  }
}
