import 'package:flutter/material.dart';

import '../theme/sure_spacing.dart';

class RowChip {
  final String id;
  final String label;
  final bool isSelected;

  /// Null while the choice cannot be changed.
  final ValueChanged<bool>? onSelected;

  const RowChip({
    required this.id,
    required this.label,
    required this.isSelected,
    required this.onSelected,
  });
}

/// Choices in one row that scrolls sideways to the selected one.
class ChipRow extends StatelessWidget {
  final EdgeInsets padding;
  final List<RowChip> chips;

  const ChipRow({super.key, this.padding = EdgeInsets.zero, required this.chips});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: padding,
      child: Row(
        spacing: SureSpacing.md,
        children: [
          for (final chip in chips)
            _InViewWhenSelected(
              key: ValueKey(chip.id),
              isSelected: chip.isSelected,
              child: ChoiceChip(
                label: Text(chip.label),
                selected: chip.isSelected,
                onSelected: chip.onSelected,
              ),
            ),
        ],
      ),
    );
  }
}

/// Scrolls the row to [child] once that is selected.
class _InViewWhenSelected extends StatefulWidget {
  final bool isSelected;
  final Widget child;

  const _InViewWhenSelected({super.key, required this.isSelected, required this.child});

  @override
  State<_InViewWhenSelected> createState() => _InViewWhenSelectedState();
}

class _InViewWhenSelectedState extends State<_InViewWhenSelected> {
  @override
  void initState() {
    super.initState();
    if (widget.isSelected) _scrollIntoView();
  }

  @override
  void didUpdateWidget(_InViewWhenSelected oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isSelected && !oldWidget.isSelected) _scrollIntoView();
  }

  void _scrollIntoView() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final chip = context.findRenderObject();
      if (chip == null) return;
      // Not Scrollable.ensureVisible, which would scroll the page as well
      final row = Scrollable.of(context).position;
      row.ensureVisible(chip, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
      row.ensureVisible(chip, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
