import 'package:flutter/material.dart';

import 'busy.dart';
import 'collapsing_page.dart';
import 'list_page_parts.dart';
import 'paged_entries.dart';
import 'strings/automatic_import_strings.dart';

/// The rows of a [list] that is loaded page by page, or what stands in for them.
List<Widget> pagedSlivers<T, O>(
  BuildContext context, {
  required PagedEntries<T, O> list,
  required AutomaticImportStrings strings,
  String? title,
  IconData emptyIcon = Icons.check_circle_outline,
  required String emptyText,
  required Future<void> Function() onReload,
  required Future<void> Function() onMore,
  required Widget Function(T entry) rowBuilder,
}) {
  final entries = list.entries;
  final error = list.error;
  final failure = error == null ? null : strings.failure(error, fallback: strings.loadFailed);
  if (entries == null) {
    return [
      PageFill(
        child: failure == null
            ? const CircularProgressIndicator()
            : PageMessage.failed(
                isOffline: error?.isNetworkError ?? false,
                message: failure,
                onRetry: onReload,
              ),
      ),
    ];
  }
  return [
    if (failure != null)
      SliverToBoxAdapter(
        child: PageNotice(
          icon: Icons.cloud_off,
          text: failure,
          onRetry: list.isAppending ? onMore : onReload,
        ),
      ),
    if (entries.isEmpty)
      SliverToBoxAdapter(
        child: PageMessage(icon: emptyIcon, title: emptyText),
      ),
    RowSection.builder(
      title: title,
      rowCount: entries.length,
      rowBuilder: (_, index) => rowBuilder(entries[index]),
    ),
    if (list.hasMore)
      SliverToBoxAdapter(
        child: Center(
          child: BusyAction(
            action: onMore,
            builder: (_, load) => TextButton(
              onPressed: load,
              child: BusyLabel(strings.showMore, isBusy: load == null),
            ),
          ),
        ),
      ),
  ];
}
