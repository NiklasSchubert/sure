import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/transaction_tag.dart';
import '../providers/auth_provider.dart';
import 'api/fork_api_client.dart';
import 'bank_sync_scope.dart';
import 'strings/tag_strings.dart';
import 'sync_status.dart';
import 'system_bar_inset.dart';
import 'tag_cache.dart';
import 'tag_change_publisher.dart';
import 'tag_delete_dialog.dart';
import 'tag_dot.dart';
import 'tag_edit_service.dart';
import 'tag_form_screen.dart';

class TagsScreen extends StatefulWidget {
  final TagEditService? service;
  final TagCache? cache;
  final TagChangePublisher? publisher;
  final Future<String?> Function()? accessTokenLoader;

  const TagsScreen({super.key, this.service, this.cache, this.publisher, this.accessTokenLoader});

  @override
  State<TagsScreen> createState() => _TagsScreenState();
}

class _TagsScreenState extends State<TagsScreen> {
  late final TagEditService _service = widget.service ?? TagEditService();
  late final TagCache _cache = widget.cache ?? TagCache.instance;
  late final TagChangePublisher _publisher;

  String _query = '';
  bool _isLoading = true;
  bool _isOffline = false;
  bool _hasLoadFailed = false;
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    // Kept, so a change is still published when the user leaves meanwhile
    _publisher = widget.publisher ?? TagChangePublisher.of(context);
    _cache.addListener(_onTagsChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialLoad());
  }

  @override
  void dispose() {
    _cache.removeListener(_onTagsChanged);
    super.dispose();
  }

  void _onTagsChanged() => setState(() {});

  Future<void> _initialLoad() async {
    await _cache.load();
    if (mounted) await _refresh();
  }

  Future<String?> _accessToken() async {
    final loader = widget.accessTokenLoader ?? context.read<AuthProvider>().getValidAccessToken;
    final token = await loader();
    if (token == null && mounted) _showMessage(TagStrings.of(context).signInAgain);
    return token;
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _refresh() async {
    final token = await _accessToken();
    if (token == null) {
      _finishLoading(failed: true);
      return;
    }

    try {
      await _publisher.refresh(accessToken: token);
      _finishLoading();
    } on ForkApiException catch (e) {
      _finishLoading(failed: true, offline: e.isNetworkError);
      if (!mounted || e.isNetworkError) return;
      final strings = TagStrings.of(context);
      _showMessage(e.isUnauthorized ? strings.signInAgain : strings.loadFailed);
    }
  }

  void _finishLoading({bool failed = false, bool offline = false}) {
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      _hasLoadFailed = failed;
      _isOffline = offline;
    });
  }

  /// [request] completes with what became of the tags it changed, and
  /// [expected] is that for the case that its answer gets lost. From there on
  /// everything runs to its end even when the user leaves.
  ///
  /// Completes with false when signed out, which the user has been told.
  ///
  /// @throws [ForkApiException]
  Future<bool> _change(
    Future<TagReplacements> Function(String token) request, {
    TagReplacements expected = const {},
  }) async {
    if (_isBusy) return false;

    _setBusy(true);
    var isPublishing = false;
    try {
      final token = await _accessToken();
      if (token == null) return false;

      final replacements = await _publisher.write(
        () => request(token),
        accessToken: token,
        expected: expected,
      );
      isPublishing = true;
      unawaited(
        _publisher
            .publish(accessToken: token, replacements: replacements)
            .whenComplete(() => _setBusy(false)),
      );
      return true;
    } finally {
      if (!isPublishing) _setBusy(false);
    }
  }

  void _setBusy(bool isBusy) {
    if (mounted) setState(() => _isBusy = isBusy);
  }

  void _openForm([TransactionTag? tag]) {
    Navigator.of(context).push(
      BankSyncScope.route<void>(
        context,
        (_) => TagFormScreen(
          tag: tag,
          onSave: (draft) => _change((token) async {
            final saved = tag == null
                ? await _service.create(accessToken: token, draft: draft)
                : await _service.update(accessToken: token, id: tag.id, draft: draft);
            return {saved.id: saved};
          }),
        ),
      ),
    );
  }

  Future<int?> _countTransactions(TransactionTag tag) async {
    final token = await _accessToken();
    if (token == null) return null;
    return _service.countTransactions(accessToken: token, id: tag.id);
  }

  Future<void> _delete(TransactionTag tag) async {
    final deletion = await confirmTagDeletion(
      context,
      tag: tag,
      tags: _sortedTags(),
      transactionCount: _countTransactions(tag),
    );
    if (deletion == null || !mounted) return;

    final strings = TagStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final replacement = deletion.replacement;
    final replacements = {tag.id: replacement};
    try {
      await _change(expected: replacements, (token) async {
        if (replacement == null) {
          await _service.delete(accessToken: token, id: tag.id);
        } else {
          await _service.replace(accessToken: token, id: tag.id, replacementId: replacement.id);
        }
        return replacements;
      });
    } on ForkApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(strings.failure(e))));
    }
  }

  List<TransactionTag> _sortedTags() => [..._cache.tags]
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  @override
  Widget build(BuildContext context) {
    final strings = TagStrings.of(context);
    final canChange = !_isOffline && !_isBusy && !_isLoading;

    return Scaffold(
      appBar: AppBar(title: SyncStatusTitle(title: strings.title)),
      body: Column(
        children: [
          if (_isBusy) const LinearProgressIndicator(),
          Expanded(child: _buildBody(strings, canChange)),
        ],
      ),
      floatingActionButton: canChange
          ? FloatingActionButton(
              // Two of them are briefly there when it leaves and comes back
              // around a route change, which a shared hero does not allow
              heroTag: null,
              tooltip: strings.newTag,
              onPressed: _openForm,
              child: const Icon(Icons.add),
            )
          : null,
    );
  }

  Widget _buildBody(TagStrings strings, bool canChange) {
    final tags = _sortedTags();
    if (_isLoading && tags.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_hasLoadFailed && tags.isEmpty) return _LoadFailed(onRetry: _refresh);

    final needle = _query.trim().toLowerCase();
    final visible = tags.where((tag) => tag.name.toLowerCase().contains(needle)).toList();

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        // Keeps the last row clear of the add button
        padding: const EdgeInsets.only(bottom: floatingButtonClearance).aboveSystemBar(context),
        children: [
          if (_isOffline)
            ListTile(leading: const Icon(Icons.cloud_off), title: Text(strings.offline)),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: strings.search,
              ),
              onChanged: (query) => setState(() => _query = query),
            ),
          ),
          if (visible.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(child: Text(tags.isEmpty ? strings.empty : strings.noMatches)),
            ),
          for (final tag in visible)
            ListTile(
              contentPadding: const EdgeInsets.only(left: 16, right: 4),
              leading: TagDot(color: tag.color),
              title: Text(tag.name),
              onTap: canChange ? () => _openForm(tag) : null,
              trailing: IconButton(
                tooltip: AppLocalizations.of(context).commonDelete,
                icon: const Icon(Icons.delete_outline),
                onPressed: canChange ? () => _delete(tag) : null,
              ),
            ),
        ],
      ),
    );
  }
}

class _LoadFailed extends StatelessWidget {
  final VoidCallback onRetry;

  const _LoadFailed({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(TagStrings.of(context).loadFailed),
          TextButton(
            onPressed: onRetry,
            child: Text(AppLocalizations.of(context).commonTryAgain),
          ),
        ],
      ),
    );
  }
}
