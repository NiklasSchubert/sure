import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import '../widgets/money_text.dart';
import '../widgets/sure_card.dart';
import '../widgets/sure_list_group.dart';
import 'app_look.dart';
import 'busy.dart';
import 'category_avatar.dart';
import 'text_width.dart';

/// Of a card between the edges of the page, which brings the gap above itself.
const pageCardMargin = EdgeInsets.fromLTRB(SureSpacing.xl, SureSpacing.md, SureSpacing.xl, 0);

/// Rows such as [ListTile]s on one rounded surface, as a sliver. With
/// [RowSection.builder] only the rows on screen are built.
class RowSection extends StatelessWidget {
  final String? title;
  final int _rowCount;
  final IndexedWidgetBuilder _rowBuilder;

  RowSection({super.key, this.title, required List<Widget> rows})
      : _rowCount = rows.length,
        _rowBuilder = ((_, index) => rows[index]);

  const RowSection.builder({
    super.key,
    this.title,
    required int rowCount,
    required IndexedWidgetBuilder rowBuilder,
  })  : _rowCount = rowCount,
        _rowBuilder = rowBuilder;

  @override
  Widget build(BuildContext context) {
    if (_rowCount == 0) return const SliverToBoxAdapter();

    final title = this.title;
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(
        SureSpacing.xl,
        title == null ? SureSpacing.md : 0,
        SureSpacing.xl,
        0,
      ),
      sliver: SliverMainAxisGroup(
        slivers: [
          if (title != null) SliverToBoxAdapter(child: SectionTitle(title)),
          _CardRows(
            count: _rowCount,
            rowBuilder: (context, index) => _RowTexts(child: _rowBuilder(context, index)),
          ),
        ],
      ),
    );
  }
}

/// Like [RowSection], among the slivers of a `SheetBody`. The rows keep the texts of a
/// plain [ListTile].
class SheetRows extends StatelessWidget {
  final int count;
  final IndexedWidgetBuilder rowBuilder;

  const SheetRows({super.key, required this.count, required this.rowBuilder});

  @override
  Widget build(BuildContext context) => SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: SureSpacing.xl),
        sliver: _CardRows(count: count, rowBuilder: rowBuilder),
      );
}

/// Rows on one card, each built as it comes into view. The card cuts their ink to its
/// corners.
class _CardRows extends StatelessWidget {
  final int count;
  final IndexedWidgetBuilder rowBuilder;

  const _CardRows({required this.count, required this.rowBuilder});

  @override
  Widget build(BuildContext context) {
    return DecoratedSliver(
      decoration: BoxDecoration(
        color: SureColors.of(context).palette.container,
        borderRadius: AppRadii.cardBorder,
      ),
      sliver: SliverList.builder(
        itemCount: count,
        itemBuilder: (context, index) {
          final isFirst = index == 0;
          final isLast = index == count - 1;
          return _RowSurface(
            corners: BorderRadius.vertical(
              top: isFirst ? AppRadii.cardBorder.topLeft : Radius.zero,
              bottom: isLast ? AppRadii.cardBorder.bottomLeft : Radius.zero,
            ),
            hasDividerAbove: !isFirst,
            child: rowBuilder(context, index),
          );
        },
      ),
    );
  }
}

/// Like [RowSection], for a few rows outside of a list of slivers.
class RowGroup extends StatelessWidget {
  static const _margin = EdgeInsets.symmetric(horizontal: SureSpacing.xl);

  final List<Widget> rows;

  const RowGroup({super.key, required this.rows});

  @override
  Widget build(BuildContext context) => SureListGroup(
        margin: _margin,
        children: [for (final row in rows) _RowSurface(child: _RowTexts(child: row))],
      );
}

/// Rows that show when their title is tapped.
class ExpandableRows extends StatelessWidget {
  final String title;
  final bool initiallyExpanded;
  final List<Widget> rows;

