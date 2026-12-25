import 'package:flutter/material.dart';

import '../fork/app_look.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';

/// Sure design-system card — a content surface set off from the page by its
/// tinted fill.
///
/// Colors resolve from the active [SureColors] palette, so they follow the accent
/// and the brightness. When [onTap] is provided the whole card is tappable, with a
/// flat ink response clipped to the card's radius.
class SureCard extends StatelessWidget {
  const SureCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(SureSpacing.xl),
    this.margin,
    this.onTap,
    this.elevated = true,
  });

  final Widget child;

  /// Inner padding around [child].
  final EdgeInsetsGeometry padding;

  /// Outer spacing around the card (e.g. separation in a list).
  final EdgeInsetsGeometry? margin;

  /// When non-null, the card is tappable.
  final VoidCallback? onTap;

  /// Set false for a card that may lie on another card. It has the same fill and
  /// a hairline border, which sets it off from any surface.
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final palette = SureColors.of(context).palette;
    const radius = AppRadii.cardBorder;

    final padded = Padding(padding: padding, child: child);
    // Material(transparency) gives an InkWell, also one within the child, a
    // surface to paint on without covering the card's background.
    final content = Material(
      type: MaterialType.transparency,
      child: onTap == null
          ? padded
          : InkWell(onTap: onTap, borderRadius: radius, child: padded),
    );

    return Container(
      margin: margin,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: palette.container,
        borderRadius: radius,
        border: elevated ? null : Border.all(color: palette.borderSecondary),
      ),
      child: content,
    );
  }
}
