import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/problem_text.dart';
import 'package:shoe_app/models/business.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/models/money.dart';
import 'package:shoe_app/pages/cart_page.dart';
import 'package:shoe_app/pages/sell_page.dart';
import 'package:shoe_app/theme/app_theme.dart';

/// Where a vendor sets how orders reach people and what that costs.
class DeliveryPage extends StatefulWidget {
  const DeliveryPage({super.key});

  static void open(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const DeliveryPage()));

  @override
  State<DeliveryPage> createState() => _DeliveryPageState();
}

class _DeliveryPageState extends State<DeliveryPage> {
  String? _problem;

  Future<void> _save(List<DeliveryOption> options) async {
    final problem = await context.read<Marketplace>().setDelivery(options);
    if (mounted) setState(() => _problem = problem);
  }

  Future<void> _edit(Currency currency, List<DeliveryOption> options,
      [int? index]) async {
    final edited = await showDialog<DeliveryOption>(
      context: context,
      builder: (_) => _OptionDialog(
          currency: currency, option: index == null ? null : options[index]),
    );
    if (edited == null) return;
    await _save([
      for (final (i, o) in options.indexed) i == index ? edited : o,
      if (index == null) edited,
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final shop = context.watch<Marketplace>().myVendor;
    if (shop == null) {
      return MarketScaffold(slivers: [
        PageSliver.box(child: const Text('Open a shop first.')),
      ]);
    }
    final options = shop.delivery;
    // Saving prices every option in the shop's currency, so options from
    // before a change of currency have to be entered again.
    final outdated = options.any((o) => o.currency != shop.currency);
    final money = shop.currency.format;
    return MarketScaffold(
      slivers: [
        PageSliver.box(
          bottom: 40,
          child: NarrowColumn(children: [
            Text('Delivery', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 8),
            const Text(
                'Set how customers can get their orders and what you charge. '
                'They choose one at checkout.',
                style: TextStyle(fontSize: 16)),
            const SizedBox(height: 20),
            if (outdated) ...[
              Text('You changed your shop’s currency to ${shop.currency.code}. '
                  'Clear these options and add them again with new fees.'),
              const SizedBox(height: 14),
              FilledButton(
                  onPressed: () => _save(const []),
                  child: const Text('Clear delivery options')),
            ] else ...[
              if (options.isEmpty)
                const Text('No delivery options yet. Add at least one so that '
                    'people can order.'),
              for (final (i, o) in options.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Panel(
                    child: Row(
                      children: [
                        Icon(o.kind.icon, color: AppColors.leaf),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                  '${o.name}, ${o.fee == 0 ? 'free' : money(o.fee)}',
                                  style:
                                      Theme.of(context).textTheme.titleMedium),
                              Text([
                                o.details,
                                if (o.freeOver != null)
                                  'Free from ${money(o.freeOver!)}.',
                              ].join(' ')),
                            ],
                          ),
                        ),
                        IconButton(
                            tooltip: 'Edit ${o.name}',
                            onPressed: () => _edit(shop.currency, options, i),
                            icon: const Icon(Icons.edit_outlined)),
                        IconButton(
                            tooltip: 'Remove ${o.name}',
                            onPressed: () => _save([
                                  for (final (j, other) in options.indexed)
                                    if (j != i) other,
                                ]),
                            icon: const Icon(Icons.delete_outline)),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () => _edit(shop.currency, options),
                icon: const Icon(Icons.add),
                label: const Text('Add delivery option'),
              ),
            ],
            if (_problem != null) ProblemText(_problem!),
          ]),
        ),
      ],
    );
  }
}

class _OptionDialog extends StatefulWidget {
  const _OptionDialog({required this.currency, this.option});

  final Currency currency;
  final DeliveryOption? option;

  @override
  State<_OptionDialog> createState() => _OptionDialogState();
}

class _OptionDialogState extends State<_OptionDialog> {
  final _form = GlobalKey<FormState>();
  late DeliveryKind _kind = widget.option?.kind ?? DeliveryKind.rider;
  late final _name = TextEditingController(text: widget.option?.name);
  late final _details = TextEditingController(text: widget.option?.details);
  late final _fee = TextEditingController(text: _written(widget.option?.fee));
  late final _freeOver =
      TextEditingController(text: _written(widget.option?.freeOver));

  String? _written(int? amount) =>
      amount == null ? null : widget.currency.amount(amount);

  /// Like [Currency.parse], but a fee can also be zero.
  int? _parseFee(String text) => RegExp(r'^\s*0+([.,]0+)?\s*$').hasMatch(text)
      ? 0
      : widget.currency.parse(text);

  @override
  void dispose() {
    for (final c in [_name, _details, _fee, _freeOver]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    Navigator.pop(
      context,
      DeliveryOption(
        id: '',
        kind: _kind,
        name: _name.text,
        details: _details.text,
        fee: _parseFee(_fee.text)!,
        freeOver: _freeOver.text.trim().isEmpty
            ? null
            : widget.currency.parse(_freeOver.text),
        currency: widget.currency,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const number = TextInputType.numberWithOptions(decimal: true);
    final code = widget.currency.code;
    return AlertDialog(
      title:
          Text(widget.option == null ? 'Add delivery option' : 'Edit option'),
      scrollable: true,
      content: SizedBox(
        width: 440,
        child: Form(
          key: _form,
          child: Column(
            spacing: 14,
            children: [
              const SizedBox.shrink(),
              DropdownButtonFormField(
                value: _kind,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Method'),
                items: [
                  for (final k in DeliveryKind.values)
                    DropdownMenuItem(value: k, child: Text(k.label)),
                ],
                onChanged: (k) => setState(() => _kind = k!),
              ),
              TextFormField(
                controller: _name,
                maxLength: 40,
                decoration: const InputDecoration(
                    labelText: 'Name', hintText: 'Same-day rider'),
                validator: requiredText,
              ),
              TextFormField(
                controller: _details,
                maxLength: 140,
                decoration: const InputDecoration(
                    labelText: 'Where and when',
                    hintText: 'Nairobi. Order before 2 pm.'),
                validator: requiredText,
              ),
              TextFormField(
                controller: _fee,
                keyboardType: number,
                decoration: InputDecoration(
                    labelText: 'Fee in $code', helperText: 'Enter 0 for free'),
                validator: (v) =>
                    _parseFee(v ?? '') == null ? 'Enter a fee, like 300' : null,
              ),
              TextFormField(
                controller: _freeOver,
                keyboardType: number,
                decoration: InputDecoration(
                    labelText: 'Free for orders from, in $code (optional)'),
                validator: (v) =>
                    v!.trim().isEmpty || widget.currency.parse(v) != null
                        ? null
                        : 'Enter an amount above zero, or leave it empty',
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Save option')),
      ],
    );
  }
}
