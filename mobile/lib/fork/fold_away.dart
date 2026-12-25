import 'package:flutter/material.dart';

/// Unfolds [child] and folds it away again, and keeps its state meanwhile.
class FoldAway extends StatefulWidget {
  final bool isUnfolded;

  /// Whether [isUnfolded] is up to the user. Otherwise it changes without an
  /// animation, as when [child] moves to another place on the page.
  final bool isFoldable;
  final Widget child;

  const FoldAway({
    super.key,
    required this.isUnfolded,
    required this.isFoldable,
    required this.child,
  });

  /// None with reduced motion.
  static Duration durationOf(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 250);

  @override
  State<FoldAway> createState() => _FoldAwayState();
}

class _FoldAwayState extends State<FoldAway> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, value: _target);
  late final _shownShare = CurvedAnimation(parent: _controller, curve: Curves.easeInOut);

  double get _target => widget.isUnfolded ? 1 : 0;

  @override
  void didUpdateWidget(FoldAway oldWidget) {
    super.didUpdateWidget(oldWidget);
    final isMoved = widget.isFoldable != oldWidget.isFoldable;
    if (isMoved || !widget.isFoldable) {
      _controller.value = _target;
    } else if (widget.isUnfolded != oldWidget.isUnfolded) {
      _controller.animateTo(_target, duration: FoldAway.durationOf(context));
    }
  }

  @override
  void dispose() {
    _shownShare.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _shownShare,
      builder: (context, child) {
        final share = _shownShare.value;
        return Visibility(
          visible: share > 0,
          maintainState: true,
          child: ClipRect(
            clipBehavior: share < 1 ? Clip.hardEdge : Clip.none,
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: share,
              child: IgnorePointer(ignoring: !widget.isUnfolded, child: child),
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}
