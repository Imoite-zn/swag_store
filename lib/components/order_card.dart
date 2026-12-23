import 'package:flutter/material.dart';
import 'package:shoe_app/components/product_card.dart';
import 'package:shoe_app/models/business.dart';
import 'package:shoe_app/pages/cart_page.dart';

/// One order's contents and cost, with [children] below.
class OrderCard extends StatelessWidget {
  const OrderCard(
      {super.key,
      required this.order,
      required this.title,
      this.showCustomer = false,
      this.children = const []});

  final Order order;
  final String title;

  /// Adds who ordered it, for the shop.
  final bool showCustomer;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final money = order.currency.format;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(title, style: text.titleLarge),
              Tag(order.status.label, color: order.status.color),
            ],
          ),
          const SizedBox(height: 4),
          Text('Order ${order.number}, '
              '${MaterialLocalizations.of(context).formatShortDate(order.createdAt)}'),
          const SizedBox(height: 12),
          for (final item in order.items)
            AmountRow('${item.quantity} × ${item.name}, ${item.unit}',
                money(item.price * item.quantity)),
          AmountRow(order.deliveryName,
              order.delivery == 0 ? 'Free' : money(order.delivery)),
          const Divider(height: 20),
          AmountRow('Total', money(order.total), strong: true),
          const SizedBox(height: 10),
          if (showCustomer) ...[
            SelectableText([
              order.name,
              order.phone,
              if (order.email.isNotEmpty) order.email,
            ].join('\n')),
            const SizedBox(height: 6),
          ],
          if (order.address.isNotEmpty)
            SelectableText('Deliver to ${order.address}'),
          if (order.note.isNotEmpty) Text('Note: ${order.note}'),
          for (final p in order.payments)
            SelectableText([
              'Paid ${money(p.amount)} with '
                  '${PaymentMethod.values.byName(p.method).label}',
              if (p.receipt.isNotEmpty) 'receipt ${p.receipt}',
            ].join(', ')),
          ...children,
        ],
      ),
    );
  }
}

/// A label with an amount at the end of the line.
class AmountRow extends StatelessWidget {
  const AmountRow(this.label, this.amount, {super.key, this.strong = false});

  final String label;
  final String amount;
  final bool strong;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: DefaultTextStyle.merge(
          style: TextStyle(
              fontSize: strong ? 20 : 15,
              fontWeight: strong ? FontWeight.w800 : FontWeight.w400),
          child: Row(
            children: [
              Expanded(child: Text(label)),
              const SizedBox(width: 12),
              Text(amount),
            ],
          ),
        ),
      );
}
