import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/auth_provider.dart';
import 'api/fork_api_client.dart';
import 'bank_sync_scope.dart';
import 'managed_merchant.dart';
import 'merchant_cache.dart';
import 'merchant_change_publisher.dart';
import 'merchant_delete_dialog.dart';
import 'merchant_edit_service.dart';
import 'merchant_form_screen.dart';
import 'merchant_logo.dart';
import 'merchant_merge.dart';
import 'strings/merchant_strings.dart';
import 'sync_status.dart';
import 'system_bar_inset.dart';

class MerchantsScreen extends StatefulWidget {
  final MerchantEditService? service;
  final MerchantCache? cache;
  final MerchantChangePublisher? publisher;
  final Future<String?> Function()? accessTokenLoader;

  const MerchantsScreen({
    super.key,
    this.service,
    this.cache,
    this.publisher,
    this.accessTokenLoader,
  });

  @override
  State<MerchantsScreen> createState() => _MerchantsScreenState();
}

class _MerchantsScreenState extends State<MerchantsScreen> {
  late final MerchantEditService _service = widget.service ?? MerchantEditService();
  late final MerchantCache _cache = widget.cache ?? MerchantCache.instance;
  late final MerchantChangePublisher _publisher;

  List<ManagedMerchant> _merchants = const [];
  String _query = '';
  bool _isLoading = true;
  bool _isOffline = false;
  bool _hasLoadFailed = false;
  bool _isBusy = false;
  int _latestLoad = 0;
  // Null while not selecting merchants to merge
  Set<String>? _selectedIds;

  @override
  void initState() {
    super.initState();
    // Kept, so a change is still published when the user leaves meanwhile
    _publisher = widget.publisher ?? MerchantChangePublisher.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialLoad());
  }

  Future<void> _initialLoad() async {
    await _cache.load();
    if (!mounted) return;
    setState(() => _merchants = _cache.merchants);
    await _refresh();
  }

  Future<String?> _accessToken() async {
    final loader = widget.accessTokenLoader ?? context.read<AuthProvider>().getValidAccessToken;
    final token = await loader();
    if (token == null && mounted) _showMessage(MerchantStrings.of(context).signInAgain);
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
          _merchants = fetched;
          _isOffline = false;
          _hasLoadFailed = false;
        });
      }
      await _publisher.catchUp(accessToken: token, merchants: fetched);
    } on ForkApiException catch (e) {
      if (!mounted || load != _latestLoad) return;
      setState(() {
        _isOffline = e.isNetworkError;
        _hasLoadFailed = true;
      });
      final strings = MerchantStrings.of(context);
      if (!e.isNetworkError) _showMessage(e.isUnauthorized ? strings.signInAgain : strings.loadFailed);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _publishChange(String token, MerchantReplacements replacements) async {
    // A list requested before the change would undo it
    _latestLoad++;
    final current = withReplacements(_merchants, replacements);
    if (mounted) setState(() => _merchants = current);

    await _publisher.publish(accessToken: token, merchants: current, replacements: replacements);
    if (mounted) setState(() => _isBusy = false);
    await _load(token);
  }

  /// [write] completes with what became of the merchants it changed, and
  /// [expected] is that for the case that its answer gets lost. From there on
  /// everything runs to its end even when the user leaves.
  ///
  /// Completes with false when signed out, which the user has been told, or
  /// when another change is still running.
  ///
  /// @throws [ForkApiException]
  Future<bool> _change(
    Future<MerchantReplacements> Function(String token) write, {
    MerchantReplacements expected = const {},
  }) async {
    if (_isBusy) return false;
    setState(() => _isBusy = true);

    final token = await _accessToken();
    if (token == null) {
      if (mounted) setState(() => _isBusy = false);
      return false;
    }

    try {
      final replacements = await write(token);
      unawaited(_publishChange(token, replacements));
      return true;
    } on ForkApiException catch (e) {
      if (mounted) setState(() => _isBusy = false);
      if (_mayHaveSucceeded(e)) _publisher.expect(expected);
      // A refusal can also mean that the list is outdated
      if (!e.isUnauthorized) unawaited(_load(token));
      rethrow;
    }
  }

  // No answer, a gateway's error or an unreadable body
  static bool _mayHaveSucceeded(ForkApiException error) {
    final statusCode = error.statusCode;
    return statusCode == null || statusCode < 300 || statusCode >= 500;
  }

  Future<void> _changeFromList(
    Future<MerchantReplacements> Function(String token) write, {
    required MerchantReplacements expected,
  }) async {
    final strings = MerchantStrings.of(context);
    try {
      final changed = await _change(write, expected: expected);
      if (changed && mounted) setState(() => _selectedIds = null);
    } on ForkApiException catch (e) {
      if (mounted) _showMessage(strings.failure(e));
    }
  }

  void _openForm([ManagedMerchant? merchant]) {
    Navigator.of(context).push(
      BankSyncScope.route<void>(
        context,
        (_) => MerchantFormScreen(
          merchant: merchant,
          onSave: (draft) => merchant == null ? _create(draft) : _update(merchant, draft),
        ),
      ),
    );
  }

  Future<bool> _create(MerchantDraft draft) {
    return _change((token) async {
      final created = await _service.create(accessToken: token, draft: draft);
      return {created.id: MerchantReplacement.saved(created)};
    });
  }

  Future<bool> _update(ManagedMerchant merchant, MerchantDraft draft) async {
    final changes = draft.changesTo(merchant);
    if (changes.isEmpty) return true;

    // Changing it gives the family a copy, whose id only the answer tells
    final expected = {
      if (merchant.isFromProvider)
        merchant.id: MerchantReplacement.saved(ManagedMerchant(id: '', name: draft.name)),
    };
    return _change(expected: expected, (token) async {
      final saved = await _service.update(accessToken: token, id: merchant.id, changes: changes);
      return {merchant.id: MerchantReplacement.saved(saved)};
    });
  }

  Future<int?> _countTransactions(ManagedMerchant merchant) async {
    final token = await _accessToken();
    if (token == null) return null;
    return _service.countTransactions(accessToken: token, id: merchant.id);
  }

  Future<void> _delete(ManagedMerchant merchant) async {
    final confirmed = await confirmMerchantDeletion(
      context,
      merchant: merchant,
      transactionCount: _countTransactions(merchant),
    );
    if (!confirmed || !mounted) return;

    final replacements = {merchant.id: MerchantReplacement.deleted(merchant)};
    await _changeFromList(expected: replacements, (token) async {
      await _service.delete(accessToken: token, id: merchant.id);
      return replacements;
    });
  }

  Future<void> _mergeSelected() async {
    final selectedIds = _selectedIds ?? const {};
    final sources = sortedByName(_merchants.where((m) => selectedIds.contains(m.id)));
    if (sources.isEmpty) return;

    final target = await chooseMergeTarget(context, sources: sources, merchants: _merchants);
    if (target == null || !mounted) return;

    final expected = {for (final source in sources) source.id: MerchantReplacement.merged(target)};
    await _changeFromList(expected: expected, (token) async {
      final merged = await _service.merge(
        accessToken: token,
        targetId: target.id,
        sourceIds: [for (final source in sources) source.id],
      );
      return {for (final source in sources) source.id: MerchantReplacement.merged(merged)};
    });
  }

  void _toggleSelected(ManagedMerchant merchant) {
    final selected = _selectedIds ?? const {};
    final id = merchant.id;
    setState(() {
      _selectedIds = selected.contains(id) ? selected.difference({id}) : {...selected, id};
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = MerchantStrings.of(context);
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
                    tooltip: strings.mergeMerchants,
                    icon: const Icon(Icons.merge),
                    onPressed: canChange && _merchants.length > 1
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
                tooltip: strings.newMerchant,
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

  Widget _buildBody(MerchantStrings strings, bool canChange) {
    if (_isLoading && _merchants.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_hasLoadFailed && _merchants.isEmpty) {
      return _LoadFailed(onRetry: _refresh);
    }

    final needle = _query.trim().toLowerCase();
    final visible = sortedByName(_merchants.where((m) => m.name.toLowerCase().contains(needle)));

    return RefreshIndicator(
      onRefresh: _refresh,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverList.list(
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
                  child: Center(child: Text(strings.empty)),
                ),
            ],
          ),
          ..._buildGroup(
            strings.ownMerchants,
            visible.where((m) => !m.isFromProvider).toList(),
            canChange,
          ),
          ..._buildGroup(
            strings.providerMerchants,
            visible.where((m) => m.isFromProvider).toList(),
            canChange,
          ),
          // Keeps the last row clear of the add button
          SliverPadding(
            padding: _selectedIds == null
                ? const EdgeInsets.only(bottom: floatingButtonClearance).aboveSystemBar(context)
                : const EdgeInsets.only(bottom: 24),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildGroup(String title, List<ManagedMerchant> merchants, bool canChange) {
    if (merchants.isEmpty) return const [];
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(title, style: Theme.of(context).textTheme.labelMedium),
        ),
      ),
      SliverList.builder(
        itemCount: merchants.length,
        itemBuilder: (_, index) {
          final merchant = merchants[index];
          return _MerchantRow(
            merchant: merchant,
            isSelected: _selectedIds?.contains(merchant.id),
            onSelect: () => _toggleSelected(merchant),
            onEdit: canChange ? () => _openForm(merchant) : null,
            onDelete: canChange ? () => _delete(merchant) : null,
          );
        },
      ),
    ];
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
          Text(MerchantStrings.of(context).loadFailed),
          TextButton(
            onPressed: onRetry,
            child: Text(AppLocalizations.of(context).commonTryAgain),
          ),
        ],
      ),
    );
  }
}

