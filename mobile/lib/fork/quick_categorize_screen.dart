import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/category.dart' as models;
import '../providers/auth_provider.dart';
import '../providers/categories_provider.dart';
import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import 'api/fork_api_client.dart';
import 'category_cache.dart';
import 'category_picker_sheet.dart';
import 'list_page_parts.dart';
import 'quick_categorize_group_view.dart';
import 'quick_categorize_publisher.dart';
import 'quick_categorize_service.dart';
import 'strings/quick_categorize_strings.dart';
import 'snack_bars.dart';
import 'sync_status.dart';

/// What a rule looks for. The server compares neither case nor extra spaces.
typedef _RuleKey = ({String text, bool isIncome});

_RuleKey _ruleKeyOf(CategorizeGroup group) => (
      text: group.ruleText.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase(),
      isIncome: group.isIncome,
    );

/// The last categorization, for as long as it can be undone.
class _Undoable {
  final int count;
  final String categoryName;
  final String? ruleName;
  final _RuleKey? ruleKey;
  final String token;

  const _Undoable({
    required this.count,
    required this.categoryName,
    required this.ruleName,
    required this.ruleKey,
    required this.token,
  });
}

/// Walks through uncategorized transactions in groups of similar ones and
/// gives each group a category.
class QuickCategorizeScreen extends StatefulWidget {
  final QuickCategorizeService? service;
  final QuickCategorizePublisher? publisher;
  final CategoryCache? categoryCache;
  final Future<String?> Function()? accessTokenLoader;

  const QuickCategorizeScreen({
    super.key,
    this.service,
    this.publisher,
    this.categoryCache,
    this.accessTokenLoader,
  });

  @override
  State<QuickCategorizeScreen> createState() => _QuickCategorizeScreenState();
}

class _QuickCategorizeScreenState extends State<QuickCategorizeScreen> {
  late final _service = widget.service ?? QuickCategorizeService();
  late final _categoryCache = widget.categoryCache ?? CategoryCache.instance;
  late final QuickCategorizePublisher _publisher;

  // Kept, so that a user who left is still told what became of a change
  late ScaffoldMessengerState _messenger;

  /// Groups still to be shown, the current one first.
  List<CategorizeGroup> _queue = const [];

  /// What another rule text finds, shown instead of the current group.
  CategorizeGroup? _matches;

  /// The transactions of each skipped group.
  List<Set<String>> _skipped = const [];
  Set<String> _selectedIds = const {};
  bool _createsRule = false;

  /// Rules created here, or asked for with an answer that got lost. The parts
  /// of a very large group would each create the same one otherwise.
  Set<_RuleKey> _requestedRules = const {};

  bool _canCreateRules = false;
  List<String> _recentCategoryIds = const [];
  int _uncategorizedCount = 0;

  /// What there was to do, for the progress.
  int _totalCount = 0;
  _Undoable? _undoable;

  bool _isBusy = false;
  bool _hasLoaded = false;
  ForkApiException? _loadError;

  /// The answer to a change got lost, and the list has not been loaded since.
  bool _isOutcomeUnknown = false;

  CategorizeGroup? get _group => _matches ?? _queue.firstOrNull;

