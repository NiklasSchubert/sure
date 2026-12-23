import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/category.dart' as models;
import '../providers/auth_provider.dart';
import 'api/fork_api_client.dart';
import 'bank_sync_scope.dart';
import 'category_avatar.dart';
import 'category_cache.dart';
import 'category_change_publisher.dart';
import 'category_delete_dialog.dart';
import 'category_edit_service.dart';
import 'category_form_screen.dart';
import 'category_hierarchy.dart';
import 'category_merge.dart';
import 'strings/category_management_strings.dart';
import 'strings/category_strings.dart';
import 'sync_status.dart';
import 'system_bar_inset.dart';

class CategoriesScreen extends StatefulWidget {
  final CategoryEditService? service;
  final CategoryCache? cache;
  final CategoryChangePublisher? publisher;
  final Future<String?> Function()? accessTokenLoader;

  const CategoriesScreen({
    super.key,
    this.service,
    this.cache,
    this.publisher,
    this.accessTokenLoader,
  });

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> {
  late final CategoryEditService _service = widget.service ?? CategoryEditService();
  late final CategoryCache _cache = widget.cache ?? CategoryCache.instance;
  late final CategoryChangePublisher _publisher;

  List<models.Category> _categories = const [];
  String _query = '';
  bool _isLoading = true;
  bool _isOffline = false;
  bool _hasLoadFailed = false;
  bool _isBusy = false;
  int _latestLoad = 0;
  // Null while not selecting categories to merge
  Set<String>? _selectedIds;

  @override
  void initState() {
    super.initState();
    // Kept, so a change is still published when the user leaves meanwhile
    _publisher = widget.publisher ?? CategoryChangePublisher.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialLoad());
  }

  Future<void> _initialLoad() async {
    await _cache.load();
    if (!mounted) return;
    setState(() => _categories = _cache.categories);
    await _refresh();
  }

