import 'package:flutter/material.dart';

import 'category_avatar.dart';
import 'category_colors.dart';
import 'strings/category_management_strings.dart';
import 'system_bar_inset.dart';

/// The icons the web offers for categories, all bundled with the app.
const categoryIcons = [
  'ambulance', 'apple', 'award', 'baby', 'badge-dollar-sign', 'banknote',
  'barcode', 'bar-chart-3', 'bath', 'battery', 'bed-single', 'beer', 'bike',
  'bluetooth', 'bone', 'book', 'book-open', 'briefcase', 'building', 'bus',
  'cake', 'calculator', 'calendar-heart', 'calendar-range', 'camera', 'car',
  'cat', 'chart-line', 'circle-dollar-sign', 'circle-parking', 'coffee',
  'coins', 'compass', 'cookie', 'cooking-pot', 'credit-card', 'dices', 'dog',
  'drama', 'drill', 'droplet', 'drum', 'dumbbell', 'film', 'flame', 'flower',
  'flower-2', 'fuel', 'gamepad-2', 'gem', 'gift', 'glasses', 'globe',
  'graduation-cap', 'hammer', 'hand-heart', 'hand-helping', 'heart-handshake',
  'handshake', 'headphones', 'heart', 'heart-pulse', 'home', 'hotel', 'house',
  'ice-cream-cone', 'key', 'landmark', 'laptop', 'leaf', 'lightbulb',
  'luggage', 'mail', 'map-pin', 'martini', 'mic', 'monitor', 'moon', 'music',
  'package', 'palette', 'party-popper', 'paw-print', 'pen', 'pencil',
  'percent', 'phone', 'pie-chart', 'piggy-bank', 'pill', 'pizza', 'plane',
  'plug', 'popcorn', 'power', 'printer', 'puzzle', 'receipt', 'receipt-text',
  'ribbon', 'scale', 'scissors', 'settings', 'shield', 'shield-plus', 'shirt',
  'shopping-bag', 'shopping-basket', 'shopping-cart', 'smartphone',
  'sparkles', 'sprout', 'stethoscope', 'store', 'sun', 'tablet-smartphone',
  'tag', 'target', 'tent', 'thermometer', 'ticket', 'train', 'trees',
  'tree-palm', 'trending-up', 'trophy', 'truck', 'tv', 'umbrella', 'undo-2',
  'unplug', 'users', 'utensils', 'video', 'wallet', 'wallet-cards', 'waves',
  'wifi', 'wine', 'wrench', 'zap',
];

/// Completes with null when the sheet is dismissed without a choice.
Future<String?> showCategoryIconPicker(BuildContext context, {String? selected}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _CategoryIconSheet(selected: selected),
  );
}

class _CategoryIconSheet extends StatelessWidget {
  static const _tileExtent = 72.0;

  final String? selected;

  const _CategoryIconSheet({required this.selected});

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height * 0.6;

    return SizedBox(
      height: height,
      child: Column(
        children: [
          Text(
            CategoryManagementStrings.of(context).chooseIcon,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(16).aboveSystemBar(context),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: _tileExtent,
              ),
              itemCount: categoryIcons.length,
              itemBuilder: (context, index) {
                final name = categoryIcons[index];
                return Center(
                  child: _IconChoice(
                    name: name,
                    isSelected: name == selected,
                    onTap: () => Navigator.of(context).pop(name),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _IconChoice extends StatelessWidget {
  static const _tileSize = 50.0;
  static const _ringWidth = 3.0;
  static const _ringGap = 2.0;
  static const _size = _tileSize + 2 * (_ringWidth + _ringGap);
  static const _inkOpacity = 0.3;

  final String name;
  final bool isSelected;
  final VoidCallback onTap;

  const _IconChoice({
    required this.name,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.colorScheme.primary;
    final borderRadius = CategoryIconTile.borderRadiusFor(_size);
    final ring = Border.all(color: accent, width: _ringWidth);
    final ink = categoryTone(accent, theme.brightness).withValues(alpha: _inkOpacity);

    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: isSelected,
        child: Tooltip(
          message: name,
          child: Container(
            width: _size,
            height: _size,
            foregroundDecoration: BoxDecoration(
              borderRadius: borderRadius,
              border: isSelected ? ring : null,
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                // The neutral tile has the same grey as parts of some icons
                CategoryIconTile(iconName: name, color: accent, size: _tileSize),
                // Above the tile, which would hide the ink
                Positioned.fill(
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      borderRadius: borderRadius,
                      overlayColor: WidgetStatePropertyAll(ink),
                      onTap: onTap,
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
