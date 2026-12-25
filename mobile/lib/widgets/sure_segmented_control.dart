import 'package:flutter/material.dart';

import '../fork/app_look.dart';
import '../fork/ink_above.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import '../theme/sure_tokens.dart';

const _trackPadding = 3.0;
const _segmentBorder =
    BorderRadius.all(Radius.circular(AppRadii.control - _trackPadding));

/// One segment of a [SureSegmentedControl].
class SureSegment<T> {
  const SureSegment({required this.value, required this.label, this.icon});

  final T value;
  final String label;

  /// Optional leading icon (e.g. an [Icon] or [SureIcon]); tinted to match the
  /// segment's selected/unselected label color.
  final Widget? icon;
}

/// Sure design-system segmented control — a tokenized single-select toggle
/// mirroring the web DS `segmented-control`: an inset track holding equal-width
/// segments, where the selected segment is filled with the accent and unselected
/// segments are flat `textSecondary` labels.
///
/// Colors resolve from the active [SureColors] palette, so they follow the accent
/// and the brightness. Expects a bounded width — the segments share it equally.
///
/// ```dart
/// SureSegmentedControl<String>(
///   selected: nature,
///   onChanged: (v) => setState(() => nature = v),
///   segments: const [
///     SureSegment(value: 'expense', label: 'Expense', icon: Icon(Icons.arrow_downward)),
///     SureSegment(value: 'income', label: 'Income', icon: Icon(Icons.arrow_upward)),
///   ],
/// )
/// ```
class SureSegmentedControl<T> extends StatelessWidget {
  const SureSegmentedControl({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
  });

  final List<SureSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    // Selection is value-based (segment.value == selected), so duplicate values
    // would render multiple segments as selected at once. Guard in debug builds
    // (a const constructor can't host this non-constant check).
    assert(
      segments.map((s) => s.value).toSet().length == segments.length,
      'SureSegmentedControl requires unique segment values.',
    );
    final palette = SureColors.of(context).palette;
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: _trackPadding),
      decoration: BoxDecoration(
        color: palette.surfaceInset,
        borderRadius: AppRadii.controlBorder,
      ),
      child: Row(
        children: [
          for (final segment in segments)
            Expanded(
              child: _Segment<T>(
                segment: segment,
                selected: segment.value == selected,
                palette: palette,
                textStyle: theme.textTheme.labelLarge,
                onTap: () => onChanged(segment.value),
              ),
            ),
        ],
      ),
    );
  }
}

class _Segment<T> extends StatefulWidget {
  const _Segment({
    required this.segment,
    required this.selected,
    required this.palette,
    required this.textStyle,
    required this.onTap,
  });

  final SureSegment<T> segment;
  final bool selected;
  final SureTokenPalette palette;
  final TextStyle? textStyle;
  final VoidCallback onTap;

  @override
  State<_Segment<T>> createState() => _SegmentState<T>();
}

class _SegmentState<T> extends State<_Segment<T>> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final palette = widget.palette;
    final selected = widget.selected;
    final fg = selected ? palette.textInverse : palette.textSecondary;

    return Semantics(
      button: true,
      selected: selected,
      // FocusableActionDetector makes each segment keyboard/switch focusable and
      // Enter/Space-activatable (parity with the Material SegmentedButton it
      // replaces), mirroring SureButton.
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap();
              return null;
            },
          ),
        },
        child: InkAbove(
          onTap: widget.onTap,
          canRequestFocus: false,
          inkColor: fg.withValues(alpha: InkAbove.inkOpacity),
          margin: const EdgeInsets.symmetric(vertical: _trackPadding),
          borderRadius: _segmentBorder,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOut,
            constraints: const BoxConstraints(
              minHeight: kMinInteractiveDimension - 2 * _trackPadding,
            ),
            padding: const EdgeInsets.symmetric(
              vertical: SureSpacing.md,
              horizontal: SureSpacing.md,
            ),
            decoration: BoxDecoration(
              color: selected ? palette.buttonPrimary : const Color(0x00000000),
              borderRadius: _segmentBorder,
            ),
            foregroundDecoration:
                _focused ? focusRing(palette.focusRing, _segmentBorder) : null,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (widget.segment.icon != null) ...[
                  IconTheme.merge(
                    data: IconThemeData(color: fg, size: 18),
                    child: widget.segment.icon!,
                  ),
                  const SizedBox(width: SureSpacing.sm),
                ],
                Flexible(
                  child: Text(
                    widget.segment.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: widget.textStyle?.copyWith(
                      color: fg,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