  Future<String?> _accessToken() async {
    final loader = widget.accessTokenLoader ?? context.read<AuthProvider>().getValidAccessToken;
    final token = await loader();
    if (token == null && mounted) {
      _showMessage(CategoryManagementStrings.of(context).signInAgain);
    }
    return token;
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _refresh() async {
    final token = await _accessToken();
    if (token != null) return _load(token);
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      _hasLoadFailed = true;
    });
  }

  Future<void> _load(String token) async {
    final load = ++_latestLoad;
    try {
      final fetched = await _service.fetchAll(accessToken: token);
      // Overtaken by a change or a newer load, so the list may be outdated
      if (load != _latestLoad) return;

      if (mounted) {
        setState(() {
          _categories = fetched;
          _isOffline = false;
          _hasLoadFailed = false;
        });
      }
      await _publisher.catchUp(accessToken: token, categories: fetched);
    } on ForkApiException catch (e) {
      if (!mounted || load != _latestLoad) return;
      setState(() {
        _isOffline = e.isNetworkError;
        _hasLoadFailed = true;
      });
      final strings = CategoryManagementStrings.of(context);
      if (!e.isNetworkError) _showMessage(e.isUnauthorized ? strings.signInAgain : strings.loadFailed);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _publishChange(String token, CategoryReplacements replacements) async {
    _latestLoad++;
    final known = withReplacements(_categories, replacements);
    if (mounted) setState(() => _categories = known);

    await _publisher.publish(
      accessToken: token,
      categories: known,
      replacements: replacements,
    );

    try {
      final fetched = await _service.fetchAll(accessToken: token);
      if (mounted) setState(() => _categories = fetched);
      await _cache.replace(fetched);
    } on ForkApiException catch (e) {
      // The change itself is saved, so go on with what is known about it
      if (mounted) setState(() => _isOffline = e.isNetworkError);
    }
    if (mounted) setState(() => _isBusy = false);
  }

  /// [write] completes with what became of the categories it changed, and
  /// [expected] is that for the case that its answer gets lost. From there on
  /// everything runs to its end even when the user leaves.
  ///
  /// Completes with false when signed out, which the user has been told.
  ///
  /// @throws [ForkApiException]
  Future<bool> _change(
    Future<CategoryReplacements> Function(String token) write, {
    CategoryReplacements expected = const {},
  }) async {
    final token = await _accessToken();
    if (token == null) return false;

    if (mounted) setState(() => _isBusy = true);
    try {
      final replacements = await write(token);
      unawaited(_publishChange(token, replacements));
      return true;
    } on ForkApiException catch (e) {
      if (mounted) setState(() => _isBusy = false);
      if (_mayHaveSucceeded(e)) {
        _publisher.expect(expected);
        unawaited(_load(token));
      }
      rethrow;
    }
  }

  // No answer, a gateway's error or an unreadable body
  static bool _mayHaveSucceeded(ForkApiException error) {
    final statusCode = error.statusCode;
    return statusCode == null || statusCode < 300 || statusCode >= 500;
  }

  Future<void> _changeFromList(
    Future<CategoryReplacements> Function(String token) write, {
    required CategoryReplacements expected,
  }) async {
    final strings = CategoryManagementStrings.of(context);
    try {
      final changed = await _change(write, expected: expected);
      if (changed && mounted) setState(() => _selectedIds = null);
    } on ForkApiException catch (e) {
      if (mounted) _showMessage(strings.failure(e));
    }
  }

  void _openForm([models.Category? category]) {
    Navigator.of(context).push(
      BankSyncScope.route<void>(
        context,
        (_) => CategoryFormScreen(
          category: category,
          categories: _categories,
          onSave: (draft) => _change((token) async {
            final saved = category == null
                ? await _service.create(accessToken: token, draft: draft)
                : await _service.update(accessToken: token, id: category.id, draft: draft);
            return {saved.id: saved};
          }),
        ),
      ),
    );
  }

  Future<int?> _countTransactions(models.Category category) async {
    final token = await _accessToken();
    if (token == null) return null;
    return _service.countTransactions(accessToken: token, id: category.id);
  }

  Future<void> _delete(models.Category category) async {
    final choice = await confirmCategoryDeletion(
      context,
      category: category,
      categories: _categories,
      transactionCount: _countTransactions(category),
    );
    if (choice == null || !mounted) return;

    final replacements = {category.id: choice.category};
    await _changeFromList(expected: replacements, (token) async {
      await _service.delete(
        accessToken: token,
        id: category.id,
        replacementId: choice.categoryId,
      );
      return replacements;
    });
  }

  Future<void> _mergeSelected() async {
    final selectedIds = _selectedIds ?? const {};
    final sources =
        orderedByHierarchy(_categories).where((c) => selectedIds.contains(c.id)).toList();
    final target = await chooseMergeTarget(context, sources: sources, categories: _categories);
    if (target == null || !mounted) return;

    final expected = {for (final source in sources) source.id: target};
    await _changeFromList(expected: expected, (token) async {
      final merged = await _service.merge(
        accessToken: token,
        targetId: target.id,
        sourceIds: [for (final source in sources) source.id],
      );
      return {for (final source in sources) source.id: merged};
    });
  }

  void _toggleSelected(models.Category category) {
    final selected = _selectedIds ?? const {};
    final id = category.id;
    setState(() {
      _selectedIds = selected.contains(id) ? selected.difference({id}) : {...selected, id};
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = CategoryManagementStrings.of(context);
    final canChange = !_isOffline && !_isBusy && !_isLoading;
    final selectedIds = _selectedIds;
    final isSelecting = selectedIds != null;

    return PopScope(
      canPop: !isSelecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _selectedIds = null);
      },
      child: Scaffold(
        appBar: isSelecting
            ? AppBar(
                leading: IconButton(
                  tooltip: AppLocalizations.of(context).commonCancel,
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _selectedIds = null),
                ),
                title: Text(
                  selectedIds.isEmpty
                      ? strings.selectSources
                      : strings.selectedCount(selectedIds.length),
                ),
              )
            : AppBar(
                title: SyncStatusTitle(title: strings.title),
                actions: [
                  IconButton(
                    tooltip: strings.mergeCategories,
                    icon: const Icon(Icons.merge),
                    onPressed: canChange && _categories.length > 1
                        ? () => setState(() => _selectedIds = const {})
                        : null,
                  ),
                ],
              ),
        body: Column(
          children: [
            if (_isBusy) const LinearProgressIndicator(),
            Expanded(child: _buildBody(strings, canChange)),
          ],
        ),
        floatingActionButton: isSelecting || !canChange
            ? null
            : FloatingActionButton(
                // It leaves and returns around a quick save, so two can be there
                // when the form closes, which a shared tag does not allow
                heroTag: null,
                tooltip: strings.newCategory,
                onPressed: _openForm,
                child: const Icon(Icons.add),
              ),
        bottomNavigationBar: isSelecting
            ? SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: FilledButton(
                    onPressed: canChange && selectedIds.isNotEmpty ? _mergeSelected : null,
                    child: Text(strings.chooseTarget),
                  ),
                ),
              )
            : null,
      ),
    );
  }

  Widget _buildBody(CategoryManagementStrings strings, bool canChange) {
    if (_isLoading && _categories.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_hasLoadFailed && _categories.isEmpty) {
      return _LoadFailed(onRetry: _refresh);
    }

    final needle = _query.trim().toLowerCase();
    final visible = orderedByHierarchy(_categories)
        .where((c) => c.displayName.toLowerCase().contains(needle))
        .toList();

    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        // Keeps the last row clear of the add button
        padding: _selectedIds == null
            ? const EdgeInsets.only(bottom: floatingButtonClearance).aboveSystemBar(context)
            : const EdgeInsets.only(bottom: 24),
        children: [
          if (_isOffline)
            ListTile(leading: const Icon(Icons.cloud_off), title: Text(strings.offline)),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: CategoryStrings.of(context).searchCategories,
              ),
              onChanged: (query) => setState(() => _query = query),
            ),
          ),
          if (visible.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(child: Text(strings.empty)),
            ),
          for (final category in visible)
            _CategoryRow(
              category: category,
              isNested: hasParentIn(_categories, category),
              isSelected: _selectedIds?.contains(category.id),
              onSelect: () => _toggleSelected(category),
              onEdit: canChange ? () => _openForm(category) : null,
              onDelete: canChange ? () => _delete(category) : null,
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
          Text(CategoryManagementStrings.of(context).loadFailed),
          TextButton(
            onPressed: onRetry,
            child: Text(AppLocalizations.of(context).commonTryAgain),
          ),
        ],
      ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  final models.Category category;
  final bool isNested;

  /// Null while not selecting.
  final bool? isSelected;
  final VoidCallback onSelect;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const _CategoryRow({
    required this.category,
    required this.isNested,
    required this.isSelected,
    required this.onSelect,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final selected = isSelected;
    final padding = EdgeInsets.only(left: isNested ? 40 : 16, right: 8);
    final avatar = CategoryAvatar(category: category, size: 36);

    if (selected != null) {
      return CheckboxListTile(
        contentPadding: padding,
        secondary: avatar,
        title: Text(category.name),
        value: selected,
        onChanged: (_) => onSelect(),
      );
    }

    return ListTile(
      contentPadding: padding,
      leading: avatar,
      title: Text(category.name),
      onTap: onEdit,
      trailing: IconButton(
        tooltip: AppLocalizations.of(context).commonDelete,
        icon: const Icon(Icons.delete_outline),
        onPressed: onDelete,
      ),
    );
  }
}
