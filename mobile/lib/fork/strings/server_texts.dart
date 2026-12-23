import 'package:flutter/widgets.dart';

/// A category as reads name it. The server makes up a few that no family has;
/// all others carry the name the family gave them.
String serverCategoryName(BuildContext context, String name) {
  final isGerman = Localizations.maybeLocaleOf(context)?.languageCode == 'de';
  return isGerman ? serverCategoriesInGerman[name] ?? name : name;
}

@visibleForTesting
const serverCategoriesInGerman = {
  'Uncategorized': 'Nicht kategorisiert',
  'Other Investments': 'Sonstige Anlagen',
};
