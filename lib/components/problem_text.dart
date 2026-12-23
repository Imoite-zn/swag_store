import 'package:flutter/material.dart';

/// Says what went wrong, and announces it to screen readers.
class ProblemText extends StatelessWidget {
  const ProblemText(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(message,
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.error)),
        ),
      );
}