class _MerchantRow extends StatelessWidget {
  final ManagedMerchant merchant;

  /// Null while not selecting.
  final bool? isSelected;
  final VoidCallback onSelect;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const _MerchantRow({
    required this.merchant,
    required this.isSelected,
    required this.onSelect,
    required this.onEdit,
    required this.onDelete,
  });

  // As the web shows it: `enable_banking` becomes "Enable Banking"
  static String _sourceName(String source) => source
      .split('_')
      .where((word) => word.isNotEmpty)
      .map((word) => word[0].toUpperCase() + word.substring(1))
      .join(' ');

  @override
  Widget build(BuildContext context) {
    const padding = EdgeInsets.only(left: 16, right: 8);
    final selected = isSelected;
    final avatar = MerchantAvatar(merchant: merchant);
    final title = Text(merchant.name);
    final source = merchant.source;
    final subtitle = source == null ? null : Text(_sourceName(source));

    if (selected != null) {
      return CheckboxListTile(
        contentPadding: padding,
        secondary: avatar,
        title: title,
        subtitle: subtitle,
        value: selected,
        onChanged: (_) => onSelect(),
      );
    }

    final isRemoval = merchant.isFromProvider;
    return ListTile(
      contentPadding: padding,
      leading: avatar,
      title: title,
      subtitle: subtitle,
      onTap: onEdit,
      trailing: IconButton(
        tooltip: isRemoval
            ? MerchantStrings.of(context).remove
            : AppLocalizations.of(context).commonDelete,
        icon: Icon(isRemoval ? Icons.link_off : Icons.delete_outline),
        onPressed: onDelete,
      ),
    );
  }
}
