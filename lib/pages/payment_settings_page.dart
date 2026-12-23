import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/async_button.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/problem_text.dart';
import 'package:shoe_app/models/business.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/pages/cart_page.dart';
import 'package:shoe_app/pages/sell_page.dart';

/// Where a vendor connects and switches on their own M-Pesa and Pesapal
/// accounts.
class PaymentSettingsPage extends StatelessWidget {
  const PaymentSettingsPage({super.key});

  static void open(BuildContext context) => Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const PaymentSettingsPage()));

  @override
  Widget build(BuildContext context) {
    final accounts = context.watch<Marketplace>().myPaymentAccounts;
    return MarketScaffold(
      slivers: [
        PageSliver.box(
          bottom: 40,
          child: NarrowColumn(children: [
            Text('Getting paid',
                style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 8),
            const Text(
                'Customers pay straight into your own accounts. Switch on one '
                'or both.',
                style: TextStyle(fontSize: 16)),
            for (final m in PaymentMethod.values) ...[
              const SizedBox(height: 16),
              _MethodPanel(
                  key: ValueKey(m),
                  method: m,
                  account: accounts.where((a) => a.method == m).firstOrNull),
            ],
          ]),
        ),
      ],
    );
  }
}

class _MethodPanel extends StatefulWidget {
  const _MethodPanel({super.key, required this.method, required this.account});

  final PaymentMethod method;
  final PaymentAccount? account;

  @override
  State<_MethodPanel> createState() => _MethodPanelState();
}

class _MethodPanelState extends State<_MethodPanel> {
  final _form = GlobalKey<FormState>();
  final _number = TextEditingController();
  final _store = TextEditingController();
  final _key = TextEditingController();
  final _secret = TextEditingController();
  final _passkey = TextEditingController();
  bool _till = true;
  bool _editing = false;
  String? _problem;

  @override
  void dispose() {
    for (final c in [_number, _store, _key, _secret, _passkey]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<String?> work) async {
    final problem = await work;
    if (mounted) setState(() => _problem = problem);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final mpesa = widget.method == PaymentMethod.mpesa;
    await _run(context.read<Marketplace>().setPaymentKeys(widget.method, {
      if (mpesa) 'shortCode': _till ? _store.text : _number.text,
      if (mpesa && _till) 'till': _number.text,
      if (mpesa) 'passkey': _passkey.text,
      'consumerKey': _key.text,
      'consumerSecret': _secret.text,
    }));
    if (mounted && _problem == null) {
      for (final c in [_number, _store, _key, _secret, _passkey]) {
        c.clear();
      }
      setState(() => _editing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final market = context.read<Marketplace>();
    final account = widget.account;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.method.label,
              style: Theme.of(context).textTheme.titleLarge),
          if (account != null)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(account.enabled ? 'On' : 'Off'),
              subtitle: Text(account.label),
              value: account.enabled,
              onChanged: (on) => _run(market.switchPayments(widget.method, on)),
            ),
          const SizedBox(height: 8),
          if (_editing)
            _keysForm()
          else
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                OutlinedButton(
                    onPressed: () => setState(() => _editing = true),
                    child: Text(account == null
                        ? 'Connect ${widget.method.label}'
                        : 'Change keys')),
                if (account != null)
                  AsyncButton(
                      onPressed: () =>
                          _run(market.removePaymentKeys(widget.method)),
                      label: 'Disconnect',
                      outlined: true),
              ],
            ),
          if (_problem != null) ProblemText(_problem!),
        ],
      ),
    );
  }

  Widget _keysForm() {
    Widget field(TextEditingController c, String label,
            {String? helper, bool secret = false, bool number = false}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: TextFormField(
            controller: c,
            obscureText: secret,
            autocorrect: false,
            enableSuggestions: false,
            keyboardType: number ? TextInputType.number : null,
            decoration: InputDecoration(
                labelText: label, helperText: helper, helperMaxLines: 3),
            validator: requiredText,
          ),
        );
    final mpesa = widget.method == PaymentMethod.mpesa;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(mpesa
              ? 'You need your own till or paybill, and an approved app on '
                  'Safaricom’s Daraja portal (developer.safaricom.co.ke). '
                  'Copy its keys here.'
              : 'You need a Pesapal business account. Pesapal sends you the '
                  'two keys when it opens.'),
          const SizedBox(height: 14),
          if (mpesa) ...[
            SegmentedButton(
              segments: const [
                ButtonSegment(value: true, label: Text('Till')),
                ButtonSegment(value: false, label: Text('Paybill')),
              ],
              selected: {_till},
              onSelectionChanged: (s) => setState(() => _till = s.first),
            ),
            const SizedBox(height: 14),
            field(_number, _till ? 'Till number' : 'Paybill number',
                number: true),
            if (_till)
              field(_store, 'Store number',
                  number: true,
                  helper: 'Safaricom gives you this with your till. It is '
                      'usually different from the till number.'),
          ],
          field(_key, 'Consumer key'),
          field(_secret, 'Consumer secret', secret: true),
          if (mpesa) field(_passkey, 'Passkey', secret: true),
          const Text('We keep your keys encrypted and never show them again.'),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              AsyncButton(onPressed: _save, label: 'Save and switch on'),
              TextButton(
                  onPressed: () => setState(() {
                        _editing = false;
                        _problem = null;
                      }),
                  child: const Text('Cancel')),
            ],
          ),
        ],
      ),
    );
  }
}
