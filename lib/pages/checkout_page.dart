import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/async_button.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/order_card.dart';
import 'package:shoe_app/components/problem_text.dart';
import 'package:shoe_app/models/business.dart';
import 'package:shoe_app/models/cart.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/models/money.dart';
import 'package:shoe_app/pages/cart_page.dart';
import 'package:shoe_app/pages/orders_page.dart';
import 'package:shoe_app/pages/sell_page.dart';
import 'package:shoe_app/services/market_api.dart';
import 'package:shoe_app/theme/app_theme.dart';

/// Turns one shop's part of the basket into an order.
class CheckoutPage extends StatefulWidget {
  const CheckoutPage(
      {super.key, required this.vendorId, required this.currency});

  final String vendorId;
  final Currency currency;

  static void open(BuildContext context, String vendorId, Currency currency) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) =>
              CheckoutPage(vendorId: vendorId, currency: currency)));

  @override
  State<CheckoutPage> createState() => _CheckoutPageState();
}

class _CheckoutPageState extends State<CheckoutPage> {
  final _form = GlobalKey<FormState>();
  late final Cart _cart = context.read<Cart>();
  late final _name = TextEditingController(text: _cart.contact.name);
  late final _phone = TextEditingController(text: _cart.contact.phone);
  late final _email = TextEditingController(
      text: _cart.contact.email.isEmpty
          ? context.read<Marketplace>().account?.email
          : _cart.contact.email);
  late final _address = TextEditingController(text: _cart.contact.address);
  final _note = TextEditingController();
  String? _deliveryId;
  String? _problem;

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _address, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit(CartGroup group, DeliveryOption delivery) async {
    if (!_form.currentState!.validate()) {
      setState(() => _problem = 'Fix the fields marked above.');
      return;
    }
    _cart.contact = (
      name: _name.text,
      phone: _phone.text,
      email: _email.text,
      address: _address.text
    );
    try {
      final order = await context.read<Marketplace>().placeOrder(
            vendor: group.vendor,
            items: group.items,
            delivery: delivery,
            name: _name.text,
            phone: _phone.text,
            email: _email.text,
            address: _address.text,
            note: _note.text,
            total: group.subtotal + delivery.feeFor(group.subtotal),
          );
      if (mounted) OrderPage.open(context, order.id, replace: true);
    } on ApiException catch (e) {
      if (mounted) setState(() => _problem = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final group = context.watch<Cart>().group(widget.vendorId, widget.currency);
    final options = group?.vendor.deliveryFor(widget.currency) ?? const [];
    if (group == null || options.isEmpty) {
      return MarketScaffold(slivers: [
        PageSliver.box(
          child: NarrowColumn(children: [
            Text('There is nothing to check out here',
                style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 18),
            FilledButton(
                onPressed: () => goTo(context, '/cart'),
                child: const Text('Back to the basket')),
          ]),
        ),
      ]);
    }
    final delivery =
        options.where((d) => d.id == _deliveryId).firstOrNull ?? options.first;
    final fee = delivery.feeFor(group.subtotal);
    final money = widget.currency.format;
    final text = Theme.of(context).textTheme;
    Widget field(TextEditingController c, String label,
            {bool required = true,
            TextInputType? keyboard,
            String? autofill,
            int lines = 1}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: TextFormField(
            controller: c,
            keyboardType: keyboard,
            autofillHints: autofill == null ? null : [autofill],
            minLines: lines,
            maxLines: lines,
            decoration: InputDecoration(labelText: label),
            validator: required ? requiredText : null,
          ),
        );

    final details = Form(
      key: _form,
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('How to get it', style: text.titleLarge),
            const SizedBox(height: 6),
            for (final d in options)
              RadioListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(d.kind.icon, color: AppColors.leaf),
                title: Text('${d.name}, ${switch (d.feeFor(group.subtotal)) {
                  0 => 'free',
                  final fee => money(fee),
                }}'),
                subtitle: Text([
                  d.details,
                  if (d.freeOver != null && group.subtotal < d.freeOver!)
                    'Free from ${money(d.freeOver!)}.',
                ].join(' ')),
                value: d.id,
                groupValue: delivery.id,
                onChanged: (id) => setState(() => _deliveryId = id),
              ),
            const SizedBox(height: 20),
            Text('Your details', style: text.titleLarge),
            const SizedBox(height: 12),
            field(_name, 'Name', autofill: AutofillHints.name),
            field(_phone, 'Phone number',
                keyboard: TextInputType.phone,
                autofill: AutofillHints.telephoneNumber),
            field(_email, 'Email (optional)',
                required: false,
                keyboard: TextInputType.emailAddress,
                autofill: AutofillHints.email),
            if (delivery.kind != DeliveryKind.pickup)
              field(_address, 'Delivery address',
                  lines: 2, autofill: AutofillHints.fullStreetAddress),
            field(_note, 'Note for the shop (optional)', required: false),
          ],
        ),
      ),
    );
    final summary = Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('From ${group.vendor.name}', style: text.titleLarge),
          const SizedBox(height: 10),
          for (final MapEntry(key: p, value: n) in group.items.entries)
            AmountRow('$n × ${p.name}', money(p.price * n)),
          AmountRow(delivery.name, fee == 0 ? 'Free' : money(fee)),
          const Divider(height: 24),
          AmountRow('Total', money(group.subtotal + fee), strong: true),
          if (_problem != null) ProblemText(_problem!),
          const SizedBox(height: 16),
          AsyncButton(
              onPressed: () => _submit(group, delivery),
              label: 'Continue to payment'),
          const SizedBox(height: 10),
          Text('You pay ${group.vendor.name} directly, with '
              '${group.vendor.paymentsFor(widget.currency).map((m) => m.label).join(' or ')}.'),
        ],
      ),
    );
    return MarketScaffold(
      slivers: [
        PageSliver.box(
            bottom: 16, child: Text('Checkout', style: text.headlineMedium)),
        PageSliver.box(
          top: 0,
          bottom: 40,
          child: isWide(context)
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: details),
                    const SizedBox(width: 32),
                    Expanded(flex: 2, child: summary),
                  ],
                )
              : Column(
                  children: [details, const SizedBox(height: 16), summary]),
        ),
      ],
    );
  }
}
