import 'dart:async';

import 'package:flutter/material.dart';

import 'api/fork_api_client.dart';
import 'collapsing_page.dart';
import 'import_export_widgets.dart';
import 'list_page_parts.dart';
import 'strings/account_settings_strings.dart';

/// A settings page whose content is too sensitive for a cache: it is loaded each time
/// the page opens, and again after every change.
mixin ServerDetailsPage<T extends StatefulWidget, D extends Object> on ServerScreen<T> {
  D? _details;
  ForkApiException? _loadError;
  bool _isLoading = false;
  bool _isChanging = false;

  bool get canChange => !_isLoading && !_isChanging && _loadError == null;

  /// @throws [ForkApiException]
  Future<D> fetchDetails(String accessToken);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(reload()));
  }

  Future<void> reload() async {
    if (!mounted) return;
    setState(() => _isLoading = true);
    final token = await accessToken();
    D? details;
    ForkApiException? error;
    if (token == null) {
      error = const ForkApiException(401);
    } else {
      try {
        details = await fetchDetails(token);
      } on ForkApiException catch (e) {
        error = e;
      }
    }
    if (!mounted) return;
    setState(() {
      _details = details ?? _details;
      _loadError = error;
      _isLoading = false;
    });
  }

  /// Sends a change, tells what became of it and loads the page again.
  Future<void> change(
    Future<void> Function(String token) request, {
    required String doneMessage,
  }) async {
    final strings = AccountSettingsStrings.of(context);
    setState(() => _isChanging = true);
    final token = await accessToken();
    if (token != null) {
      try {
        await request(token);
        showMessage(doneMessage);
      } on ForkApiException catch (e) {
        showError(strings.failure(e));
      }
      await reload();
    }
    if (mounted) setState(() => _isChanging = false);
  }

  Widget buildPage(
    BuildContext context, {
    required String title,
    required List<Widget> Function(D details) sections,
    Widget? Function(D details)? actionButton,
  }) {
    final strings = AccountSettingsStrings.of(context);
    final details = _details;
    final error = _loadError;
    final isBusy = _isLoading || _isChanging;
    return CollapsingPage(
      title: title,
      belowHeader: details != null && isBusy ? const LinearProgressIndicator() : null,
      onRefresh: details == null || isBusy ? null : reload,
      floatingActionButton:
          details == null || error != null ? null : actionButton?.call(details),
      slivers: [
        if (details == null)
          PageFill(
            child: error == null
                ? const CircularProgressIndicator()
                : PageMessage.failed(
                    isOffline: error.isNetworkError,
                    message: strings.loadFailure(error),
                    onRetry: reload,
                  ),
          )
        else ...[
          if (error != null)
            SliverToBoxAdapter(
              child: PageNotice(
                icon: error.isNetworkError ? Icons.cloud_off : Icons.error_outline,
                text: strings.outdated(error),
                onRetry: reload,
              ),
            ),
          ...sections(details),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ],
    );
  }
}
