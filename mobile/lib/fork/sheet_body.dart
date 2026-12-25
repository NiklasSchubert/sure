import 'package:flutter/material.dart';

import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import 'app_look.dart';

/// What a bottom sheet shows: a large title and below it the content, which
/// scrolls with it when there is not enough room. Keeps clear of the keyboard
/// and of the system's bar.
class SheetBody extends StatelessWidget {
  static const _maxHeightShare = 0.85;
  // With text of the normal size
  static const _minHeightWithFooter = 240.0;

  final String title;

  /// Below the title. All of them stay mounted, as fields that are validated
  /// have to be.
  final List<Widget> children;

  /// After [children], for a list or grid that is built as it comes into view.
  final List<Widget> slivers;

  /// Stays in view below the content, unless the keyboard leaves too little room.
  final Widget? footer;

  /// For content that comes and goes, so that the sheet keeps its height.
  final bool fillsHeight;

  const SheetBody({
    super.key,
    required this.title,
    this.children = const [],
    this.slivers = const [],
    this.footer,
    this.fillsHeight = false,
  });

  @override
  Widget build(BuildContext context) {
    final minHeightWithFooter = MediaQuery.textScalerOf(context).scale(_minHeightWithFooter);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * _maxHeightShare,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final footer = this.footer;
            final hasRoomForFooter = constraints.maxHeight >= minHeightWithFooter;
            final bar = footer == null ? null : _footerBar(footer);
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  fit: fillsHeight ? FlexFit.tight : FlexFit.loose,
                  child: _content(context, bottom: hasRoomForFooter ? null : bar),
                ),
                if (bar != null && hasRoomForFooter) bar,
              ],
            );
          },
        ),
      ),
    );
  }

  static Widget _footerBar(Widget footer) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            SureSpacing.xl,
            SureSpacing.md,
            SureSpacing.xl,
            SureSpacing.xl,
          ),
          child: footer,
        ),
      );

  Widget _content(BuildContext context, {required Widget? bottom}) {
    final systemBar = MediaQuery.paddingOf(context).bottom;
    final spaceBelowContent = footer == null ? SureSpacing.xl + systemBar : SureSpacing.md;
    final spaceAboveSlivers = children.isEmpty || slivers.isEmpty ? 0.0 : SureSpacing.xl;

    return CustomScrollView(
      shrinkWrap: !fillsHeight,
      // Otherwise it takes the drag that closes the sheet even when there is
      // nothing to scroll
      primary: false,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(SureSpacing.xl, 0, SureSpacing.xl, spaceAboveSlivers),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [_Title(title), ...children],
            ),
          ),
        ),
        ...slivers,
        SliverToBoxAdapter(child: SizedBox(height: spaceBelowContent)),
        if (bottom != null) SliverToBoxAdapter(child: bottom),
      ],
    );
  }
}

class _Title extends StatelessWidget {
  final String title;

  const _Title(this.title);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: SureSpacing.lg),
      child: Semantics(
        header: true,
        child: Text(title, style: AppTitles.ofSheet(context, title)),
      ),
    );
  }
}

/// Two buttons for the footer of a [SheetBody]. They share a line, or lie below
/// each other when a text needs more than its half.
class SheetButtons extends StatelessWidget {
  static const _gap = SureSpacing.lg;

  final List<Widget> children;

  const SheetButtons({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (_, constraints) {
        final half = ((constraints.maxWidth - _gap) / 2).floorToDouble();
        return OverflowBar(
          alignment: MainAxisAlignment.spaceBetween,
          overflowAlignment: OverflowBarAlignment.center,
          spacing: _gap,
          overflowSpacing: SureSpacing.md,
          children: [
            for (final button in children)
              ConstrainedBox(constraints: BoxConstraints(minWidth: half), child: button),
          ],
        );
      },
    );
  }
}

/// Rows on one card among the slivers of a [SheetBody], each built as it comes
/// into view. The card cuts their ink to its corners.
class SheetRows extends StatelessWidget {
  static const _corner = Radius.circular(AppRadii.card);

  final int count;
  final IndexedWidgetBuilder rowBuilder;

  const SheetRows({super.key, required this.count, required this.rowBuilder});

  @override
  Widget build(BuildContext context) {
    final palette = SureColors.of(context).palette;

    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: SureSpacing.xl),
      sliver: SliverList.builder(
        itemCount: count,
        itemBuilder: (context, index) {
          final isFirst = index == 0;
          final isLast = index == count - 1;
          return Material(
            color: palette.container,
            clipBehavior: Clip.antiAlias,
            borderRadius: BorderRadius.vertical(
              top: isFirst ? _corner : Radius.zero,
              bottom: isLast ? _corner : Radius.zero,
            ),
            child: Column(
              children: [
                if (!isFirst)
                  Divider(
                    height: 1,
                    thickness: 1,
                    indent: SureSpacing.xl,
                    endIndent: SureSpacing.xl,
                    color: palette.borderSubdued,
                  ),
                rowBuilder(context, index),
              ],
            ),
          );
        },
      ),
    );
  }
}
