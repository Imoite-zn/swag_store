import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/loader.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/order_card.dart';
import 'package:shoe_app/components/pay_form.dart';
import 'package:shoe_app/models/business.dart';
import 'package:shoe_app/models/cart.dart';
import 'package:shoe_app/models/marketplace.dart';

/// Orders placed from this device.
class OrdersPage extends StatelessWidget {
  const OrdersPage({super.key});

  @override
  Widget build(BuildContext context) => MarketScaffold(
        slivers: [
          PageSliver.box(
            bottom: 40,
            child: NarrowColumn(children: [
              Text('Your orders',
                  style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 8),
              const Text('Orders you placed on this device.',
                  style: TextStyle(fontSize: 16)),
              const SizedBox(height: 20),
              Loader(
                load: context.read<Marketplace>().myOrders,
                builder: (context, orders, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (orders.isEmpty) const Text('No orders yet.'),
                    for (final o in orders)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: OrderCard(
                          order: o,
                          title: o.shopName,
                          children: [
                            if (o.status == OrderStatus.unpaid) ...[
                              const SizedBox(height: 14),
                              FilledButton(
                                onPressed: () => OrderPage.open(context, o.id),
                                child: const Text('Pay for this order'),
                              ),
                            ],
                          ],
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

/// One order: paid for here, then a record of it.
class OrderPage extends StatelessWidget {
  const OrderPage({super.key, required this.orderId});

  final String orderId;

  static void open(BuildContext context, String id, {bool replace = false}) {
    final route =
        MaterialPageRoute<void>(builder: (_) => OrderPage(orderId: id));
    final navigator = Navigator.of(context);
    replace ? navigator.pushReplacement(route) : navigator.push(route);
  }

  @override
  Widget build(BuildContext context) {
    final market = context.watch<Marketplace>();
    final text = Theme.of(context).textTheme;
    return MarketScaffold(
      slivers: [
        PageSliver.box(
          bottom: 40,
          child: NarrowColumn(children: [
            Loader(
              load: () => market.order(orderId),
              builder: (context, order, reload) {
                final unpaid = order.status == OrderStatus.unpaid;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        switch (order.status) {
                          OrderStatus.unpaid => 'Pay for your order',
                          OrderStatus.paid => 'Thank you, it’s paid',
                          _ => 'Your order',
                        },
                        style: text.headlineMedium),
                    const SizedBox(height: 8),
                    if (order.status == OrderStatus.paid)
                      Text(
                          '${order.shopName} has your order. Find it again '
                          'under Your orders in the menu.',
                          style: const TextStyle(fontSize: 16)),
                    const SizedBox(height: 16),
                    if (unpaid) ...[
                      PayForm(
                        price: order.currency.format(order.total),
                        methods: market
                                .vendorById(order.shopId)
                                ?.paymentsFor(order.currency) ??
                            const [],
                        phone: order.phone,
                        start: (method, phone) =>
                            market.payForOrder(order.id, method, phone),
                        onPaid: () {
                          context
                              .read<Cart>()
                              .clear(order.shopId, order.currency);
                          reload();
                        },
                      ),
                      const SizedBox(height: 28),
                    ],
                    OrderCard(order: order, title: order.shopName),
                  ],
                );
              },
            ),
          ]),
        ),
      ],
    );
  }
}
