import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/async_button.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/problem_text.dart';
import 'package:shoe_app/components/sign_in_form.dart';
import 'package:shoe_app/models/marketplace.dart';

/// Where the link in a password reset email leads.
class ResetPage extends StatefulWidget {
  const ResetPage({super.key, required this.token});

  final String token;

  @override
  State<ResetPage> createState() => _ResetPageState();
}

class _ResetPageState extends State<ResetPage> {
  final _password = TextEditingController();
  String? _problem;
  bool _askAgain = false;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final market = context.read<Marketplace>();
    final problem = await market.resetPassword(widget.token, _password.text);
    if (!mounted) return;
    if (problem == null) {
      goTo(context, market.myVendor == null ? '/account' : '/sell');
    } else {
      setState(() => _problem = problem);
    }
  }

  @override
  Widget build(BuildContext context) => MarketScaffold(
        slivers: [
          PageSliver.box(
            bottom: 40,
            child: _askAgain
                ? const SignInForm(title: 'Your account', forgot: true)
                : NarrowColumn(children: [
                    Text('Choose a new password',
                        style: Theme.of(context).textTheme.headlineMedium),
                    const SizedBox(height: 8),
                    const Text('This also signs you out everywhere else.',
                        style: TextStyle(fontSize: 16)),
                    const SizedBox(height: 20),
                    TextField(
                      controller: _password,
                      obscureText: true,
                      autofillHints: const [AutofillHints.newPassword],
                      decoration: const InputDecoration(
                          labelText: 'New password',
                          helperText: 'At least 8 characters'),
                    ),
                    if (_problem != null) ProblemText(_problem!),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        AsyncButton(
                            onPressed: _save, label: 'Save and sign in'),
                        if (_problem != null)
                          TextButton(
                            onPressed: () => setState(() => _askAgain = true),
                            child: const Text('Ask for a new link'),
                          ),
                      ],
                    ),
                  ]),
          ),
        ],
      );
}
