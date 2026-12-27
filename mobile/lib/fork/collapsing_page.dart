import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme/sure_spacing.dart';
import 'sync_status.dart';
import 'system_bar_inset.dart';

/// A page under a large header that shrinks to a bar while its content scrolls.
///
/// The content is made of slivers. [PageList] takes the children of a former
/// `ListView`, [PageFill] centers a spinner or a message in the room that is left.
/// The page keeps its content clear of the system's bars, of a cutout at the side
/// and of its [floatingActionButton], so the content adds no space for them.
class CollapsingPage extends StatelessWidget {
  final String title;
  final List<Widget> actions;

  /// For a page that is no route of its own. A route gets its back button anyway.
  final VoidCallback? onBack;

  /// Stays in place under the header, for a banner or a progress bar.
  final Widget? belowHeader;

  /// Null while there is nothing to pull down for.
  final RefreshCallback? onRefresh;
  final List<Widget> slivers;
  final Widget? floatingActionButton;

  /// Stays below the content and above the keyboard, for the button of a form.
  final Widget? bottomBar;

  const CollapsingPage({
    super.key,
    required this.title,
    this.actions = const [],
    this.onBack,
    this.belowHeader,
    this.onRefresh,
    required this.slivers,
    this.floatingActionButton,
    this.bottomBar,
  });

