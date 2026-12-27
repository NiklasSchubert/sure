import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/auth_provider.dart';
import '../providers/privacy_provider.dart';
import '../theme/sure_spacing.dart';
import 'api/fork_api_client.dart';
import 'bank_sync_scope.dart';
import 'collapsing_page.dart';
import 'list_page_parts.dart';
import 'rule_cache.dart';
import 'rule_descriptions.dart';
import 'rule_form_screen.dart';
import 'rule_group_sheet.dart';
import 'rule_list_rows.dart';
import 'rule_matches_sheet.dart';
import 'rule_runs_screen.dart';
import 'rule_service.dart';
import 'snack_bars.dart';
import 'strings/rule_strings.dart';
import 'transaction_rule.dart';

enum _Addition { rule, group }

enum _PageAction { changeOrder, runAll, runs, clearAiCache, deleteAll }

/// The family's transaction rules in the order they run in.
class RulesScreen extends StatefulWidget {
  final RuleService? service;
  final RuleCache? cache;
  final Future<String?> Function()? accessTokenLoader;

  const RulesScreen({super.key, this.service, this.cache, this.accessTokenLoader});

  @override
  State<RulesScreen> createState() => _RulesScreenState();
}

class _RulesScreenState extends State<RulesScreen> {
  late final RuleService _service = widget.service ?? RuleService();
  late final RuleCache _cache = widget.cache ?? RuleCache();

  // Null until a list was loaded, now or earlier
  RuleLayout? _layout;
  Map<String, RuleRun> _lastRunByRule = const {};
  ForkApiException? _failure;
  bool _isLoading = true;
  int _latestLoad = 0;
  bool _isBusy = false;
  bool _isSorting = false;
  String _query = '';