  const ExpandableRows({
    super.key,
    required this.title,
    this.initiallyExpanded = false,
    required this.rows,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: SureSpacing.xl),
      child: RowGroup(
        rows: [
          ExpansionTile(
            title: Text(title),
            initiallyExpanded: initiallyExpanded,
            // Its lines would run along the edge of the group
            shape: const Border(),
            collapsedShape: const Border(),
            children: [
              for (final row in rows)
                _RowSurface(hasDividerAbove: true, child: _RowTexts(child: row)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Gives the ink of a row a surface above the fill of its card.
class _RowSurface extends StatelessWidget {
  final BorderRadius corners;
  final bool hasDividerAbove;
  final Widget child;

  const _RowSurface({
    this.corners = BorderRadius.zero,
    this.hasDividerAbove = false,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (hasDividerAbove)
          Divider(
            height: 1,
            thickness: 1,
            indent: SureSpacing.xl,
            endIndent: SureSpacing.xl,
            color: SureColors.of(context).palette.borderSubdued,
          ),
        Material(
          type: MaterialType.transparency,
          borderRadius: corners,
          clipBehavior: corners == BorderRadius.zero ? Clip.none : Clip.antiAlias,
          child: child,
        ),
      ],
    );
  }
}

/// Gives the texts of a [ListTile] the style of a `SureListRow`.
class _RowTexts extends StatelessWidget {
  final Widget child;

  const _RowTexts({required this.child});

  @override
  Widget build(BuildContext context) {
    final palette = SureColors.of(context).palette;
    final textTheme = Theme.of(context).textTheme;
    return ListTileTheme.merge(
      titleTextStyle: textTheme.titleMedium?.copyWith(color: palette.textPrimary),
      subtitleTextStyle: textTheme.bodySmall?.copyWith(color: palette.textSecondary),
      child: child,
    );
  }
}

/// Above a list that is searched as one types. It keeps its text and the focus only as
/// a child of a box like a [Column], not of a sliver that other children come and go in.
class ListSearchField extends StatelessWidget {
  final String hint;
  final ValueChanged<String> onChanged;

  const ListSearchField({super.key, required this.hint, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SureSpacing.xl,
        SureSpacing.xl,
        SureSpacing.xl,
        SureSpacing.md,
      ),
      child: TextField(
        decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: hint),
        onChanged: onChanged,
      ),
    );
  }
}

/// Builds a row whose amount stands beside its texts, or below the name when a long
/// amount or large text would leave the name too little room.
class AmountPlacement extends StatelessWidget {
  static const _edgesAndGap = SureSpacing.xl * 3;
  static const _leastNameWidth = 80.0;

  final Widget name;
  final String amount;
  final TextStyle? amountStyle;

  /// What a checkbox or a menu takes of the width of the row.
  final double controlsWidth;

  /// Gets the title of the row, and the amount unless the title contains it.
  final Widget Function(BuildContext context, Widget title, Widget? amount) builder;

  const AmountPlacement({
    super.key,
    required this.name,
    required this.amount,
    required this.amountStyle,
    this.controlsWidth = 0,
    required this.builder,
  });

  @override
  Widget build(BuildContext context) {
    final amountText = Text(amount, style: amountStyle);
    return LayoutBuilder(
      builder: (context, constraints) {
        final textRoom = constraints.maxWidth - _edgesAndGap - controlsWidth;
        final nameRoom = textRoom - widthOnOneLine(context, amount, amountStyle);
        final leastNameRoom = MediaQuery.textScalerOf(context).scale(_leastNameWidth);
        if (nameRoom >= leastNameRoom) return builder(context, name, amountText);

        final title = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [name, amountText],
        );
        return builder(context, title, null);
      },
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String text;

  const SectionTitle(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: SureSpacing.xxxl, bottom: SureSpacing.md),
      child: Semantics(
        header: true,
        child: Text(text, style: Theme.of(context).textTheme.titleMedium),
      ),
    );
  }
}

/// The icon a row starts with.
class RowIcon extends StatelessWidget {
  static const _size = 40.0;

  final IconData icon;

  const RowIcon(this.icon, {super.key});

  @override
  Widget build(BuildContext context) {
    final palette = SureColors.of(context).palette;
    return Container(
      width: _size,
      height: _size,
      decoration: BoxDecoration(
        color: palette.surfaceInset,
        borderRadius: CategoryIconTile.borderRadiusFor(_size),
      ),
      child: Icon(icon, size: 22, color: palette.textPrimary),
    );
  }
}

/// Something to know about the content below, such as that it is outdated.
class PageNotice extends StatelessWidget {
  final IconData icon;
  final String text;

  /// Offers to load the content again when given.
  final Future<void> Function()? onRetry;

  const PageNotice({super.key, required this.icon, required this.text, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final palette = SureColors.of(context).palette;
    final onRetry = this.onRetry;
    return SureCard(
      margin: pageCardMargin,
      padding: EdgeInsets.fromLTRB(
        SureSpacing.xl,
        SureSpacing.lg,
        SureSpacing.xl,
        // The button brings room of its own
        onRetry == null ? SureSpacing.lg : 0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: palette.textSecondary),
              const SizedBox(width: SureSpacing.lg),
              Expanded(child: Text(text, style: TextStyle(color: palette.textSecondary))),
            ],
          ),
          if (onRetry != null)
            BusyAction(
              action: onRetry,
              builder: (context, retry) => TextButton(
                onPressed: retry,
                child: BusyLabel(
                  AppLocalizations.of(context).commonTryAgain,
                  isBusy: retry == null,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Takes the place of content that is not there.
class PageMessage extends StatelessWidget {
  final IconData icon;

  /// Subdued when missing.
  final Color? iconColor;
  final String title;
  final String? text;
  final Widget? action;

  const PageMessage({
    super.key,
    required this.icon,
    this.iconColor,
    required this.title,
    this.text,
    this.action,
  });

  PageMessage.failed({
    super.key,
    bool isOffline = false,
    required String message,
    required Future<void> Function() onRetry,
  })  : icon = isOffline ? Icons.cloud_off_outlined : Icons.error_outline,
        iconColor = null,
        title = message,
        text = null,
        action = RetryButton(onRetry: onRetry);

  @override
  Widget build(BuildContext context) {
    final palette = SureColors.of(context).palette;
    final textTheme = Theme.of(context).textTheme;
    final text = this.text;
    final action = this.action;
    return Padding(
      padding: const EdgeInsets.all(SureSpacing.huge),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 56, color: iconColor ?? palette.textSubdued),
          const SizedBox(height: SureSpacing.xl),
          Text(title, textAlign: TextAlign.center, style: textTheme.titleMedium),
          if (text != null) ...[
            const SizedBox(height: SureSpacing.md),
            Text(
              text,
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(color: palette.textSecondary),
            ),
          ],
          if (action != null) ...[const SizedBox(height: SureSpacing.xl), action],
        ],
      ),
    );
  }
}

/// Sums, one per currency, above the list they are of.
class TotalsCard extends StatelessWidget {
  final String label;
  final List<String> totals;
  final String emptyText;

  const TotalsCard({
    super.key,
    required this.label,
    required this.totals,
    required this.emptyText,
  });

  @override
  Widget build(BuildContext context) {
    final palette = SureColors.of(context).palette;
    final textTheme = Theme.of(context).textTheme;
    return SureCard(
      margin: pageCardMargin,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: textTheme.labelMedium?.copyWith(color: palette.textSecondary)),
          const SizedBox(height: SureSpacing.xs),
          if (totals.isEmpty) Text(emptyText, style: textTheme.titleLarge),
          for (final total in totals) Text(total, style: SureMoney.tabular(textTheme.titleLarge)),
        ],
      ),
    );
  }
}

/// The floating button of a page that names what it does, or only shows its icon when
/// large text would make it wider than the screen.
class PageActionButton extends StatelessWidget {
  /// Beside the text: the icon with its gap, the padding and the margin of the page.
  static const _spaceAroundText = 24.0 + 8 + 16 + 20 + SureSpacing.xl * 2;

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  const PageActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final labelWidth = widthOnOneLine(context, label, Theme.of(context).textTheme.labelLarge);
    final room = MediaQuery.sizeOf(context).width - MediaQuery.paddingOf(context).horizontal;
    final hasRoomForLabel = labelWidth + _spaceAroundText <= room;
    if (!hasRoomForLabel) {
      return FloatingActionButton(onPressed: onPressed, tooltip: label, child: Icon(icon));
    }
    return FloatingActionButton.extended(
      onPressed: onPressed,
      icon: Icon(icon),
      label: Text(label),
    );
  }
}
