import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import '../theme/sure_tokens.dart';
import '../theme/sure_typography.dart';
import '../widgets/sure_button.dart';
import '../widgets/sure_icon.dart';
import 'strings/sync_banner_strings.dart';
import 'strings/sync_status_strings.dart';
import 'sync_banner_controller.dart';
import 'sync_status.dart';

/// [child] under the banner.
class WithSyncBanner extends StatelessWidget {
  final Widget child;

  const WithSyncBanner({super.key, required this.child});

  @override
  Widget build(BuildContext context) =>
      Column(children: [const SyncBanner(), Expanded(child: child)]);
}

/// Says how it stands with syncing, and takes no space when all is well.
class SyncBanner extends StatelessWidget {
  static const _slideDuration = Duration(milliseconds: 250);

  const SyncBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<SyncBannerController?>();
    final state = controller?.state;
    final isStill = MediaQuery.disableAnimationsOf(context);

    // One message replaces another in place, only the banner itself slides
    return AnimatedSwitcher(
      duration: isStill ? Duration.zero : _slideDuration,
      transitionBuilder: (banner, animation) =>
          SizeTransition(sizeFactor: animation, axisAlignment: 1, child: banner),
      child: controller == null || state == null
          ? const SizedBox(width: double.infinity)
          : _Banner(state: state, onSync: () => unawaited(controller.syncNow())),
    );
  }
}

class _Banner extends StatelessWidget {
  static const _tint = 0.12;

  /// On a narrower screen, or one with larger text, the action goes below the
  /// message instead of squeezing it.
  static const _widthForAction = 360.0;

  final SyncBannerState state;
  final VoidCallback onSync;

  const _Banner({required this.state, required this.onSync});

  Color _accent(SureTokenPalette palette) => switch (state.kind) {
        SyncBannerKind.offline => palette.warning,
        SyncBannerKind.syncing || SyncBannerKind.unsent => palette.info,
        SyncBannerKind.synced => palette.success,
        SyncBannerKind.failed || SyncBannerKind.refused => palette.destructive,
      };

  Widget _icon(Color accent) {
    final name = switch (state.kind) {
      SyncBannerKind.syncing => null,
      SyncBannerKind.offline => 'unplug',
      SyncBannerKind.unsent => SureIcons.refresh,
      SyncBannerKind.synced => SureIcons.cloudCheck,
      SyncBannerKind.failed || SyncBannerKind.refused => SureIcons.circleAlert,
    };
    if (name != null) return SureIcon(name, size: SureIconSize.md, color: accent);
    return SizedBox.square(
      dimension: SureIconSize.md,
      child: CircularProgressIndicator(strokeWidth: 2, color: accent),
    );
  }

  String _message(SyncBannerStrings strings) => switch (state.kind) {
        SyncBannerKind.offline => strings.offline,
        SyncBannerKind.syncing => strings.syncing,
        SyncBannerKind.failed => strings.failed,
        SyncBannerKind.refused => strings.refused(state.count),
        SyncBannerKind.unsent => strings.unsent(state.count),
        SyncBannerKind.synced => strings.synced,
      };

  /// What does not get through, and how old the shown data is.
  List<String> _details(BuildContext context) {
    final isCutOff = state.kind == SyncBannerKind.offline || state.kind == SyncBannerKind.failed;
    if (!isCutOff) return const [];

    final pulledAt = context.watch<SurePullClock?>()?.lastPulledAt;
    return [
      if (state.count > 0) SyncBannerStrings.of(context).unsent(state.count),
      if (pulledAt != null)
        SyncStatusStrings.of(context).lastUpdated(DateTime.now().difference(pulledAt)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final palette = SureColors.of(context).palette;
    final accent = _accent(palette);
    final strings = SyncBannerStrings.of(context);
    final details = _details(context);
    final actionLabel = switch (state.kind) {
      SyncBannerKind.unsent => strings.syncNow,
      SyncBannerKind.failed => AppLocalizations.of(context).commonTryAgain,
      _ => null,
    };
    final widthPerTextScale =
        MediaQuery.sizeOf(context).width / MediaQuery.textScalerOf(context).scale(1);
    final isActionBelow = widthPerTextScale < _widthForAction;
    final action = actionLabel == null
        ? null
        : SureButton(
            label: actionLabel,
            variant: SureButtonVariant.outline,
            fullWidth: isActionBelow,
            onPressed: onSync,
          );

    final message = Semantics(
      container: true,
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _message(strings),
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: SureTypography.sm,
              fontWeight: SureTokens.weightMedium,
            ),
          ),
          for (final detail in details)
            Text(
              detail,
              style: TextStyle(color: palette.textSecondary, fontSize: SureTypography.xs),
            ),
        ],
      ),
    );

    return ColoredBox(
      color: Color.alphaBlend(accent.withValues(alpha: _tint), palette.container),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: SureSpacing.xl, vertical: SureSpacing.md),
        child: Column(
          spacing: SureSpacing.md,
          children: [
            Row(
              spacing: SureSpacing.lg,
              children: [
                _icon(accent),
                Expanded(child: message),
                if (action != null && !isActionBelow) action,
              ],
            ),
            if (action != null && isActionBelow) action,
          ],
        ),
      ),
    );
  }
}
