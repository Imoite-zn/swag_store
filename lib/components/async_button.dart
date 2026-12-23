import 'package:flutter/material.dart';

/// A button that can't be pressed again until its work finishes.
class AsyncButton extends StatefulWidget {
  const AsyncButton(
      {super.key,
      required this.onPressed,
      required this.label,
      this.outlined = false});

  final Future<void> Function() onPressed;
  final String label;
  final bool outlined;

  @override
  State<AsyncButton> createState() => _AsyncButtonState();
}

class _AsyncButtonState extends State<AsyncButton> {
  bool _busy = false;

  Future<void> _run() async {
    setState(() => _busy = true);
    try {
      await widget.onPressed();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final onPressed = _busy ? null : _run;
    final label = Text(widget.label);
    return widget.outlined
        ? OutlinedButton(onPressed: onPressed, child: label)
        : FilledButton(onPressed: onPressed, child: label);
  }
}
