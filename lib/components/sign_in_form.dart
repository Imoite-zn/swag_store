import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shoe_app/components/async_button.dart';
import 'package:shoe_app/components/market_scaffold.dart';
import 'package:shoe_app/components/motion.dart';
import 'package:shoe_app/components/problem_text.dart';
import 'package:shoe_app/models/marketplace.dart';

enum _Mode { signIn, create, forgot }

/// Signs in, creates an account or emails a password reset link. [reason] says
/// why it's needed here.
class SignInForm extends StatefulWidget {
  const SignInForm(
      {super.key, required this.title, this.reason, this.forgot = false});

  final String title;
  final String? reason;

  /// Starts by asking where to send a reset link.
  final bool forgot;

  @override
  State<SignInForm> createState() => _SignInFormState();
}

class _SignInFormState extends State<SignInForm> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  late _Mode _mode = widget.forgot ? _Mode.forgot : _Mode.signIn;

  /// Where a reset link was just sent.
  String? _sentTo;
  String? _problem;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final market = context.read<Marketplace>();
    final email = _email.text.trim();
    final problem = await switch (_mode) {
      _Mode.signIn => market.signIn(email, _password.text),
      _Mode.create => market.createAccount(email, _password.text),
      _Mode.forgot => market.forgotPassword(email),
    };
    if (!mounted) return;
    setState(() {
      _problem = problem;
      _sentTo = _mode == _Mode.forgot && problem == null ? email : null;
    });
  }

  void _switchTo(_Mode mode) => setState(() {
        _mode = mode;
        _problem = null;
        _sentTo = null;
      });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AutofillGroup(
      child: SmoothHeight(
          child: FadeOnChange(
              when: _mode,
              child: NarrowColumn(children: [
                Text(widget.title, style: text.headlineMedium),
                if (widget.reason != null) ...[
                  const SizedBox(height: 8),
                  Text(widget.reason!, style: const TextStyle(fontSize: 16)),
                ],
                const SizedBox(height: 24),
                Text(
                    switch (_mode) {
                      _Mode.signIn => 'Sign in',
                      _Mode.create => 'Create an account',
                      _Mode.forgot => 'Reset your password',
                    },
                    style: text.titleLarge),
                if (_mode == _Mode.forgot) ...[
                  const SizedBox(height: 6),
                  const Text('We will email you a link to choose a new one.'),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  autocorrect: false,
                  decoration: const InputDecoration(labelText: 'Email'),
                ),
                if (_mode != _Mode.forgot) ...[
                  const SizedBox(height: 14),
                  TextField(
                    controller: _password,
                    obscureText: true,
                    autofillHints: [
                      _mode == _Mode.create
                          ? AutofillHints.newPassword
                          : AutofillHints.password
                    ],
                    decoration: InputDecoration(
                      labelText: 'Password',
                      helperText: _mode == _Mode.create
                          ? 'At least 8 characters'
                          : null,
                    ),
                  ),
                ],
                if (_sentTo != null) ...[
                  const SizedBox(height: 14),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                        'If $_sentTo has an account, the link is on its way. It works '
                        'for an hour. Check your spam folder if you can’t find it.',
                        style: const TextStyle(fontSize: 16, height: 1.4)),
                  ),
                ],
                if (_problem != null) ProblemText(_problem!),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    AsyncButton(
                        onPressed: _submit,
                        label: switch (_mode) {
                          _Mode.signIn => 'Sign in',
                          _Mode.create => 'Create account',
                          _Mode.forgot =>
                            _sentTo == null ? 'Email me a link' : 'Send again',
                        }),
                    if (_mode == _Mode.signIn) ...[
                      TextButton(
                        onPressed: () => _switchTo(_Mode.create),
                        child: const Text('I need an account'),
                      ),
                      TextButton(
                        onPressed: () => _switchTo(_Mode.forgot),
                        child: const Text('I forgot my password'),
                      ),
                    ] else
                      TextButton(
                        onPressed: () => _switchTo(_Mode.signIn),
                        child: Text(_mode == _Mode.create
                            ? 'I already have an account'
                            : 'Back to sign in'),
                      ),
                  ],
                ),
              ]))),
    );
  }
}
