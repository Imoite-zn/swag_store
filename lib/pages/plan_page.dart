import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/pay_form.dart';
import 'package:shoe_app/components/product_card.dart';
import 'package:shoe_app/models/business.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/models/money.dart';
import 'package:shoe_app/pages/cart_page.dart';
import 'package:shoe_app/theme/app_theme.dart';

/// Where a vendor chooses, renews or upgrades their stall plan.
class PlanPage extends StatelessWidget {
  const PlanPage({super.key});

  static void open(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const PlanPage()));

  @override
  Widget build(BuildContext context) {
    final market = context.watch<Marketplace>();
    final shop = market.myVendor;
    final until = shop?.planUntil;
    final current =
        until != null && !until.isBefore(DateUtils.dateOnly(DateTime.now()));
    return MarketScaffold(
      slivers: [
        PageSliver.box(
          bottom: 40,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Stall plans',
                  style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 8),
              Text(
                  current
                      ? 'Your plan runs until '
                          '${MaterialLocalizations.of(context).formatShortDate(until)}. '
                          'You can renew in the last 60 days. If you upgrade, '
                          'the unused part of what you paid comes off the '
                          'price and a new year starts.'
                      : 'One payment covers your stall for a year. '
                          '$appName takes no commission on your sales.',
                  style: const TextStyle(fontSize: 16, height: 1.4)),
              const SizedBox(height: 20),
              PlanCards(
                action: (plan) {
                  final price = market.planPrices[plan.id];
                  final mine = current && shop?.planId == plan.id;
                  if (price == null) {
                    return mine ? const Text('This is your plan.') : null;
                  }
                  return FilledButton(
                    onPressed: () => showPayment(
                      context,
                      title: '${plan.name} stall for a year',
                      price: Currency.kes.format(price),
                      thanks: 'Your ${plan.name} plan is active',
                      start: (method, phone) =>
                          market.payForPlan(plan, method, phone),
                    ),
                    child: Text(mine
                        ? 'Renew for ${Currency.kes.format(price)}'
                        : current
                            ? 'Upgrade for ${Currency.kes.format(price)}'
                            : 'Choose ${plan.name}'),
                  );
                },
              ),
              if (market.ownPayments.isEmpty) ...[
                const SizedBox(height: 16),
                const Text('Online payment for plans is not switched on yet. '
                    'Contact $appName to pay another way.'),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// The plans side by side, or stacked on small screens.
class PlanCards extends StatelessWidget {
  const PlanCards({super.key, this.action});

  /// The button under a plan, if there is one.
  final Widget? Function(Plan plan)? action;

  @override
  Widget build(BuildContext context) {
    final plans = context.watch<Marketplace>().plans;
    final text = Theme.of(context).textTheme;
    final cards = [
      for (final plan in plans)
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(plan.name, style: text.titleLarge),
                  if (plan.bannerWeeks > 0)
                    const Tag('Ads included', color: AppColors.sprout),
                ],
              ),
              const SizedBox(height: 6),
              Text('${Currency.kes.format(plan.price)} a year',
                  style: text.titleMedium),
              const SizedBox(height: 14),
              for (final feature in plan.features)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.check, size: 20, color: AppColors.leaf),
                      const SizedBox(width: 8),
                      Expanded(child: Text(feature)),
                    ],
                  ),
                ),
              if (action?.call(plan) case final button?) ...[
                const SizedBox(height: 10),
                button,
              ],
            ],
          ),
        ),
    ];
    if (!isWide(context)) return Column(spacing: 12, children: cards);
    return IntrinsicHeight(
      child: Row(
        spacing: 16,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (final c in cards) Expanded(child: c)],
      ),
    );
  }
}
