import 'package:flutter/material.dart';
import 'package:shoe_app/components/async_button.dart';
import 'package:shoe_app/components/motion.dart';
import 'package:shoe_app/components/problem_text.dart';
import 'package:shoe_app/services/market_api.dart';

/// Loads something for part of a page, with a way to try again. Call `reload`
/// from [builder] after changing it.
class Loader<T> extends StatefulWidget {
  const Loader({super.key, required this.load, required this.builder});

  final Future<T> Function() load;
  final Widget Function(
      BuildContext context, T value, Future<void> Function() reload) builder;

  @override
  State<Loader<T>> createState() => _LoaderState<T>();
}

class _LoaderState<T> extends State<Loader<T>> {
  T? _value;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final value = await widget.load();
      if (!mounted) return;
      setState(() {
        _value = value;
        _problem = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _problem = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final value = _value;
    return FadeOnChange(
        when: value != null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_problem != null) ...[
              ProblemText(_problem!),
              const SizedBox(height: 12),
              AsyncButton(onPressed: _load, label: 'Try again', outlined: true),
              const SizedBox(height: 12),
            ] else if (value == null)
              const LateSpinner(label: 'Loading'),
            if (value != null) widget.builder(context, value, _load),
          ],
        ));
  }
}
