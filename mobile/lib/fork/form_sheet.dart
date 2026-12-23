import 'dart:math';

import 'package:flutter/material.dart';

/// A modal bottom sheet for something the user types. Dragging the stock sheet
/// down closes it past any [PopScope]; this one asks it first.
///
/// Without [hasSurface] the content brings its own background, and no handle is
/// shown.
Future<T?> showFormSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool useSafeArea = false,
  bool hasSurface = true,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    enableDrag: false,
    showDragHandle: false,
    useSafeArea: useSafeArea,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (context) => _DraggableSheet(
      child: hasSurface ? _SheetSurface(child: builder(context)) : builder(context),
    ),
  );
}

class _DraggableSheet extends StatefulWidget {
  final Widget child;

  const _DraggableSheet({required this.child});

  @override
  State<_DraggableSheet> createState() => _DraggableSheetState();
}

class _DraggableSheetState extends State<_DraggableSheet> with SingleTickerProviderStateMixin {
  // As in the stock sheet
  static const _closingVelocity = 700.0;
  static const _closingShare = 0.5;
  static const _returnDuration = Duration(milliseconds: 200);

  late final _draggedBy = AnimationController.unbounded(vsync: this);

  @override
  void dispose() {
    _draggedBy.dispose();
    super.dispose();
  }

  void _drag(DragUpdateDetails details) =>
      _draggedBy.value = max(0, _draggedBy.value + (details.primaryDelta ?? 0));

  void _endDrag(DragEndDetails details) {
    final height = context.size?.height ?? double.infinity;
    final isFlungDown = (details.primaryVelocity ?? 0) > _closingVelocity;
    final isDraggedFar = _draggedBy.value > height * _closingShare;
    if (isFlungDown || isDraggedFar) {
      _close(onRefused: _return);
    } else {
      _return();
    }
  }

  void _return() =>
      _draggedBy.animateTo(0, duration: _returnDuration, curve: Curves.easeOut);

  Future<void> _close({required VoidCallback onRefused}) async {
    final route = ModalRoute.of(context);
    // Otherwise this would close what is open on top of the sheet
    if (route == null || !route.isCurrent) return;
    await Navigator.of(context).maybePop();
    if (mounted && route.isActive) onRefused();
  }

  bool _closeWhenShrunk(DraggableScrollableNotification notification) {
    final isShrunk = notification.extent == notification.minExtent;
    if (isShrunk && notification.shouldCloseOnMinExtent) {
      final sheet = notification.context;
      _close(
        onRefused: () {
          if (sheet.mounted) DraggableScrollableActuator.reset(sheet);
        },
      );
    }
    // Hides it from the stock sheet, which would close at once
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _draggedBy,
      builder: (_, child) =>
          Transform.translate(offset: Offset(0, _draggedBy.value), child: child),
      child: GestureDetector(
        excludeFromSemantics: true,
        onVerticalDragUpdate: _drag,
        onVerticalDragEnd: _endDrag,
        child: DraggableScrollableActuator(
          child: NotificationListener<DraggableScrollableNotification>(
            onNotification: _closeWhenShrunk,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Looks like the stock sheet with a drag handle.
class _SheetSurface extends StatelessWidget {
  static const _defaultShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
  );
  static const _defaultHandleSize = Size(32, 4);

  final Widget child;

  const _SheetSurface({required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final sheetTheme = theme.bottomSheetTheme;
    final handleSize = sheetTheme.dragHandleSize ?? _defaultHandleSize;

    return Material(
      color: sheetTheme.modalBackgroundColor ??
          sheetTheme.backgroundColor ??
          colors.surfaceContainerLow,
      shape: sheetTheme.shape ?? _defaultShape,
      clipBehavior: sheetTheme.clipBehavior ?? Clip.none,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
            container: true,
            button: true,
            onTap: () => Navigator.of(context).maybePop(),
            child: SizedBox(
              height: kMinInteractiveDimension,
              child: Center(
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: sheetTheme.dragHandleColor ?? colors.onSurfaceVariant,
                    shape: const StadiumBorder(),
                  ),
                  child: SizedBox.fromSize(size: handleSize),
                ),
              ),
            ),
          ),
          Flexible(child: child),
        ],
      ),
    );
  }
}
