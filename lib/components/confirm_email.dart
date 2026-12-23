import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/async_button.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/problem_text.dart';
import 'package:shoe_app/models/marketplace.dart';

/// Asks the signed-in person to open the link we emailed, and helps when it
/// didn't arrive. [reason] says why it's needed here.
class ConfirmEmail extends StatefulWidget {
  const ConfirmEmail({super.key, this.reason});

  final String? reason;

  @override
  State<ConfirmEmail> createState() => _ConfirmEmailState();
}

class _ConfirmEmailState extends State<ConfirmEmail> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _correcting = false;
  bool _sent = false;
  String? _problem;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final problem = await context.read<Marketplace>().resendConfirmation(
        email: _correcting ? _email.text : null,
        password: _correcting ? _password.text : null);
    if (!mounted) return;
    setState(() {
      _problem = problem;
      _sent = problem == null;
      if (_sent) {
        _correcting = false;
        _password.clear();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final market = context.watch<Marketplace>();
    return NarrowColumn(children: [
      Text('Confirm your email', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      Text(
          [
            'Open the link we sent to ${market.account?.email}.',
            if (widget.reason != null) widget.reason!,
          ].join(' '),
          style: const TextStyle(fontSize: 16, height: 1.4)),
      if (_correcting) ...[
        const SizedBox(height: 16),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'Correct email'),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _password,
          obscureText: true,
          autofillHints: const [AutofillHints.password],
          decoration: const InputDecoration(labelText: 'Your password'),
        ),
      ],
      if (_problem != null)
        ProblemText(_problem!)
      else if (_sent) ...[
        const SizedBox(height: 12),
        Semantics(
            liveRegion: true,
            child: const Text('Sent. Check your spam folder too.')),
      ],
      const SizedBox(height: 16),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          if (_correcting) ...[
            AsyncButton(onPressed: _send, label: 'Save and send'),
            TextButton(
              onPressed: () => setState(() {
                _correcting = false;
                _problem = null;
              }),
              child: const Text('Cancel'),
            ),
          ] else ...[
            AsyncButton(
                onPressed: market.refresh, label: 'I have confirmed it'),
            AsyncButton(onPressed: _send, label: 'Send again', outlined: true),
            TextButton(
              onPressed: () => setState(() {
                _correcting = true;
                _sent = false;
                _problem = null;
              }),
              child: const Text('Wrong address?'),
            ),
          ],
        ],
      ),
    ]);
  }
}