  @override
  void initState() {
    super.initState();
    // Kept, so a change is still published when the user leaves meanwhile
    _publisher = widget.publisher ?? QuickCategorizePublisher.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialLoad());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.of(context);
  }

  @override
  void dispose() {
    _publisher.close();
    super.dispose();
  }

  Future<void> _initialLoad() async {
    if (_categoryCache.categories.isEmpty) await _categoryCache.load();
    await _run((token) async {
      final categoriesProvider = context.read<CategoriesProvider>();
      final hasCategories =
          _categoryCache.categories.isNotEmpty || categoriesProvider.categories.isNotEmpty;
      if (!hasCategories) unawaited(categoriesProvider.fetchCategories(accessToken: token));
      await _loadGroups(token);
    });
  }

  void _showMessage(String message) => _messenger
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(message)));

  void _showError(String message) => _messenger
    ..clearSnackBars()
    ..showError(message);

  /// Runs one request at a time, so that no answer is older than a change.
  Future<void> _run(Future<void> Function(String token) action) async {
    if (_isBusy || !mounted) return;
    setState(() => _isBusy = true);
    try {
      final loader = widget.accessTokenLoader ?? context.read<AuthProvider>().getValidAccessToken;
      final token = await loader();
      if (!mounted) return;
      if (token != null) return await action(token);

      _showError(QuickCategorizeStrings.of(context).signInAgain);
      if (!_hasLoaded) setState(() => _loadError = const ForkApiException(401));
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Replaces the queue. Shows [firstIds]' group first, if it is there.
  Future<void> _loadGroups(String token, {Set<String> firstIds = const {}}) async {
    final skippedIds = {for (final ids in _skipped) ...ids};
    bool isSkipped(CategorizeGroup group) => group.ids.every(skippedIds.contains);

    try {
      // From the start, as skipped groups can be anywhere among the others
      var offset = 0;
      var page = await _service.fetchGroups(accessToken: token, offset: offset);
      while (page.hasMore && page.groups.every(isSkipped)) {
        offset += page.groups.length;
        page = await _service.fetchGroups(accessToken: token, offset: offset);
      }
      if (!mounted) return;

      final groups = page.groups.where((group) => !isSkipped(group)).toList();
      bool isFirst(CategorizeGroup group) => group.ids.any(firstIds.contains);
      setState(() {
        _queue = [...groups.where(isFirst), ...groups.where((group) => !isFirst(group))];
        _matches = null;
        _uncategorizedCount = page.uncategorizedCount;
        _totalCount = max(_totalCount, page.uncategorizedCount);
        _recentCategoryIds = page.recentCategoryIds;
        _canCreateRules = page.canCreateRules;
        _hasLoaded = true;
        _loadError = null;
        _isOutcomeUnknown = false;
        _presentGroup();
      });
    } on ForkApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _queue = const [];
        _matches = null;
        _loadError = e;
      });
    }
  }

  void _presentGroup({bool isRemainder = false}) {
    final group = _group;
    _selectedIds = group?.ids ?? const {};
    final isWorthARule = group != null && group.totalCount > 1 && group.isFoundByRule;
    _createsRule = _canCreateRules && isWorthARule && !isRemainder && !_isRequested(group);
  }

  bool _isRequested(CategorizeGroup group) => _requestedRules.contains(_ruleKeyOf(group));

  void _setSelected(Set<String> ids) {
    setState(() {
      _selectedIds = ids;
      // As on the web: a rule would also cover what was just left out
      _createsRule = false;
    });
  }

  void _toggle(String id) {
    final isSelected = _selectedIds.contains(id);
    _setSelected(isSelected ? _selectedIds.difference({id}) : {..._selectedIds, id});
  }

  Future<void> _skip() async {
    if (_isBusy || _queue.isEmpty) return;
    setState(() {
      _skipped = [..._skipped, _queue.first.ids];
      _queue = _queue.skip(1).toList();
      _matches = null;
      _presentGroup();
    });
    if (_queue.isEmpty) await _run(_loadGroups);
  }

  Future<void> _startOver() async {
    if (_isBusy) return;
    setState(() => _skipped = const []);
    await _run(_loadGroups);
  }

  Future<void> _changeRuleText(CategorizeGroup group) async {
    final ruleText = await askForRuleText(context, current: group.ruleText);
    if (ruleText == null || ruleText == group.ruleText || !mounted) return;

    final strings = QuickCategorizeStrings.of(context);
    await _run((token) async {
      try {
        final matches = await _service.fetchMatches(
          accessToken: token,
          ruleText: ruleText,
          isIncome: group.isIncome,
        );
        if (!mounted) return;
        if (matches.transactions.isEmpty) return _showMessage(strings.noMatches(ruleText));
        setState(() {
          _matches = matches;
          _presentGroup();
          _createsRule = _canCreateRules && !_isRequested(matches);
        });
      } on ForkApiException catch (e) {
        if (mounted) _showError(strings.failure(e, fallback: strings.loadFailed));
      }
    });
  }

  Future<void> _chooseCategory(List<models.Category> categories) async {
    final picked = await showCategoryPicker(
      context,
      categories: categories,
      offersUncategorized: false,
    );
    final category = picked?.category;
    if (category != null) await _assign(category);
  }

  Future<void> _assign(models.Category category) async {
    final group = _group;
    if (group == null || _selectedIds.isEmpty || !mounted) return;
    final strings = QuickCategorizeStrings.of(context);
    final selectedIds = _selectedIds;
    final ruleText = _createsRule ? group.ruleText : null;

    await _run((token) async {
      final CategorizeOutcome outcome;
      try {
        outcome = await _service.categorize(
          accessToken: token,
          categoryId: category.id,
          transactionIds: selectedIds,
          isIncome: group.isIncome,
          ruleText: ruleText,
        );
      } on ForkApiException catch (e) {
        final mayHaveRule = ruleText != null && e.mayHaveSucceeded;
        if (mayHaveRule) _requestedRules = {..._requestedRules, _ruleKeyOf(group)};
        return _recover(e, token, strings, fallback: strings.saveFailed);
      }

      unawaited(
        _publisher.publish(
          accessToken: token,
          transactionIds: outcome.categorizedIds,
          category: category,
        ),
      );
      if (!mounted) return;

      _applyOutcome(outcome, category);
      if (outcome.hasRuleFailed) {
        _showError(strings.ruleFailed);
      } else if (outcome.skippedIds.isNotEmpty) {
        _showMessage(strings.leftAlone(outcome.skippedIds.length));
      }
      if (_queue.isEmpty) await _loadGroups(token);
    });
  }

  void _applyOutcome(CategorizeOutcome outcome, models.Category category) {
    final handledIds = {...outcome.categorizedIds, ...outcome.skippedIds};
    final undoToken = outcome.undoToken;
    CategorizeGroup? withoutHandled(CategorizeGroup? group) {
      final rest = group?.without(handledIds);
      return rest == null || rest.transactions.isEmpty ? null : rest;
    }

    // The rest of a very large group is still on the server
    final isPartOfGroup =
        [_matches, ..._queue].nonNulls.map((group) => group.without(handledIds)).any(
              (rest) => rest.transactions.isEmpty && rest.notShownCount > 0,
            );
    final current = _group;
    final ruleKey = current == null || outcome.ruleName == null ? null : _ruleKeyOf(current);
    setState(() {
      if (ruleKey != null) _requestedRules = {..._requestedRules, ruleKey};
      _matches = withoutHandled(_matches);
      _queue = isPartOfGroup ? const [] : _queue.map(withoutHandled).nonNulls.toList();
      _uncategorizedCount = outcome.uncategorizedCount;
      if (undoToken != null) {
        _undoable = _Undoable(
          count: outcome.categorizedIds.length,
          categoryName: category.name,
          ruleName: outcome.ruleName,
          ruleKey: ruleKey,
          token: undoToken,
        );
      }
      final isRemainder =
          current != null && (_group?.ids.any(current.ids.contains) ?? false);
      _presentGroup(isRemainder: isRemainder);
    });
  }

  Future<void> _undo(_Undoable undoable) async {
    final strings = QuickCategorizeStrings.of(context);
    await _run((token) async {
      final UndoOutcome outcome;
      try {
        outcome = await _service.undo(accessToken: token, undoToken: undoable.token);
      } on ForkApiException catch (e) {
        final isOver = e.errorCode == 'undo_expired' || e.mayHaveSucceeded;
        if (isOver && mounted) setState(() => _undoable = null);
        return _recover(e, token, strings, fallback: strings.undoFailed);
      }

      unawaited(
        _publisher.publish(
          accessToken: token,
          transactionIds: outcome.restoredIds,
          category: null,
        ),
      );
      if (!mounted) return;

      setState(() {
        _undoable = null;
        if (!outcome.isRuleKept) _requestedRules = _requestedRules.difference({undoable.ruleKey});
        _skipped = _skipped
            .where((ids) => ids.intersection(outcome.restoredIds).isEmpty)
            .toList();
      });
      _showMessage([
        if (outcome.restoredIds.isNotEmpty) strings.undone,
        if (outcome.skippedIds.isNotEmpty) strings.leftAlone(outcome.skippedIds.length),
        if (outcome.isRuleKept) strings.ruleKept,
        if (outcome.hadRuleRun) strings.ruleHadRun,
      ].join('. '));
      await _loadGroups(token, firstIds: outcome.restoredIds);
    });
  }

  Future<void> _recover(
    ForkApiException error,
    String token,
    QuickCategorizeStrings strings, {
    required String fallback,
  }) async {
    final mayBeSaved = error.mayHaveSucceeded;
    if (mayBeSaved) unawaited(_publisher.publishUnknown(accessToken: token));
    if (!mayBeSaved) return _showError(strings.failure(error, fallback: fallback));
    if (!mounted) return _showError(strings.mayBeSaved);

    setState(() => _isOutcomeUnknown = true);
    await _loadGroups(token);
    if (mounted && _loadError == null) _showError(strings.outcomeUnknown);
  }

  @override
  Widget build(BuildContext context) {
    final strings = QuickCategorizeStrings.of(context);
    final provided = context.watch<CategoriesProvider>().categories;
    // The provider only has the first page
    final categories = _categoryCache.categories.isNotEmpty ? _categoryCache.categories : provided;
    final categoriesById = {for (final category in categories) category.id: category};
    final undoable = _undoable;
    final group = _group;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
        title: SyncStatusTitle(title: strings.title),
      ),
      body: Column(
        children: [
          SizedBox(height: 4, child: _isBusy ? const LinearProgressIndicator() : null),
          if (undoable != null) _buildUndo(undoable, strings),
          Expanded(child: _buildBody(group, strings)),
        ],
      ),
      bottomNavigationBar: group == null || _loadError != null
          ? null
          : CategorizeActions(
              recentCategories: [
                for (final id in _recentCategoryIds)
                  if (categoriesById[id] case final category?) category,
              ],
              onAssign: _isBusy || _selectedIds.isEmpty ? null : _assign,
              onChooseCategory: _isBusy || _selectedIds.isEmpty || categories.isEmpty
                  ? null
                  : () => _chooseCategory(categories),
              onSkip: _isBusy ? null : _skip,
            ),
    );
  }

  Widget _buildUndo(_Undoable undoable, QuickCategorizeStrings strings) {
    final ruleName = undoable.ruleName;
    return Padding(
      padding: const EdgeInsets.only(top: SureSpacing.md),
      child: RowGroup(
        rows: [
          ListTile(
            leading: const Icon(Icons.check_circle_outline),
            title: Text(
              strings.categorized(undoable.count, undoable.categoryName),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: ruleName == null
                ? null
                : Text(strings.ruleCreated(ruleName), maxLines: 2, overflow: TextOverflow.ellipsis),
            trailing: TextButton(
              onPressed: _isBusy ? null : () => _undo(undoable),
              child: Text(AppLocalizations.of(context).commonUndo),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(CategorizeGroup? group, QuickCategorizeStrings strings) {
    final error = _loadError;
    if (error != null) {
      final reason = strings.failure(error, fallback: strings.loadFailed);
      return CategorizeNotice(
        icon: error.isNetworkError ? Icons.cloud_off_outlined : Icons.error_outline,
        title: _isOutcomeUnknown ? strings.mayBeSaved : reason,
        text: _isOutcomeUnknown ? reason : null,
        actionLabel: AppLocalizations.of(context).commonTryAgain,
        onAction: _isBusy ? null : () => _run(_loadGroups),
      );
    }
    if (group == null) {
      if (!_hasLoaded || _isBusy) return const Center(child: CircularProgressIndicator());
      return _buildEnd(strings);
    }

    final categorizedCount = _totalCount - _uncategorizedCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: SureSpacing.xl, vertical: SureSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(strings.remaining(_uncategorizedCount)),
              const SizedBox(height: SureSpacing.xs),
              LinearProgressIndicator(value: _totalCount == 0 ? 0 : categorizedCount / _totalCount),
            ],
          ),
        ),
        Expanded(
          child: CategorizeGroupView(
            // Starts the next group at its top
            key: ValueKey((group.name, group.isIncome, group.transactions.first.id)),
            group: group,
            selectedIds: _selectedIds,
            createsRule: _createsRule,
            onToggle: _isBusy ? null : _toggle,
            onSelect: _isBusy ? null : _setSelected,
            onCreatesRuleChanged:
                _isBusy ? null : (createsRule) => setState(() => _createsRule = createsRule),
            onChangeRuleText: _isBusy ? null : () => _changeRuleText(group),
            offersRule: _canCreateRules,
            isRuleRequested: _isRequested(group),
          ),
        ),
      ],
    );
  }

  Widget _buildEnd(QuickCategorizeStrings strings) {
    if (_uncategorizedCount == 0) {
      return CategorizeNotice(
        icon: Icons.task_alt,
        iconColor: SureColors.of(context).palette.success,
        title: strings.allDone,
        text: strings.allDoneDescription,
      );
    }
    return CategorizeNotice(
      icon: Icons.task_alt,
      iconColor: SureColors.of(context).palette.success,
      title: strings.endReached,
      text: strings.remaining(_uncategorizedCount),
      actionLabel: strings.startOver,
      onAction: _startOver,
    );
  }
}
