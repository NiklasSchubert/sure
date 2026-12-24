import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/privacy_provider.dart';
import '../theme/sure_spacing.dart';
import 'strings/settings_strings.dart';
import 'strings/upstream_texts.dart';

/// Around the tabs. A tab's screen that is opened as a page of its own is outside
/// of it, and its header offers neither [TabActions] nor [TabActionsMenu].
class TabActionsScope extends InheritedWidget {
  final VoidCallback onOpenSettings;

  const TabActionsScope({super.key, required this.onOpenSettings, required super.child});

  static TabActionsScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TabActionsScope>();

  @override
  bool updateShouldNotify(TabActionsScope oldWidget) =>
      onOpenSettings != oldWidget.onOpenSettings;
}

/// Hiding amounts and the settings, at the end of a tab's header.
class TabActions extends StatelessWidget {
  const TabActions({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = TabActionsScope.maybeOf(context);
    if (scope == null) return const SizedBox.shrink();

    final hidesAmounts = context.watch<PrivacyProvider>().hidden;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: translated(context, 'Toggle privacy'),
          icon: Icon(_amountsIcon(hidden: hidesAmounts)),
          onPressed: context.read<PrivacyProvider>().toggle,
        ),
        IconButton(
          tooltip: SettingsStrings.of(context).title,
          icon: const Icon(Icons.settings_outlined),
          onPressed: scope.onOpenSettings,
        ),
      ],
    );
  }
}

typedef HeaderMenuEntry = ({IconData icon, String label, VoidCallback onSelected});

/// [TabActions] for a header without room for both of them, below its own [entries].
class TabActionsMenu extends StatefulWidget {
  final List<HeaderMenuEntry> entries;

  const TabActionsMenu({super.key, this.entries = const []});

  @override
  State<TabActionsMenu> createState() => _TabActionsMenuState();
}

class _TabActionsMenuState extends State<TabActionsMenu> {
  FocusNode? _focusedBefore;

  // The app takes the focus from a text field when a route opens, as the menu does
  void _rememberFocus() {
    final focused = FocusManager.instance.primaryFocus;
    _focusedBefore = focused is FocusScopeNode ? null : focused;
  }

  void _giveFocusBack() => _focusedBefore?.requestFocus();

  @override
  Widget build(BuildContext context) {
    final scope = TabActionsScope.maybeOf(context);
    final strings = SettingsStrings.of(context);
    final privacy = scope == null ? null : context.watch<PrivacyProvider>();
    final entries = <HeaderMenuEntry>[
      ...widget.entries,
      if (privacy != null)
        (
          icon: _amountsIcon(hidden: privacy.hidden),
          label: privacy.hidden ? strings.showAmounts : strings.hideAmounts,
          onSelected: () {
            privacy.toggle();
            _giveFocusBack();
          },
        ),
      if (scope != null)
        (icon: Icons.settings_outlined, label: strings.title, onSelected: scope.onOpenSettings),
    ];
    if (entries.isEmpty) return const SizedBox.shrink();

    return PopupMenuButton<VoidCallback>(
      tooltip: strings.moreActions,
      onOpened: _rememberFocus,
      onCanceled: _giveFocusBack,
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        for (final entry in entries)
          PopupMenuItem(
            value: entry.onSelected,
            child: Row(
              spacing: SureSpacing.lg,
              children: [Icon(entry.icon), Flexible(child: Text(entry.label))],
            ),
          ),
      ],
    );
  }
}

IconData _amountsIcon({required bool hidden}) =>
    hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined;
