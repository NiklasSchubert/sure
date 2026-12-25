import 'package:flutter/material.dart';

/// Fades a page in while it slides up a little, and out faster. The page below
/// stays as it is.
class RisingPageTransitionsBuilder extends PageTransitionsBuilder {
  const RisingPageTransitionsBuilder();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 300);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 125);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;

    final rise = Tween(begin: const Offset(0, 0.05), end: Offset.zero)
        .chain(CurveTween(curve: Curves.easeOut));
    // Done before the slide, so that the texts of both pages mix only briefly
    final fade = CurveTween(curve: const Interval(0, 0.6, curve: Curves.easeOut));
    return SlideTransition(
      position: animation.drive(rise),
      child: FadeTransition(opacity: animation.drive(fade), child: child),
    );
  }
}
