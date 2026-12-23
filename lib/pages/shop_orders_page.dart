import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/async_button.dart';
import 'package:shoe_app/components/loader.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/order_card.dart';
import 'package:shoe_app/components/sign_in_form.dart';
import 'package:shoe_app/models/business.dart';
import 'package:shoe_app/models/marketplace.dart';

/// A vendor's paid orders.
class ShopOrdersPage extends StatelessWidget {
  const ShopOrdersPage({super.key});

  static void open(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const ShopOrdersPage()));

  @override
  Widget build(BuildContext context) {
    final market = context.watch<Marketplace>();
    if (market.account == null) {
      // Emails about new orders link straight here.
      return MarketScaffold(slivers: [
        PageSliver.box(
          bottom: 40,
          child: const SignInForm(
              title: 'Orders', reason: 'Sign in to see your shop’s orders.'),
        ),
      ]);
    }
    return MarketScaffold(
      slivers: [
        PageSliver.box(
          bottom: 40,
          child: NarrowColumn(children: [
            Text('Orders', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 8),
            const Text(
                'Orders appear here once they are paid for. We also email you '
                'about each one.',
                style: TextStyle(fontSize: 16)),
            const SizedBox(height: 20),
            Loader(
              load: market.shopOrders,
              builder: (context, orders, reload) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (orders.isEmpty) const Text('No orders yet.'),
                  for (final o in orders)
                    Padding(
                      key: ValueKey(o.id),
                      padding: const EdgeInsets.only(bottom: 12),
                      child: OrderCard(
                        order: o,
                        title: o.name,
                        showCustomer: true,
                        children: _actions(context, market, o, reload),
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

  List<Widget> _actions(BuildContext context, Marketplace market, Order order,
      Future<void> Function() reload) {
    Future<void> move(OrderStatus status) async {
      final messenger = ScaffoldMessenger.of(context);
      final problem = await market.moveOrder(order, status);
      if (problem != null) {
        messenger.showSnackBar(SnackBar(content: Text(problem)));
      }
      await reload();
    }

    final paid = order.payments.fold(0, (sum, p) => sum + p.amount);
    final extra = paid - order.total;
    final collecting = order.deliveryKind == DeliveryKind.pickup;
    return [
      if (extra > 0)
        Text(
            'The customer paid more than once. '
            'Refund ${order.currency.format(extra)}.',
            style: TextStyle(
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.error)),
      if (order.status == OrderStatus.cancelled)
        Text('Refund ${order.currency.format(paid)} from your own M-Pesa or '
            'Pesapal account if you haven’t yet.'),
      if (order.status == OrderStatus.paid ||
          order.status == OrderStatus.sent) ...[
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            if (order.status == OrderStatus.paid && !collecting)
              AsyncButton(
                  onPressed: () => move(OrderStatus.sent),
                  label: 'Mark as sent'),
            AsyncButton(
                onPressed: () => move(OrderStatus.done),
                label: collecting ? 'Mark as collected' : 'Mark as delivered',
                outlined: order.status == OrderStatus.paid && !collecting),
            AsyncButton(
                onPressed: () async {
                  if (await _confirmCancel(context, order)) {
                    await move(OrderStatus.cancelled);
                  }
                },
                label: 'Cancel order',
                outlined: true),
          ],
        ),
      ],
    ];
  }

  static Future<bool> _confirmCancel(BuildContext context, Order order) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Cancel order ${order.number}?'),
          content: Text('You need to refund ${order.name} yourself, from your '
              'M-Pesa or Pesapal account. $_noRefund'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Keep it')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Cancel the order')),
          ],
        ),
      ) ??
      false;

  static const _noRefund = 'Cancelling here doesn’t send any money back.';
}
