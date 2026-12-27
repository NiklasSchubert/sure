import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../models/category.dart' as models;
import '../theme/sure_colors.dart';
import '../widgets/sure_icon.dart';
import 'category_colors.dart';

class CategoryAvatar extends StatelessWidget {
  static const defaultSize = 44.0;

  final models.Category? category;
  final double size;

  const CategoryAvatar({super.key, required this.category, this.size = defaultSize});

  @override
  Widget build(BuildContext context) {
    return CategoryIconTile(
      iconName: category?.icon,
      color: parseHexColor(category?.color),
      size: size,
    );
  }
}

class TransferAvatar extends StatelessWidget {
  static const iconName = 'arrow-left-right';

  const TransferAvatar({super.key});

  @override
  Widget build(BuildContext context) {
    return const CategoryIconTile(iconName: iconName, color: null);
  }
}

/// The colour icon for a Lucide name on a tile in the pastel [color]. Names
/// without a colour icon that suits the tile show their line icon.
class CategoryIconTile extends StatelessWidget {
  static const _fallbackIcon = 'shapes';
  static const _colorIconShare = 0.7;
  static const _lineIconShare = 0.55;
  static const _radiusShare = 18 / 68;

  final String? iconName;

  /// Null for a neutral tile.
  final Color? color;
  final double size;

  const CategoryIconTile({
    super.key,
    required this.iconName,
    required this.color,
    this.size = CategoryAvatar.defaultSize,
  });

  static BorderRadius borderRadiusFor(double size) => BorderRadius.circular(size * _radiusShare);

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final tileColor = color ?? SureColors.of(context).palette.textSubdued;

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: categoryPastel(tileColor, brightness),
        borderRadius: borderRadiusFor(size),
      ),
      child: _buildIcon(tileColor, brightness),
    );
  }

  Widget _buildIcon(Color tileColor, Brightness brightness) {
    final isTooDark = brightness == Brightness.dark && _lineIconsInDarkMode.contains(iconName);
    final colorIcon = _colorIcons.lookup(iconName);
    if (colorIcon != null && !isTooDark) {
      return SvgPicture.asset(
        'assets/icons/fluent/$colorIcon.svg',
        width: size * _colorIconShare,
        height: size * _colorIconShare,
        excludeFromSemantics: true,
        colorMapper: _recoloringFor(colorIcon, tileColor, brightness),
      );
    }

    final lineIcon = _lineIcons.lookup(iconName) ?? _fallbackIcon;
    return SureIcon(
      lineIcon,
      size: size * _lineIconShare,
      color: categoryTone(tileColor, brightness),
    );
  }

  static _FlatIconRecoloring? _recoloringFor(
    String colorIcon,
    Color tileColor,
    Brightness brightness,
  ) {
    final iconColor = _flatIconColors[colorIcon];
    if (iconColor == null) return null;

    final pastel = categoryPastel(tileColor, brightness);
    if (isVisibleOn(pastel, iconColor)) return null;

    return _FlatIconRecoloring(
      iconColor: iconColor,
      tone: categoryTone(tileColor, brightness),
      pastel: pastel,
    );
  }
}

/// Draws a flat icon in the [tone] of its tile. White signs inside the icon
/// become holes that show the [pastel], as the tone can be almost white.
@immutable
class _FlatIconRecoloring extends ColorMapper {
  static const _signColor = Color(0xFFFFFFFF);

  final Color iconColor;
  final Color tone;
  final Color pastel;

  const _FlatIconRecoloring({required this.iconColor, required this.tone, required this.pastel});

  @override
  Color substitute(String? id, String elementName, String attributeName, Color color) {
    if (color == iconColor) return tone;
    if (color == _signColor) return pastel;
    return color;
  }

  // Part of the key under which flutter_svg caches the drawn icon
  @override
  bool operator ==(Object other) =>
      other is _FlatIconRecoloring &&
      other.iconColor == iconColor &&
      other.tone == tone &&
      other.pastel == pastel;

  @override
  int get hashCode => Object.hash(iconColor, tone, pastel);
}

Color? parseHexColor(String? hex) {
  if (hex == null) return null;

  final digits = hex.replaceFirst('#', '');
  final isRgb = digits.length == 6;
  if (!isRgb) return null;

  final rgb = int.tryParse(digits, radix: 16);
  if (rgb == null) return null;

  return Color(0xFF000000 | rgb);
}