  @override
  Widget build(BuildContext context) {
    final headerHeights = _HeaderHeights.of(context);
    final pageColor = Theme.of(context).scaffoldBackgroundColor;
    final bar = bottomBar;
    return Scaffold(
      floatingActionButton: floatingActionButton,
      bottomNavigationBar: bar == null ? null : _AboveKeyboard(child: bar),
      // Below the Scaffold, which takes the insets away that its bars cover
      body: Builder(
        builder: (context) {
          final insets = MediaQuery.paddingOf(context);
          final buttonSpace = floatingActionButton == null ? 0.0 : floatingButtonClearance;
          final bottomSpace = insets.bottom + buttonSpace;
          final refresh = onRefresh;
          final sideInsets = EdgeInsets.only(left: insets.left, right: insets.right);
          Widget withoutInsets({required Widget child}) => MediaQuery.removePadding(
                context: context,
                removeLeft: true,
                removeTop: true,
                removeRight: true,
                removeBottom: true,
                child: child,
              );
          return RefreshIndicator(
            edgeOffset: insets.top + headerHeights.expanded,
            onRefresh: refresh ?? () async {},
            // Leaving the indicator out instead would lose the scroll position
            notificationPredicate: (notification) =>
                refresh != null && defaultScrollNotificationPredicate(notification),
            child: _BottomSpace(
              height: bottomSpace,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  _CollapsingHeader(
                    title: title,
                    actions: actions,
                    onBack: onBack,
                    heights: headerHeights,
                  ),
                  PinnedHeaderSliver(
                    child: ColoredBox(
                      color: pageColor,
                      child: Padding(
                        padding: sideInsets,
                        child: withoutInsets(child: belowHeader ?? const SizedBox.shrink()),
                      ),
                    ),
                  ),
                  for (final sliver in slivers)
                    SliverPadding(
                      // Wrapped, as a GlobalKey must not be used twice
                      key: sliver.key == null ? null : ValueKey(sliver.key),
                      padding: sideInsets,
                      sliver: withoutInsets(child: sliver),
                    ),
                  SliverToBoxAdapter(child: SizedBox(height: bottomSpace)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A [Scaffold] leaves its bottom bar behind the keyboard.
class _AboveKeyboard extends StatelessWidget {
  final Widget child;

  const _AboveKeyboard({required this.child});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: MediaQuery.removeViewInsets(
        context: context,
        removeBottom: true,
        child: SafeArea(top: false, child: child),
      ),
    );
  }
}

/// The children of a former `ListView`. Like there, those far out of sight are not
/// mounted, so a form would not validate them: put its fields into a `Column` in a
/// `SliverToBoxAdapter`. For a long list use `SliverList.builder`.
class PageList extends StatelessWidget {
  final EdgeInsetsGeometry padding;
  final List<Widget> children;

  const PageList({super.key, this.padding = EdgeInsets.zero, required this.children});

  @override
  Widget build(BuildContext context) =>
      SliverPadding(padding: padding, sliver: SliverList.list(children: children));
}

/// Ends a page whose last sliver is a card, which would touch the edge otherwise. A
/// page with a floating button has that room already.
class PageEndGap extends StatelessWidget {
  const PageEndGap({super.key});

  @override
  Widget build(BuildContext context) =>
      const SliverToBoxAdapter(child: SizedBox(height: SureSpacing.huge));
}

/// Centers [child] in the room below the header, and scrolls if it needs more.
class PageFill extends StatelessWidget {
  final Widget child;

  const PageFill({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final bottomSpace = _BottomSpace.of(context);
    return SliverLayoutBuilder(
      builder: (_, constraints) {
        final room = constraints.viewportMainAxisExtent -
            constraints.precedingScrollExtent -
            bottomSpace;
        return SliverToBoxAdapter(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: max(0, room)),
            child: Center(child: child),
          ),
        );
      },
    );
  }
}

/// What the page leaves free below its content.
class _BottomSpace extends InheritedWidget {
  final double height;

  const _BottomSpace({required this.height, required super.child});

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_BottomSpace>()?.height ?? 0;

  @override
  bool updateShouldNotify(_BottomSpace oldWidget) => height != oldWidget.height;
}

double _mix(double from, double to, double share) => from + (to - from) * share;

/// Without the status bar above it.
@immutable
class _HeaderHeights {
  static const _bar = 56.0;
  static const _iconSize = 24.0;

  static const _compact = 110.0;
  static const _large = 200.0;
  static const _shortScreen = 700.0;
  static const _tallScreen = 855.0;

  static const _largeTextScale = 1.3;

  static const _compactTitleScale = 1.15;
  static const _largeTitleScale = 1.5;

  /// Material's limit for the title of an app bar.
  static const maxTextScale = 1.34;

  final double collapsed;
  final double expanded;

  /// How much larger the title is in the open header than in the bar.
  final double titleScale;

  const _HeaderHeights({
    required this.collapsed,
    required this.expanded,
    required this.titleScale,
  });

  factory _HeaderHeights.of(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final textScaler =
        MediaQuery.textScalerOf(context).clamp(maxScaleFactor: maxTextScale);
    double lineHeight(TextStyle? style) =>
        textScaler.scale(style?.fontSize ?? 0) * (style?.height ?? 1);

    final isLargeText = textScaler.scale(1) >= _largeTextScale;
    final tallness = isLargeText ? 0.0 : _tallnessOf(MediaQuery.sizeOf(context).height);
    final titleScale = _mix(_compactTitleScale, _largeTitleScale, tallness);

    final titleHeight = lineHeight(textTheme.titleLarge);
    final statusHeight = lineHeight(textTheme.labelSmall);
    final collapsed = max(_bar, titleHeight + statusHeight);
    final iconsBottom = (collapsed + _iconSize) / 2;
    final roomForTitle =
        iconsBottom + titleHeight * titleScale + statusHeight + _HeaderLayout.titleBottom;
    return _HeaderHeights(
      collapsed: collapsed,
      expanded: max(_mix(_compact, _large, tallness), roomForTitle),
      titleScale: titleScale,
    );
  }

  static double _tallnessOf(double screenHeight) =>
      clampDouble((screenHeight - _shortScreen) / (_tallScreen - _shortScreen), 0, 1);
}

class _CollapsingHeader extends StatelessWidget {
  final String title;
  final List<Widget> actions;
  final VoidCallback? onBack;
  final _HeaderHeights heights;

  const _CollapsingHeader({
    required this.title,
    required this.actions,
    required this.onBack,
    required this.heights,
  });

  @override
  Widget build(BuildContext context) {
    return SliverAppBar(
      pinned: true,
      automaticallyImplyLeading: false,
      // The title says so itself, or the buttons would count as headings too
      excludeHeaderSemantics: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      scrolledUnderElevation: 0,
      toolbarHeight: heights.collapsed,
      expandedHeight: heights.expanded,
      flexibleSpace: _HeaderContent(
        title: title,
        actions: actions,
        backButton: _backButton(context),
        heights: heights,
      ),
    );
  }

  Widget? _backButton(BuildContext context) {
    if (onBack != null) return BackButton(onPressed: onBack);

    final route = ModalRoute.of(context);
    final canLeave = route?.impliesAppBarDismissal ?? false;
    if (!canLeave) return null;
    final isDialog = route is PageRoute<dynamic> && route.fullscreenDialog;
    return isDialog ? const CloseButton() : const BackButton();
  }
}

class _HeaderContent extends StatelessWidget {
  final String title;
  final List<Widget> actions;
  final Widget? backButton;
  final _HeaderHeights heights;

  const _HeaderContent({
    required this.title,
    required this.actions,
    required this.backButton,
    required this.heights,
  });

  static double _collapsedShareOf(BuildContext context) {
    final space = context.dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    if (space == null) return 0;
    final way = space.maxExtent - space.minExtent;
    return clampDouble((space.maxExtent - space.currentExtent) / way, 0, 1);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final collapsedShare = _collapsedShareOf(context);
    return ColoredBox(
      color: Color.lerp(
        theme.scaffoldBackgroundColor,
        theme.colorScheme.secondaryContainer,
        collapsedShare,
      )!,
      child: SafeArea(
        bottom: false,
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: _HeaderHeights.maxTextScale,
          child: CustomMultiChildLayout(
            delegate: _HeaderLayout(
              collapsedShare: collapsedShare,
              barHeight: heights.collapsed,
            ),
            children: [
              if (backButton case final backButton?) _slot(_HeaderSlot.backButton, backButton),
              _slot(
                _HeaderSlot.title,
                _HeaderTitle(title: title, scale: _mix(heights.titleScale, 1, collapsedShare)),
              ),
              _slot(
                _HeaderSlot.actions,
                // Ink of the bar's own Material would lie behind the color above
                Material(
                  type: MaterialType.transparency,
                  child: Row(mainAxisSize: MainAxisSize.min, children: actions),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// In the order a screen reader goes through them. By their place, the title would
/// come last while the header is open.
enum _HeaderSlot { backButton, title, actions }

Widget _slot(_HeaderSlot slot, Widget child) => LayoutId(
      id: slot,
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        sortKey: OrdinalSortKey(slot.index.toDouble()),
        child: child,
      ),
    );

class _HeaderTitle extends StatelessWidget {
  final String title;
  final double scale;

  const _HeaderTitle({required this.title, required this.scale});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isApple = switch (theme.platform) {
      TargetPlatform.iOS || TargetPlatform.macOS => true,
      _ => false,
    };
    final status = watchSyncStatusText(context);
    return Semantics(
      header: true,
      namesRoute: isApple ? null : true,
      child: DefaultTextStyle(
        style: theme.textTheme.titleLarge ?? const TextStyle(),
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _ScaledToFit(maxScale: scale, child: Text(title)),
            if (status != null) SyncStatusLine(status),
          ],
        ),
      ),
    );
  }
}

/// Draws a line of text as large as the width allows, up to [maxScale]. It is only
/// cut off when it does not fit at the smallest scale either.
class _ScaledToFit extends SingleChildRenderObjectWidget {
  final double maxScale;

  const _ScaledToFit({required this.maxScale, required super.child});

  @override
  _RenderScaledToFit createRenderObject(BuildContext context) => _RenderScaledToFit(maxScale);

  @override
  void updateRenderObject(BuildContext context, _RenderScaledToFit renderObject) =>
      renderObject.maxScale = maxScale;
}

class _RenderScaledToFit extends RenderProxyBox {
  static const _minScale = 0.8;

  double _maxScale;
  double _scale = 1;

  _RenderScaledToFit(this._maxScale);

  set maxScale(double maxScale) {
    if (maxScale == _maxScale) return;
    _maxScale = maxScale;
    markNeedsLayout();
  }

  Matrix4 get _transform => Matrix4.diagonal3Values(_scale, _scale, 1);

  @override
  void performLayout() {
    final text = child;
    if (text == null) {
      size = constraints.smallest;
      return;
    }
    text.layout(BoxConstraints(maxWidth: constraints.maxWidth / _minScale), parentUsesSize: true);
    final widthScale = text.size.width == 0 ? _maxScale : constraints.maxWidth / text.size.width;
    _scale = clampDouble(widthScale, _minScale, _maxScale);
    size = constraints.constrain(text.size * _scale);
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) => transform.multiply(_transform);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintTransform(
        transform: _transform,
        position: position,
        hitTest: (result, position) => super.hitTestChildren(result, position: position),
      );

  @override
  void paint(PaintingContext context, Offset offset) {
    layer = context.pushTransform(
      needsCompositing,
      offset,
      _transform,
      super.paint,
      oldLayer: layer as TransformLayer?,
    );
  }
}

/// Moves the title from the bottom of the open header to its place between the
/// buttons of the bar.
class _HeaderLayout extends MultiChildLayoutDelegate {
  static const titleBottom = 10.0;

  static const _backButtonWidth = 56.0;
  static const _actionsEnd = 4.0;

  final double collapsedShare;
  final double barHeight;

  _HeaderLayout({required this.collapsedShare, required this.barHeight});

  double _whileCollapsing(double expanded, double collapsed) =>
      _mix(expanded, collapsed, collapsedShare);

  @override
  void performLayout(Size size) {
    final bar = BoxConstraints.loose(Size(size.width, barHeight));
    double centeredInBar(double height) => (barHeight - height) / 2;

    final hasBackButton = hasChild(_HeaderSlot.backButton);
    if (hasBackButton) {
      final button = layoutChild(_HeaderSlot.backButton, bar);
      final left = (_backButtonWidth - button.width) / 2;
      positionChild(_HeaderSlot.backButton, Offset(left, centeredInBar(button.height)));
    }

    final actions = layoutChild(_HeaderSlot.actions, bar);
    final actionsLeft = size.width - actions.width - _actionsEnd;
    positionChild(_HeaderSlot.actions, Offset(actionsLeft, centeredInBar(actions.height)));

    final leftInBar = hasBackButton ? _backButtonWidth + SureSpacing.xl : SureSpacing.xl;
    final left = _whileCollapsing(SureSpacing.xl, leftInBar);
    // Out of the way of the actions before it reaches their height
    final right = _mix(
      size.width - SureSpacing.xl,
      min(actionsLeft, size.width - SureSpacing.xl),
      min(1, collapsedShare * 2),
    );
    final title = layoutChild(
      _HeaderSlot.title,
      BoxConstraints(maxWidth: max(0, right - left)),
    );
    final bottom = _whileCollapsing(titleBottom, centeredInBar(title.height));
    positionChild(_HeaderSlot.title, Offset(left, size.height - bottom - title.height));
  }

  @override
  bool shouldRelayout(_HeaderLayout oldDelegate) =>
      collapsedShare != oldDelegate.collapsedShare ||
      barHeight != oldDelegate.barHeight;
}
