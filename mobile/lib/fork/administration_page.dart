import 'dart:async';

import 'package:flutter/material.dart';

import 'api/fork_api_client.dart';
import 'bank_sync_scope.dart';
import 'collapsing_page.dart';
import 'import_export_widgets.dart';
import 'list_page_parts.dart';
import 'strings/account_settings_strings.dart';

/// A page about [Content] that only the server knows. It is not kept on the phone, as
/// it is about the server and who may see it can change.
mixin AdministrationPage<T extends StatefulWidget, Content extends Object> on ServerScreen<T> {
  Content? _content;
  ForkApiException? _loadError;
  String? _savingKey;
  int _latestLoad = 0;

  Content? get content => _content;
  bool get canSave => _savingKey == null && _content != null && _loadError == null;
  bool isSavingKey(String key) => _savingKey == key;

  /// @throws [ForkApiException]
  Future<Content> fetch(String token);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(reload()));
  }

  Future<void> reload() async {
    final load = ++_latestLoad;
    final token = await accessToken();
    if (!mounted) return;
    Content? loaded;
    ForkApiException? error;
    try {
      loaded = token == null ? null : await fetch(token);
      if (token == null) error = const ForkApiException(401);
    } on ForkApiException catch (e) {
      error = e;
    }
    if (!mounted || load != _latestLoad) return;
    setState(() {
      _content = loaded ?? _content;
      _loadError = error;
    });
  }

  void show(Content changed) {
    // A load from before the change would undo it
    _latestLoad++;
    if (mounted) setState(() => _content = changed);
  }

  /// Runs [request] while the control named [key] shows that it is busy.
  ///
  /// @throws [ForkApiException]
  Future<void> send(String key, Future<void> Function(String token) request) async {
    setState(() => _savingKey = key);
    try {
      final token = await accessToken();
      if (token == null) throw const ForkApiException(401);
      await request(token);
    } on ForkApiException catch (e) {
      final isGone = e.errorCode == 'record_not_found';
      if ((e.mayHaveSucceeded || isGone) && mounted) unawaited(reload());
      rethrow;
    } finally {
      if (mounted) setState(() => _savingKey = null);
    }
  }

  /// Like [send], but tells the user what went wrong.
  Future<void> save(String key, Future<void> Function(String token) request) async {
    final strings = AccountSettingsStrings.of(context);
    try {
      await send(key, request);
    } on ForkApiException catch (e) {
      showError(strings.failure(e));
    }
  }

  Future<R?> open<R>(WidgetBuilder screen) =>
      Navigator.of(context).push(BankSyncScope.route<R>(context, screen));

  Widget buildPage({
    required String title,
    Widget? floatingActionButton,
    required List<Widget> Function(Content content) slivers,
  }) {
    final strings = AccountSettingsStrings.of(context);
    final content = _content;
    final error = _loadError;
    return CollapsingPage(
      title: title,
      belowHeader: _savingKey == null ? null : const LinearProgressIndicator(),
      onRefresh: content == null || _savingKey != null ? null : reload,
      floatingActionButton: floatingActionButton,
      slivers: [
        if (content == null)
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
          ...slivers(content),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ],
    );
  }
}