// Every SVG in assets/icons/fluent, each named after the Lucide icon it replaces
const _colorIcons = {
  'ambulance', 'apple', 'award', 'baby', 'badge-dollar-sign', 'banknote',
  'bar-chart-3', 'bath', 'battery', 'bed-single', 'beer', 'bike', 'bone', 'book',
  'book-open', 'briefcase', 'building', 'bus', 'cake', 'calculator',
  'calendar-heart', 'calendar-range', 'camera', 'car', 'cat', 'chart-line',
  'circle-parking', 'coffee', 'coins', 'compass', 'cookie', 'cooking-pot',
  'credit-card', 'dices', 'dog', 'drama', 'drill', 'droplet', 'drum', 'dumbbell',
  'film', 'flame', 'flower', 'flower-2', 'fuel', 'gamepad-2', 'gem', 'gift',
  'glasses', 'globe', 'graduation-cap', 'hammer', 'hand-heart', 'hand-helping',
  'handshake', 'headphones', 'heart', 'heart-handshake', 'heart-pulse', 'home',
  'hotel', 'house', 'ice-cream-cone', 'key', 'landmark', 'laptop', 'leaf',
  'lightbulb', 'luggage', 'mail', 'map-pin', 'martini', 'mic', 'monitor', 'moon',
  'music', 'package', 'palette', 'party-popper', 'paw-print', 'pen', 'pencil',
  'phone', 'piggy-bank', 'pill', 'pizza', 'plane', 'plug', 'popcorn', 'printer',
  'puzzle', 'receipt', 'receipt-text', 'ribbon', 'scale', 'scissors', 'settings',
  'shield', 'shield-plus', 'shirt', 'shopping-bag', 'shopping-basket',
  'shopping-cart', 'smartphone', 'sparkles', 'sprout', 'stethoscope', 'store',
  'sun', 'tablet-smartphone', 'tag', 'target', 'tent', 'thermometer', 'ticket',
  'train', 'tree-palm', 'trees', 'trophy', 'truck', 'tv', 'umbrella', 'undo-2',
  'users', 'utensils', 'video', 'wallet', 'wallet-cards', 'waves', 'wifi', 'wine',
  'wrench', 'zap',
};

// The colour icons with a single colour, apart from white signs inside them
const _flatIconColors = {
  'badge-dollar-sign': Color(0xFF00D26A),
  'circle-parking': Color(0xFF00A6ED),
  'droplet': Color(0xFF26C9FC),
  'globe': Color(0xFF83CBFF),
  'heart-pulse': Color(0xFFF92F60),
  'key': Color(0xFFF9C23C),
  'music': Color(0xFF402A32),
  'paw-print': Color(0xFF321B41),
  'shield-plus': Color(0xFF00A6ED),
  'sparkles': Color(0xFFF9C23C),
  'undo-2': Color(0xFF00A6ED),
  'utensils': Color(0xFF9B9B9B),
  'wifi': Color(0xFF00A6ED),
  'wrench': Color(0xFFB4ACBC),
  'zap': Color(0xFFFF822D),
};

// Their colour icons have several colours too dark to stand out from a dark tile
const _lineIconsInDarkMode = {'gamepad-2', 'graduation-cap', 'plug', 'users'};

// Every SVG in assets/icons/lucide; a name outside it would fail to load
const _lineIcons = {
  'ambulance', 'apple', 'arrow-left-right', 'award', 'baby', 'badge-dollar-sign',
  'banknote', 'bar-chart-3', 'barcode', 'bath', 'battery', 'bed-single',
  'beer', 'bike', 'bitcoin', 'bluetooth', 'bone', 'book', 'book-open',
  'briefcase', 'building', 'bus', 'cake', 'calculator',
  'calendar-heart', 'calendar-range', 'camera', 'car', 'cat',
  'chart-line', 'chevron-down', 'chevron-right', 'chevron-up',
  'circle-alert', 'circle-check', 'circle-dollar-sign',
  'circle-parking', 'cloud-check', 'coffee', 'coins', 'compass',
  'cookie', 'cooking-pot', 'credit-card', 'dices', 'dog', 'drama',
  'drill', 'droplet', 'drum', 'dumbbell', 'film', 'flame', 'flower',
  'flower-2', 'fuel', 'gamepad-2', 'gem', 'gift', 'glasses', 'globe',
  'graduation-cap', 'hammer', 'hand-coins', 'hand-heart',
  'hand-helping', 'handshake', 'headphones', 'heart', 'heart-handshake',
  'heart-pulse', 'home', 'hotel', 'house', 'ice-cream-cone', 'key',
  'landmark', 'laptop', 'leaf', 'lightbulb', 'luggage', 'mail',
  'map-pin', 'martini', 'mic', 'monitor', 'moon', 'music', 'package',
  'palette', 'party-popper', 'paw-print', 'pen', 'pencil', 'percent',
  'phone', 'pie-chart', 'piggy-bank', 'pill', 'pizza', 'plane', 'plug',
  'popcorn', 'power', 'printer', 'puzzle', 'receipt', 'receipt-text',
  'refresh-cw', 'ribbon', 'scale', 'scissors', 'settings', 'shapes',
  'shield', 'shield-plus', 'shirt', 'shopping-bag', 'shopping-basket',
  'shopping-cart', 'smartphone', 'sparkles', 'sprout', 'stethoscope',
  'store', 'sun', 'tablet-smartphone', 'tag', 'target', 'tent',
  'thermometer', 'ticket', 'train', 'tree-palm', 'trees',
  'trending-down', 'trending-up', 'trophy', 'truck', 'tv', 'umbrella',
  'undo-2', 'unplug', 'users', 'utensils', 'video', 'wallet',
  'wallet-cards', 'waves', 'wifi', 'wine', 'wrench', 'zap',
};
