import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/async_button.dart';
import 'package:shoe_app/components/motion.dart';
import 'package:shoe_app/components/problem_text.dart';
import 'package:shoe_app/models/business.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/services/market_api.dart';
import 'package:url_launcher/url_launcher.dart';

/// Takes one payment: choose how, pay, then wait to hear that it worked.
class PayForm extends StatefulWidget {
  const PayForm({
    super.key,
    required this.price,
    required this.methods,
    required this.start,
    required this.onPaid,
    this.phone = '',
  });

  /// Written out, such as `KES 1,250`.
  final String price;
  final List<PaymentMethod> methods;
  final Future<Payment> Function(PaymentMethod method, String phone) start;
  final VoidCallback onPaid;
  final String phone;

  @override
  State<PayForm> createState() => _PayFormState();
}

class _PayFormState extends State<PayForm> {
  static const _checkEvery = Duration(seconds: 5);

  late final _phone = TextEditingController(text: widget.phone);
  late PaymentMethod? _method = widget.methods.firstOrNull;
  Payment? _waiting;
  Timer? _timer;
  String? _problem;

  @override
  void dispose() {
    _timer?.cancel();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _pay() async {
    try {
      final payment = await widget.start(_method!, _phone.text);
      if (!mounted) return;
      setState(() {
        _problem = null;
        _waiting = payment;
      });
      _checkLater(payment);
    } on ApiException catch (e) {
      if (mounted) setState(() => _problem = e.message);
    }
  }

  void _checkLater(Payment payment) {
    _timer?.cancel();
    _timer = Timer(_checkEvery, () => _check(payment));
  }

  Future<void> _check(Payment payment) async {
    Payment? latest;
    try {
      latest = await context.read<Marketplace>().payment(payment.id);
    } on ApiException {
      // Offline for a moment. Keep asking.
    }
    if (!mounted || _waiting?.id != payment.id) return;
    switch (latest?.status) {
      case PaymentStatus.paid:
        widget.onPaid();
      case PaymentStatus.failed:
        setState(() {
          _waiting = null;
          _problem = latest!.message;
        });
      case PaymentStatus.pending || null:
        _checkLater(payment);
    }
  }

  @override
  Widget build(BuildContext context) => SmoothHeight(
      child: FadeOnChange(when: _waiting != null, child: _content()));

  Widget _content() {
    final waiting = _waiting;
    if (waiting != null) return _waitingView(waiting);
    if (_method == null) {
      return const Text('Online payment is not available here yet.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final m in widget.methods)
          RadioListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(m.label),
            subtitle: Text(m.hint),
            value: m,
            groupValue: _method,
            onChanged: (m) => setState(() => _method = m),
          ),
        if (_method == PaymentMethod.mpesa) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            autofillHints: const [AutofillHints.telephoneNumber],
            decoration: const InputDecoration(
                labelText: 'M-Pesa number', hintText: '0712 345 678'),
          ),
        ],
        if (_problem != null) ProblemText(_problem!),
        const SizedBox(height: 16),
        AsyncButton(onPressed: _pay, label: 'Pay ${widget.price}'),
      ],
    );
  }

  Widget _waitingView(Payment payment) {
    final redirect = payment.redirect;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const SizedBox.square(
                dimension: 22,
                child: CircularProgressIndicator(strokeWidth: 3)),
            const SizedBox(width: 14),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                    redirect == null
                        ? 'Check your phone and enter your M-Pesa PIN.'
                        : 'Pay on Pesapal’s page, then come back here.',
                    style: Theme.of(context).textTheme.titleMedium),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Text('This page updates by itself once the payment arrives.'),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            if (redirect != null)
              FilledButton(
                onPressed: () =>
                    launchUrl(redirect, mode: LaunchMode.externalApplication),
                child: const Text('Open Pesapal'),
              ),
            TextButton(
              onPressed: () {
                _timer?.cancel();
                setState(() => _waiting = null);
              },
              child: const Text('Pay another way'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Opens [PayForm] over the page. Shows [thanks] once it's paid.
Future<void> showPayment(
  BuildContext context, {
  required String title,
  required String price,
  required String thanks,
  required Future<Payment> Function(PaymentMethod method, String phone) start,
}) async {
  final market = context.read<Marketplace>();
  final messenger = ScaffoldMessenger.of(context);
  final paid = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      title: Text(title),
      scrollable: true,
      content: SizedBox(
        width: 440,
        child: PayForm(
          price: price,
          methods: market.ownPayments,
          start: start,
          onPaid: () => Navigator.pop(context, true),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close')),
      ],
    ),
  );
  // Also after closing: the payment may have gone through in the meantime.
  await market.refresh();
  if (paid == true) messenger.showSnackBar(SnackBar(content: Text(thanks)));
}