  /// The rule or group whose change is on its way.
  String? _changingId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialLoad());
  }

  Future<void> _initialLoad() async {
    final cached = await _cache.load();
    if (!mounted) return;
    if (cached != null) setState(() => _layout = RuleLayout.fromJson(cached));
    await _refresh();
  }

  /// @throws [ForkApiException]
  Future<String> _accessToken() async {
    final loader = widget.accessTokenLoader ?? context.read<AuthProvider>().getValidAccessToken;
    final token = await loader();
    if (token == null) throw const ForkApiException(401);
    return token;
  }

  Future<void> _refresh() async {
    final load = ++_latestLoad;
    bool isOutdated() => !mounted || load != _latestLoad;
    try {
      final token = await _accessToken();
      final layout = await _service.fetchLayout(accessToken: token);
      if (isOutdated()) return;
      setState(() {
        _layout = RuleLayout.fromJson(layout);
        _failure = null;
        _isLoading = false;
      });
      await _cache.save(layout);
      await _loadRuns(token, isOutdated);
    } on ForkApiException catch (e) {
      if (isOutdated()) return;
      setState(() {
        _failure = e;
        _isLoading = false;
      });
    }
  }

  // The list is complete without them
  Future<void> _loadRuns(String token, bool Function() isOutdated) async {
    try {
      final runs = (await _service.fetchRuns(accessToken: token)).map(RuleRun.fromJson);
      if (isOutdated()) return;
      final lastRuns = <String, RuleRun>{};
      for (final run in runs) {
        final ruleId = run.ruleId;
        if (ruleId != null) lastRuns.putIfAbsent(ruleId, () => run);
      }
      setState(() => _lastRunByRule = lastRuns);
    } on ForkApiException {
      return;
    }
  }

  /// Runs [action] and loads the list again. Completes with why it failed.
  Future<String?> _attempt(
    Future<void> Function(String token) action, {
    String? changingId,
  }) async {
    final strings = RuleStrings.of(context);
    setState(() {
      _isBusy = true;
      _changingId = changingId;
    });
    try {
      await action(await _accessToken());
      if (mounted) await _refresh();
      return null;
    } on ForkApiException catch (e) {
      if (mounted && !e.isUnauthorized && !e.wasNeverSent) await _refresh();
      return strings.changeFailure(e);
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _changingId = null;
        });
      }
    }
  }

  /// Completes with whether it worked.
  Future<bool> _change(
    Future<void> Function(String token) action, {
    String? changingId,
    String? successText,
  }) async {
    if (_isBusy || !mounted) return false;
    final messenger = ScaffoldMessenger.of(context);
    final failure = await _attempt(action, changingId: changingId);
    if (failure != null) {
      messenger.showError(failure);
    } else if (successText != null) {
      messenger.showSnackBar(SnackBar(content: Text(successText)));
    }
    return failure == null;
  }

  Future<void> _switch(TransactionRule rule, bool isActive) async {
    final messenger = ScaffoldMessenger.of(context);
    final stayedOff = RuleStrings.of(context).stayedOff;
    await _change(changingId: rule.id, (token) async {
      final saved = await _service.save(
        accessToken: token,
        id: rule.id,
        definition: {'active': isActive},
      );
      if (saved.stayedOff) messenger.showError(stayedOff);
    });
  }

  Future<void> _openForm([TransactionRule? rule]) async {
    final isAlreadyLeaving = ModalRoute.of(context)?.isCurrent == false;
    if (isAlreadyLeaving) return;

    final saved = await Navigator.push(
      context,
      BankSyncScope.route<SavedRule>(
        context,
        (_) => RuleFormScreen(
          rule: rule,
          service: _service,
          accessTokenLoader: widget.accessTokenLoader,
        ),
      ),
    );
    if (!mounted) return;
    // Also without an answer, as it can have been saved all the same
    await _refresh();
    if (saved == null || !mounted) return;
    if (saved.stayedOff) {
      ScaffoldMessenger.of(context).showError(RuleStrings.of(context).stayedOff);
    }
    if (rule == null) await _offerFirstRun(saved.rule);
  }

  // As on the web, a new rule is off until it was run or switched on
  Future<void> _offerFirstRun(TransactionRule rule) async {
    final hasRun = await _run(rule);
    if (hasRun || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(RuleStrings.of(context).newRuleIsOff)),
    );
  }

  /// Completes with whether the user agreed.
  Future<bool> _run(TransactionRule rule) async {
    final strings = RuleStrings.of(context);
    final agreed = await showRuleMatches(
      context,
      title: strings.runQuestion(ruleTitle(rule, strings)),
      load: () async => _service.previewRun(accessToken: await _accessToken(), id: rule.id),
      runExplanation: strings.runExplanation,
    );
    if (!agreed) return false;
    await _change(
      (token) => _service.run(accessToken: token, id: rule.id),
      changingId: rule.id,
      successText: strings.runQueued,
    );
    return true;
  }

  Future<void> _runAll() async {
    final strings = RuleStrings.of(context);
    final agreed = await showRuleMatches(
      context,
      title: strings.runAllQuestion,
      load: () async => _service.previewRunOfAll(accessToken: await _accessToken()),
      runExplanation: strings.runAllExplanation,
    );
    if (!agreed) return;
    await _change(
      (token) => _service.runAll(accessToken: token),
      successText: strings.runQueued,
    );
  }

  Future<bool> _confirm({
    required String question,
    required String explanation,
    required String action,
    bool isDestructive = true,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(question),
        content: Text(explanation),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(AppLocalizations.of(context).commonCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: isDestructive
                ? TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error)
                : null,
            child: Text(action),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _delete(TransactionRule rule) async {
    final strings = RuleStrings.of(context);
    final confirmed = await _confirm(
      question: strings.deleteQuestion(ruleTitle(rule, strings)),
      explanation: strings.deleteExplanation,
      action: AppLocalizations.of(context).commonDelete,
    );
    if (!confirmed) return;
    await _change(
      (token) => _service.delete(accessToken: token, id: rule.id),
      changingId: rule.id,
    );
  }

  Future<void> _deleteAll(RuleLayout layout) async {
    final strings = RuleStrings.of(context);
    final count = layout.items.fold(0, (sum, item) => sum + item.rules.length);
    final confirmed = await _confirm(
      question: strings.deleteAllQuestion,
      explanation: strings.deleteAllExplanation(count),
      action: AppLocalizations.of(context).commonDelete,
    );
    if (confirmed) await _change((token) => _service.deleteAll(accessToken: token));
  }

  Future<void> _clearAiCache() async {
    final strings = RuleStrings.of(context);
    final confirmed = await _confirm(
      question: strings.clearAiCacheQuestion,
      explanation: strings.clearAiCacheExplanation,
      action: strings.reset,
      isDestructive: false,
    );
    if (!confirmed) return;
    await _change(
      (token) => _service.clearAiCache(accessToken: token),
      successText: strings.aiCacheCleared,
    );
  }

  Future<void> _createGroup() => showRuleGroupSheet(
        context,
        title: RuleStrings.of(context).newGroup,
        onSave: (name) =>
            _attempt((token) => _service.createGroup(accessToken: token, name: name)),
      );

  Future<void> _renameGroup(RuleGroup group) => showRuleGroupSheet(
        context,
        title: RuleStrings.of(context).renameGroup,
        initialName: group.name,
        onSave: (name) => _attempt(
          (token) => _service.renameGroup(accessToken: token, id: group.id, name: name),
          changingId: group.id,
        ),
      );

  Future<void> _switchGroup(RuleGroup group, {required bool isActive}) async {
    final strings = RuleStrings.of(context);
    final messenger = ScaffoldMessenger.of(context);
    await _change(changingId: group.id, (token) async {
      final unchanged = await _service.switchGroup(
        accessToken: token,
        id: group.id,
        active: isActive,
      );
      if (unchanged > 0) messenger.showError(strings.notSwitched(unchanged));
    });
  }

  Future<void> _deleteGroup(RuleGroup group) async {
    final strings = RuleStrings.of(context);
    final confirmed = await _confirm(
      question: strings.deleteQuestion(group.name),
      explanation: strings.deleteGroupExplanation,
      action: strings.deleteGroup,
    );
    if (!confirmed) return;
    await _change(
      (token) => _service.deleteGroup(accessToken: token, id: group.id),
      changingId: group.id,
    );
  }

  /// Shows [reordered] at once, and [previous] again when it was not saved.
  Future<void> _saveOrder(
    RuleLayout previous,
    RuleLayout reordered,
    Future<void> Function(String token) save,
  ) async {
    setState(() => _layout = reordered);
    final isSaved = await _change(save);
    final wasReloaded = !identical(_layout, reordered);
    if (!isSaved && !wasReloaded && mounted) setState(() => _layout = previous);
  }

  void _moveItem(RuleLayout layout, int from, int to) {
    final items = movedInList(layout.items, from, to);
    _saveOrder(
      layout,
      layout.withItems(items),
      (token) => _service.saveOrder(
        accessToken: token,
        keys: [for (final item in items) item.key],
      ),
    );
  }

  void _moveInGroup(RuleLayout layout, RuleListItem moved, int from, int to) {
    final group = moved.group;
    if (group == null) return;
    final rules = movedInList(moved.rules, from, to);
    _saveOrder(
      layout,
      layout.withItems([
        for (final item in layout.items)
          if (item.key == moved.key) item.withRules(rules) else item,
      ]),
      (token) => _service.saveGroupOrder(
        accessToken: token,
        id: group.id,
        ruleIds: [for (final rule in rules) rule.id],
      ),
    );
  }

  void _openRuns() {
    Navigator.push(
      context,
      BankSyncScope.route<void>(
        context,
        (_) => RuleRunsScreen(service: _service, accessTokenLoader: widget.accessTokenLoader),
      ),
    );
  }

  void _onPageAction(_PageAction action, RuleLayout layout) => switch (action) {
        _PageAction.changeOrder => setState(() {
              _isSorting = true;
              _query = '';
            }),
        _PageAction.runAll => _runAll(),
        _PageAction.runs => _openRuns(),
        _PageAction.clearAiCache => _clearAiCache(),
        _PageAction.deleteAll => _deleteAll(layout),
      };

  @override
  Widget build(BuildContext context) {
    final strings = RuleStrings.of(context);
    final layout = _layout;
    final isCurrent = !_isLoading && _failure == null;
    final canChange = (layout?.canEdit ?? false) && isCurrent && !_isBusy;
    final isWorking = layout != null && (_isBusy || _isLoading);

    return PopScope(
      canPop: !_isSorting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _isSorting = false);
      },
      child: CollapsingPage(
        title: strings.title,
        actions: layout == null ? const [] : _headerActions(layout, strings, canChange: canChange),
        belowHeader: isWorking ? const LinearProgressIndicator() : null,
        onRefresh: layout == null || _isSorting ? null : _refresh,
        slivers: layout == null
            ? [PageFill(child: _buildMissing(strings))]
            : _buildList(layout, strings, canChange: canChange),
      ),
    );
  }

  List<Widget> _headerActions(
    RuleLayout layout,
    RuleStrings strings, {
    required bool canChange,
  }) {
    if (_isSorting) {
      return [
        TextButton(
          onPressed: () => setState(() => _isSorting = false),
          child: Text(strings.done),
        ),
      ];
    }
    return [
      if (layout.canEdit)
        PopupMenuButton<_Addition>(
          icon: const Icon(Icons.add),
          tooltip: strings.add,
          enabled: canChange,
          onSelected: (addition) => switch (addition) {
            _Addition.rule => _openForm(),
            _Addition.group => _createGroup(),
          },
          itemBuilder: (_) => [
            PopupMenuItem(value: _Addition.rule, child: Text(strings.newRule)),
            PopupMenuItem(value: _Addition.group, child: Text(strings.newGroup)),
          ],
        ),
      PopupMenuButton<_PageAction>(
        tooltip: strings.moreActions,
        onSelected: (action) => _onPageAction(action, layout),
        itemBuilder: (_) => [
          if (layout.canEdit && layout.items.isNotEmpty) ...[
            _pageAction(_PageAction.changeOrder, strings.changeOrder, isEnabled: canChange),
            _pageAction(_PageAction.runAll, strings.runAll, isEnabled: canChange),
          ],
          _pageAction(_PageAction.runs, strings.recentRuns),
          if (layout.canEdit && layout.items.isNotEmpty) ...[
            _pageAction(_PageAction.clearAiCache, strings.clearAiCache, isEnabled: canChange),
            _pageAction(_PageAction.deleteAll, strings.deleteAll, isEnabled: canChange),
          ],
        ],
      ),
    ];
  }

  PopupMenuItem<_PageAction> _pageAction(
    _PageAction action,
    String label, {
    bool isEnabled = true,
  }) =>
      PopupMenuItem(value: action, enabled: isEnabled, child: Text(label));

  Widget _buildMissing(RuleStrings strings) {
    final failure = _failure;
    if (_isLoading || failure == null) return const CircularProgressIndicator();
    return PageMessage.failed(
      isOffline: failure.isNetworkError,
      message: failure.isNetworkError
          ? strings.offlineWithoutList
          : strings.loadFailure(failure, strings.loadFailed),
      onRetry: _refresh,
    );
  }

  /// The items with a rule that is searched for, and of a group only those rules.
  List<RuleListItem> _foundItems(RuleLayout layout, RuleStrings strings) {
    final needle = _query.trim().toLowerCase();
    if (needle.isEmpty) return layout.items;

    final hideAmounts = context.watch<PrivacyProvider>().hidden;
    bool isFound(TransactionRule rule) =>
        strings.searchText(rule, hideAmounts: hideAmounts).toLowerCase().contains(needle);
    return [
      for (final item in layout.items)
        if (item.rules.any(isFound)) item.withRules(item.rules.where(isFound).toList()),
    ];
  }

  List<Widget> _buildList(RuleLayout layout, RuleStrings strings, {required bool canChange}) {
    final failure = _failure;
    final notice = switch (failure) {
      null when _isSorting => PageNotice(icon: Icons.swap_vert, text: strings.orderHint),
      null when !layout.canEdit =>
        PageNotice(icon: Icons.visibility_outlined, text: strings.readOnlyHint),
      null => null,
      _ => PageNotice(
          icon: Icons.cloud_off,
          text: failure.isNetworkError
              ? strings.offline
              : strings.loadFailure(failure, strings.loadFailed),
          onRetry: _refresh,
        ),
    };
    final canSearch = layout.items.isNotEmpty && !_isSorting;
    final found = _foundItems(layout, strings);
    return [
      SliverToBoxAdapter(
        child: Column(
          children: [
            if (notice != null) notice,
            if (canSearch)
              ListSearchField(
                key: const ValueKey('search'),
                hint: strings.searchRules,
                onChanged: (query) => setState(() => _query = query),
              ),
          ],
        ),
      ),
      if (layout.items.isEmpty)
        PageFill(
          child: PageMessage(
            icon: Icons.rule,
            title: strings.empty,
            text: strings.emptyHint,
          ),
        )
      else if (_isSorting)
        RuleSortingList(
          items: layout.items,
          isEnabled: canChange,
          onMoved: (from, to) => _moveItem(layout, from, to),
          onMovedInGroup: (item, from, to) => _moveInGroup(layout, item, from, to),
        )
      else if (found.isEmpty)
        PageFill(child: PageMessage(icon: Icons.search_off, title: strings.noMatchingRules))
      else
        SliverPadding(
          padding: const EdgeInsets.only(bottom: SureSpacing.huge),
          sliver: SliverList.builder(
            itemCount: found.length,
            itemBuilder: (_, index) => _item(layout, found[index], canChange: canChange),
          ),
        ),
    ];
  }

  /// [found] can lack rules of its group that are not searched for.
  Widget _item(RuleLayout layout, RuleListItem found, {required bool canChange}) {
    Widget row(TransactionRule rule) => RuleRow(
          key: ValueKey(rule.id),
          rule: rule,
          lastRun: _lastRunByRule[rule.id],
          hasMenu: layout.canEdit,
          isEnabled: canChange,
          isChanging: _changingId == rule.id,
          onSwitched: (isActive) => _switch(rule, isActive),
          onEdit: () => _openForm(rule),
          onRun: () => _run(rule),
          onDelete: () => _delete(rule),
        );

    final group = found.group;
    if (group == null) return RuleCard(child: row(found.rules.single));
    final isSearching = _query.trim().isNotEmpty;
    return RuleCard(
      child: RuleGroupRows(
        // A search opens the groups it finds, and leaves them as they were
        key: isSearching ? ValueKey(found.key) : PageStorageKey(found.key),
        item: layout.items.firstWhere((item) => item.key == found.key),
        hasMenu: layout.canEdit,
        isEnabled: canChange,
        isChanging: _changingId == group.id,
        onSwitched: (isActive) => _switchGroup(group, isActive: isActive),
        onRename: () => _renameGroup(group),
        onDelete: () => _deleteGroup(group),
        rows: found.rules.map(row).toList(),
      ),
    );
  }
}
