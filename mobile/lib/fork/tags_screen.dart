import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/transaction_tag.dart';
import '../providers/auth_provider.dart';
import '../theme/sure_spacing.dart';
import 'api/fork_api_client.dart';
import 'bank_sync_scope.dart';
import 'collapsing_page.dart';
import 'delete_all_dialog.dart';
import 'list_page_parts.dart';
import 'strings/tag_strings.dart';
import 'snack_bars.dart';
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

  Future<String?> _loadAccessToken() {
    final loader = widget.accessTokenLoader ?? context.read<AuthProvider>().getValidAccessToken;
    return loader();
  }

  /// Tells the user when there is none.
  Future<String?> _accessToken() async {
    final token = await _loadAccessToken();
    if (token == null && mounted) _showError(TagStrings.of(context).signInAgain);
    return token;
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showError(message);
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
      _showError(e.isUnauthorized ? strings.signInAgain : strings.loadFailed);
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
  /// Completes with false when another change is still running.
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
      final token = await _loadAccessToken();
      if (token == null) throw const ForkApiException(401);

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
      messenger.showError(strings.failure(e));
    }
  }

  Future<void> _deleteAll() async {
    final strings = TagStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final tags = _cache.tags;
    final confirmed = await confirmDeletionOfAll(
      context,
      question: strings.deleteAllQuestion(tags.length),
      consequences: [strings.taggedStay, strings.cannotBeUndone],
    );
    if (!confirmed || !mounted) return;

    final replacements = {for (final tag in tags) tag.id: null};
    try {
      final changed = await _change(expected: replacements, (token) async {
        await _service.deleteAll(accessToken: token, count: tags.length);
        return replacements;
      });
      if (changed) messenger.showSnackBar(SnackBar(content: Text(strings.allDeleted)));
    } on ForkApiException catch (e) {
      if (e.isCountOutdated) return _askAgainToDeleteAll();
      messenger.showError(strings.deleteAllFailure(e));
    }
  }

  Future<void> _askAgainToDeleteAll() async {
    await _refresh();
    if (!mounted || _hasLoadFailed || _cache.tags.isEmpty) return;
    await _deleteAll();
  }

  List<TransactionTag> _sortedTags() => [..._cache.tags]
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  @override
  Widget build(BuildContext context) {
    final strings = TagStrings.of(context);
    final canEdit = _cache.tags.every((tag) => tag.canEdit);
    final canChange = canEdit && !_isOffline && !_isBusy && !_isLoading;
    final isReloading = _isLoading && _cache.tags.isNotEmpty;

    final hasList = _cache.tags.isNotEmpty || (!_isLoading && !_hasLoadFailed);

    return CollapsingPage(
      title: strings.title,
      actions: [
        if (canEdit)
          PopupMenuButton<VoidCallback>(
            tooltip: strings.moreActions,
            enabled: canChange && !_hasLoadFailed && _cache.tags.isNotEmpty,
            onSelected: (action) => action(),
            itemBuilder: (_) => [PopupMenuItem(value: _deleteAll, child: Text(strings.deleteAll))],
          ),
      ],
      belowHeader: _isBusy || isReloading ? const LinearProgressIndicator() : null,
      onRefresh: hasList ? _refresh : null,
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
      slivers: hasList ? _buildList(strings, canChange) : [PageFill(child: _buildMissing(strings))],
    );
  }

  Widget _buildMissing(TagStrings strings) {
    if (_isLoading) return const CircularProgressIndicator();
    return PageMessage.failed(
      isOffline: _isOffline,
      message: strings.loadFailed,
      onRetry: _refresh,
    );
  }

  List<Widget> _buildList(TagStrings strings, bool canChange) {
    final tags = _sortedTags();
    final needle = _query.trim().toLowerCase();
    final visible = tags.where((tag) => tag.name.toLowerCase().contains(needle)).toList();

    return [
      SliverToBoxAdapter(
        child: Column(
          children: [
            if (_isOffline) PageNotice(icon: Icons.cloud_off, text: strings.offline),
            ListSearchField(
              hint: strings.search,
              onChanged: (query) => setState(() => _query = query),
            ),
            if (visible.isEmpty)
              PageMessage(
                icon: Icons.sell_outlined,
                title: tags.isEmpty ? strings.empty : strings.noMatches,
              ),
          ],
        ),
      ),
      RowSection.builder(
        rowCount: visible.length,
        rowBuilder: (_, index) {
          final tag = visible[index];
          return ListTile(
            contentPadding: const EdgeInsets.only(left: SureSpacing.xl, right: SureSpacing.xs),
            leading: TagDot(color: tag.color),
            title: Text(tag.name),
            onTap: canChange ? () => _openForm(tag) : null,
            trailing: IconButton(
              tooltip: AppLocalizations.of(context).commonDelete,
              icon: const Icon(Icons.delete_outline),
              onPressed: canChange ? () => _delete(tag) : null,
            ),
          );
        },
      ),
      if (!canChange) const PageEndGap(),
    ];
  }
}
