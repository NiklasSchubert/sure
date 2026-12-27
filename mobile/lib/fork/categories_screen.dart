import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/category.dart' as models;
import '../providers/auth_provider.dart';
import '../theme/sure_spacing.dart';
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
import 'collapsing_page.dart';
import 'delete_all_dialog.dart';
import 'list_page_parts.dart';
import 'strings/category_management_strings.dart';
import 'strings/category_strings.dart';
import 'snack_bars.dart';
import 'sync_status.dart';
import 'system_bar_inset.dart';

enum _ListAction { addDefaults, switchLock, deleteAll }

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

  /// All that were ever listed here, so also the deleted ones. What else turns up in the
  /// cache was created in a picker.
  Set<String> _listedIds = const {};
  List<models.Category> _createdElsewhere = const [];
  String _query = '';
  bool _isLoading = true;
  bool _isOffline = false;
  bool _hasLoadFailed = false;
  bool _isBusy = false;

  /// Null until the server has told.
  CategoryLock? _lock;
  int _latestLoad = 0;
  // Null while not selecting categories to merge
  Set<String>? _selectedIds;

  @override
  void initState() {
    super.initState();
    // Kept, so a change is still published when the user leaves meanwhile
    _publisher = widget.publisher ?? CategoryChangePublisher.of(context);
    categoryRevision.addListener(_addCreatedElsewhere);
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialLoad());
  }

  @override
  void dispose() {
    categoryRevision.removeListener(_addCreatedElsewhere);
    super.dispose();
  }

  void _show(List<models.Category> categories) {
    setState(() {
      _categories = categories;
      _listedIds = {..._listedIds, for (final category in categories) category.id};
    });
  }

  Future<void> _initialLoad() async {
    await _cache.load();
    if (!mounted) return;
    _show(_cache.categories);
    await _refresh();
  }

  Future<String?> _loadAccessToken() {
    final loader = widget.accessTokenLoader ?? context.read<AuthProvider>().getValidAccessToken;
    return loader();
  }

  /// Tells the user when there is none.
  Future<String?> _accessToken() async {
    final token = await _loadAccessToken();
    if (token == null && mounted) {
      _showError(CategoryManagementStrings.of(context).signInAgain);
    }
    return token;
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showError(message);
  }

  Future<void> _refresh() async {
    final token = await _accessToken();
    if (token != null) {
      await Future.wait([_load(token), _loadLock(token)]);
      return;
    }
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      _hasLoadFailed = true;
    });
  }

  /// With what was created while the request ran, which its answer may lack.
  Future<List<models.Category>> _fetchAll(String token) async {
    final createdBefore = _createdElsewhere.length;
    final fetched = await _service.fetchAll(accessToken: token);
    final fetchedIds = {for (final category in fetched) category.id};
    return [
      ...fetched,
      ..._createdElsewhere.skip(createdBefore).where((c) => !fetchedIds.contains(c.id)),
    ];
  }

  Future<void> _load(String token) async {
    final load = ++_latestLoad;
    try {
      final fetched = await _fetchAll(token);
      // Overtaken by a change or a newer load, so the list may be outdated
      if (load != _latestLoad) return;

      if (mounted) {
        _show(fetched);
        setState(() {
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
      if (!e.isNetworkError) _showError(e.isUnauthorized ? strings.signInAgain : strings.loadFailed);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _loadLock(String token) async {
    final lock = await _service.fetchLock(accessToken: token);
    if (lock != null && mounted) setState(() => _lock = lock);
  }

  Future<void> _publishChange(String token, CategoryReplacements replacements) async {
    _latestLoad++;
    final known = withReplacements(_categories, replacements);
    if (mounted) _show(known);

    await _publisher.publish(
      accessToken: token,
      categories: known,
      replacements: replacements,
    );

    try {
      final fetched = await _fetchAll(token);
      if (mounted) _show(fetched);
      await _cache.replace(fetched);
    } on ForkApiException catch (e) {
      // The change itself is saved, so go on with what is known about it
      if (mounted) {
        setState(() => _isOffline = e.isNetworkError);
        // What was created meanwhile and this change have overwritten each other there
        await _cache.replace(_categories);
      }
    }
    if (mounted) setState(() => _isBusy = false);
  }

  /// [write] completes with what became of the categories it changed, and
  /// [expected] is that for the case that its answer gets lost. From there on
  /// everything runs to its end even when the user leaves.
  ///
  /// Completes with false when another change is still running.
  ///
  /// @throws [ForkApiException]
  Future<bool> _change(
    Future<CategoryReplacements> Function(String token) write, {
    CategoryReplacements expected = const {},
  }) async {
    if (_isBusy) return false;
    setState(() => _isBusy = true);

    final token = await _loadAccessToken();
    if (token == null) {
      if (mounted) setState(() => _isBusy = false);
      throw const ForkApiException(401);
    }

    try {
      final replacements = await write(token);
      unawaited(_publishChange(token, replacements));
      return true;
    } on ForkApiException catch (e) {
      if (mounted) setState(() => _isBusy = false);
      if (e.mayHaveSucceeded) {
        _publisher.expect(expected);
        unawaited(_load(token));
      }
      rethrow;
    }
  }

  Future<void> _changeFromList(
    Future<CategoryReplacements> Function(String token) write, {
    required CategoryReplacements expected,
  }) async {
    final strings = CategoryManagementStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final changed = await _change(write, expected: expected);
      if (changed && mounted) setState(() => _selectedIds = null);
    } on ForkApiException catch (e) {
      messenger.showError(strings.failure(e));
    }
  }

  Future<void> _run(_ListAction action) => switch (action) {
        _ListAction.addDefaults => _addDefaults(),
        _ListAction.switchLock => _switchLock(),
        _ListAction.deleteAll => _deleteAll(),
      };

  Future<void> _addDefaults() async {
    final strings = CategoryManagementStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final changed = await _change((token) async {
        await _service.addDefaults(accessToken: token);
        return const {};
      });
      if (changed) messenger.showSnackBar(SnackBar(content: Text(strings.defaultsAdded)));
    } on ForkApiException catch (e) {
      messenger.showError(strings.listActionFailure(e));
    }
  }

  Future<void> _deleteAll() async {
    final strings = CategoryManagementStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final categories = _categories;
    final confirmed = await confirmDeletionOfAll(
      context,
      question: strings.deleteAllQuestion(categories.length),
      consequences: [strings.transactionsStay, strings.budgetsGoToo, strings.cannotBeUndone],
    );
    if (!confirmed || !mounted) return;

    final replacements = {for (final category in categories) category.id: null};
    try {
      final changed = await _change(expected: replacements, (token) async {
        await _service.deleteAll(accessToken: token, count: categories.length);
        return replacements;
      });
      if (changed) messenger.showSnackBar(SnackBar(content: Text(strings.allDeleted)));
    } on ForkApiException catch (e) {
      if (e.isCountOutdated) return _askAgainToDeleteAll();
      messenger.showError(strings.listActionFailure(e));
    }
  }

  Future<void> _askAgainToDeleteAll() async {
    await _refresh();
    if (!mounted || _hasLoadFailed || _categories.isEmpty) return;
    await _deleteAll();
  }

  Future<void> _switchLock() async {
    final lock = _lock;
    if (lock == null || _isBusy) return;
    final strings = CategoryManagementStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isBusy = true);
    try {
      final token = await _accessToken();
      if (token == null) return;
      final changed = await _service.setLocked(!lock.isLocked, accessToken: token);
      if (mounted) setState(() => _lock = changed ?? lock);
    } on ForkApiException catch (e) {
      messenger.showError(strings.listActionFailure(e));
    } finally {
      if (mounted) setState(() => _isBusy = false);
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
    if (!mounted) return;
    final chosen = choice?.category;
    _addCreated([..._cache.categories, if (chosen != null) chosen]);
    if (choice == null) return;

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

  void _addCreatedElsewhere() {
    final hasCreated = _cache.categories.any((c) => !_listedIds.contains(c.id));
    if (!hasCreated) return;
    _addCreated(_cache.categories);
    // The picker published it with a list that may still have what was deleted here
    unawaited(_cache.replace(_categories));
  }

  /// Lists those of [candidates] that were created in a picker, which only publishes them.
  void _addCreated(List<models.Category> candidates) {
    final created = {
      for (final candidate in candidates)
        if (!_listedIds.contains(candidate.id)) candidate.id: candidate,
    };
    if (created.isEmpty) return;

    _createdElsewhere = [..._createdElsewhere, ...created.values];
    _show([..._categories, ...created.values]);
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
    final canEdit = _lock?.canEdit ?? true;
    final canChange = canEdit && !_isOffline && !_isBusy && !_isLoading;
    final isReloading = _isLoading && _categories.isNotEmpty;
    final selectedIds = _selectedIds;
    final isSelecting = selectedIds != null;
    final isLocked = _lock?.isLocked ?? false;
    final barColor = Theme.of(context).colorScheme.secondaryContainer;

    return PopScope(
      canPop: !isSelecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _selectedIds = null);
      },
      child: Scaffold(
        appBar: isSelecting
            ? AppBar(
                backgroundColor: barColor,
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
                backgroundColor: barColor,
                title: SyncStatusTitle(title: strings.title),
                actions: [
                  IconButton(
                    tooltip: strings.mergeCategories,
                    icon: const Icon(Icons.merge),
                    onPressed: canChange && _categories.length > 1
                        ? () => setState(() => _selectedIds = const {})
                        : null,
                  ),
                  if (canEdit)
                    PopupMenuButton<_ListAction>(
                      tooltip: strings.moreActions,
                      enabled: canChange && !_hasLoadFailed,
                      onSelected: _run,
                      itemBuilder: (_) => [
                        if (_categories.isEmpty)
                          PopupMenuItem(
                            value: _ListAction.addDefaults,
                            enabled: !isLocked,
                            child: Text(strings.addDefaults),
                          ),
                        if (_lock?.canChange ?? false)
                          PopupMenuItem(
                            value: _ListAction.switchLock,
                            child: Text(isLocked ? strings.unlock : strings.lock),
                          ),
                        PopupMenuItem(
                          value: _ListAction.deleteAll,
                          enabled: _categories.isNotEmpty,
                          child: Text(strings.deleteAll),
                        ),
                      ],
                    ),
                ],
              ),
        body: Column(
          children: [
            if (_isBusy || isReloading) const LinearProgressIndicator(),
            Expanded(child: _buildBody(strings, canChange)),
          ],
        ),
        floatingActionButton: isSelecting || !canChange || isLocked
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
                  padding: const EdgeInsets.all(SureSpacing.xl),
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
      return CustomScrollView(
        slivers: [
          PageFill(
            child: PageMessage.failed(
              isOffline: _isOffline,
              message: strings.loadFailed,
              onRetry: _refresh,
            ),
          ),
        ],
      );
    }

    final needle = _query.trim().toLowerCase();
    final visible = orderedByHierarchy(_categories)
        .where((c) => c.displayName.toLowerCase().contains(needle))
        .toList();

    return RefreshIndicator(
      onRefresh: _refresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              children: [
                if (_isOffline) PageNotice(icon: Icons.cloud_off, text: strings.offline),
                if (_lock?.isLocked ?? false)
                  PageNotice(icon: Icons.lock_outline, text: strings.lockedNotice),
                ListSearchField(
                  hint: CategoryStrings.of(context).searchCategories,
                  onChanged: (query) => setState(() => _query = query),
                ),
                if (visible.isEmpty)
                  PageMessage(icon: Icons.category_outlined, title: strings.empty),
              ],
            ),
          ),
          RowSection.builder(
            rowCount: visible.length,
            rowBuilder: (_, index) {
              final category = visible[index];
              return _CategoryRow(
                category: category,
                isNested: hasParentIn(_categories, category),
                isSelected: _selectedIds?.contains(category.id),
                onSelect: () => _toggleSelected(category),
                onEdit: canChange ? () => _openForm(category) : null,
                onDelete: canChange ? () => _delete(category) : null,
              );
            },
          ),
          // Keeps the last row clear of the add button
          SliverPadding(
            padding: _selectedIds == null
                ? const EdgeInsets.only(bottom: floatingButtonClearance).aboveSystemBar(context)
                : const EdgeInsets.only(bottom: SureSpacing.xxxl),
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
    final padding = EdgeInsets.only(
      left: isNested ? SureSpacing.xl + SureSpacing.huge : SureSpacing.xl,
      right: SureSpacing.xs,
    );
    final avatar = CategoryAvatar(category: category, size: isNested ? 28 : 36);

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
