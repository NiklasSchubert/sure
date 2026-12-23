import 'package:flutter/material.dart';

import '../widgets/sure_icon.dart';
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
  static const _tileExtent = 56.0;

  final String? selected;

  const _CategoryIconSheet({required this.selected});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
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
                return IconButton(
                  tooltip: name,
                  isSelected: name == selected,
                  style: IconButton.styleFrom(
                    backgroundColor: name == selected ? colorScheme.primaryContainer : null,
                  ),
                  icon: SureIcon(name),
                  onPressed: () => Navigator.of(context).pop(name),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
