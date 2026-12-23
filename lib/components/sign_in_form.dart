import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/async_button.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/problem_text.dart';
import 'package:shoe_app/models/marketplace.dart';

/// Signs in or creates an account. [reason] says why it's needed here.
class SignInForm extends StatefulWidget {
  const SignInForm({super.key, required this.title, this.reason});

  final String title;
  final String? reason;

  @override
  State<SignInForm> createState() => _SignInFormState();
}

class _SignInFormState extends State<SignInForm> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _newAccount = false;
  String? _problem;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final market = context.read<Marketplace>();
    final problem = _newAccount
        ? await market.createAccount(_email.text, _password.text)
        : await market.signIn(_email.text, _password.text);
    if (mounted) setState(() => _problem = problem);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AutofillGroup(
      child: NarrowColumn(children: [
        Text(widget.title, style: text.headlineMedium),
        if (widget.reason != null) ...[
          const SizedBox(height: 8),
          Text(widget.reason!, style: const TextStyle(fontSize: 16)),
        ],
        const SizedBox(height: 24),
        Text(_newAccount ? 'Create an account' : 'Sign in',
            style: text.titleLarge),
        const SizedBox(height: 12),
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'Email'),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _password,
          obscureText: true,
          autofillHints: [
            _newAccount ? AutofillHints.newPassword : AutofillHints.password
          ],
          decoration: InputDecoration(
            labelText: 'Password',
            helperText: _newAccount ? 'At least 8 characters' : null,
          ),
        ),
        if (_problem != null) ProblemText(_problem!),
        const SizedBox(height: 20),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            AsyncButton(
                onPressed: _submit,
                label: _newAccount ? 'Create account' : 'Sign in'),
            TextButton(
              onPressed: () => setState(() {
                _newAccount = !_newAccount;
                _problem = null;
              }),
              child: Text(_newAccount
                  ? 'I already have an account'
                  : 'I need an account'),
            ),
          ],
        ),
      ]),
    );
  }
}
