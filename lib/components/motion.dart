import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

const _short = Duration(milliseconds: 220);

/// iPhones slide pages, which also follows the swipe to go back.
bool get _pagesSlide => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

bool _still(BuildContext context) => MediaQuery.disableAnimationsOf(context);

/// Leaves the page alone, so that the header doesn't move. [PageFade] fades
/// the part that changes.
class StillPageTransitionsBuilder extends PageTransitionsBuilder {
  const StillPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
          PageRoute<T> route,
          BuildContext context,
          Animation<double> animation,
          Animation<double> secondaryAnimation,
          Widget child) =>
      child;
}

PageTransitionsTheme get pageTransitions => PageTransitionsTheme(builders: {
      for (final platform in TargetPlatform.values)
        platform: _pagesSlide
            ? const CupertinoPageTransitionsBuilder()
            : const StillPageTransitionsBuilder(),
    });

/// Fades the page before out to [color], then [child] in, so that the two never
/// overlap. Going back does the reverse.
class PageFade extends StatelessWidget {
  const PageFade({super.key, required this.color, required this.child});

  final Color color;
  final Widget child;

  static final _cover =
      CurveTween(curve: const Interval(0, 0.35, curve: Curves.easeOut));
  static final _show =
      CurveTween(curve: const Interval(0.35, 1, curve: Curves.easeOut));

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context)?.animation;
    final animation = route == null || _pagesSlide || _still(context)
        ? kAlwaysCompleteAnimation
        : route;
    return FadeTransition(
      opacity: animation.drive(_cover),
      child: Material(
        color: color,
        child: FadeTransition(opacity: animation.drive(_show), child: child),
      ),
    );
  }
}

/// Fades [child] in again whenever [when] changes, such as when a page starts
/// showing something else.
class FadeOnChange extends StatefulWidget {
  const FadeOnChange({super.key, required this.when, required this.child})
      : _sliver = false;

  const FadeOnChange.sliver(
      {super.key, required this.when, required this.child})
      : _sliver = true;

  final Object? when;
  final Widget child;
  final bool _sliver;

  @override
  State<FadeOnChange> createState() => _FadeOnChangeState();
}

class _FadeOnChangeState extends State<FadeOnChange>
    with SingleTickerProviderStateMixin {
  late final _controller =
      AnimationController(vsync: this, duration: _short, value: 1);

  @override
  void didUpdateWidget(FadeOnChange old) {
    super.didUpdateWidget(old);
    if (old.when != widget.when && !_still(context)) {
      // Not from nothing, which would look like a blink.
      _controller.forward(from: 0.15);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget._sliver
      ? SliverFadeTransition(opacity: _controller, sliver: widget.child)
      : FadeTransition(opacity: _controller, child: widget.child);
}

/// Grows or shrinks smoothly as [child] changes height.
class SmoothHeight extends StatelessWidget {
  const SmoothHeight({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => _still(context)
      ? child
      : AnimatedSize(
          duration: _short,
          curve: Curves.easeInOut,
          alignment: Alignment.topLeft,
          clipBehavior: Clip.none,
          child: child);
}

/// A spinner that only appears if the wait is long enough to notice.
class LateSpinner extends StatelessWidget {
  const LateSpinner({super.key, required this.label, this.size, this.color});

  /// Read out by screen readers.
  final String label;
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 400),
        curve: const Interval(0.5, 1),
        builder: (_, opacity, child) => Opacity(opacity: opacity, child: child),
        child: SizedBox.square(
          dimension: size,
          child: CircularProgressIndicator(
              semanticsLabel: label,
              color: color,
              strokeWidth: size == null ? 4 : 2.5),
        ),
      );
}
