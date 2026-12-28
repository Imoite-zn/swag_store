import 'package:flutter/material.dart';
import 'package:shoe_app/components/motion.dart';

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
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onPressed();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // It keeps its size and colour while busy, so that nothing jumps.
    final label = Stack(
      alignment: Alignment.center,
      children: [
        AnimatedOpacity(
          opacity: _busy ? 0 : 1,
          duration: const Duration(milliseconds: 400),
          curve: _busy ? const Interval(0.4, 0.8) : const Interval(0, 0.3),
          alwaysIncludeSemantics: true,
          child: Text(widget.label),
        ),
        if (_busy)
          LateSpinner(
              label: 'Working',
              size: 18,
              color: widget.outlined ? null : Colors.white),
      ],
    );
    return widget.outlined
        ? OutlinedButton(onPressed: _run, child: label)
        : FilledButton(onPressed: _run, child: label);
  }
}
