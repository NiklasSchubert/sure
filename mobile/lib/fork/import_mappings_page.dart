import 'package:flutter/material.dart';

import '../theme/sure_colors.dart';
import '../theme/sure_spacing.dart';
import 'api/fork_api_client.dart';
import 'import_export_widgets.dart';
import 'import_paged_rows.dart';
import 'import_setup.dart';
import 'import_setup_page.dart';
import 'list_page_parts.dart';
import 'paged_entries.dart';
import 'sheet_body.dart';
import 'strings/import_setup_strings.dart';

/// Where the values of one column go: categories, tags, accounts or account types.
class ImportMappingsPage extends StatefulWidget {
  final ImportSetup setup;
  final String step;
  final ImportSetupService service;
  final SetupNavigation navigation;

  /// Brings the counts of [setup] up to date.
  final Future<void> Function() onChanged;

  const ImportMappingsPage({
    super.key,
    required this.setup,
    required this.step,
    required this.service,
    required this.navigation,
    required this.onChanged,
  });

  @override
  State<ImportMappingsPage> createState() => _ImportMappingsPageState();
}

class _ImportMappingsPageState extends State<ImportMappingsPage> with ServerScreen {
  late final _mappings = PagedEntries<ImportMapping, MappingChoices>(
    loadPage: (token, page) => widget.service.fetchMappings(
      accessToken: token,
      id: widget.setup.id,
      step: widget.step,
      page: page,
    ),
    idOf: (mapping) => mapping.id,
  )..addListener(_onLoaded);
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reload());
  }

  @override
  void dispose() {
    _mappings.dispose();
    super.dispose();
  }

  void _onLoaded() => setState(() {});

  Future<void> _reload() async {
    final token = await accessToken();
    if (!mounted) return;
    token == null ? _mappings.fail(const ForkApiException(401)) : await _mappings.reload(token);
  }

  Future<void> _loadMore() async {
    final token = await accessToken();
    if (token != null && mounted) await _mappings.loadMore(token);
  }

  Future<void> _open(ImportMapping mapping, MappingChoices choices) async {
    final choice = await showModalBottomSheet<_Choice>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _TargetSheet(mapping: mapping, step: widget.step, choices: choices),
    );
    if (choice == null || !mounted || _isBusy) return;

    setState(() => _isBusy = true);
    final strings = ImportSetupStrings.of(context);
    try {
      final token = await accessToken();
      if (token == null) return;
      final changed = await widget.service.choose(
        accessToken: token,
        id: widget.setup.id,
        mappingId: mapping.id,
        targetId: choice.targetId,
        creates: choice.creates,
      );
      if (!mounted) return;
      _mappings.replace(changed);
      await widget.onChanged();
    } on ForkApiException catch (e) {
      showError(e.mayHaveSucceeded ? strings.noAnswer : strings.failure(e));
      if (mounted && !e.wasNeverSent) await _reload();
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ImportSetupStrings.of(context);
    final step = widget.setup.mappingSteps.where((step) => step.name == widget.step).firstOrNull;
    final openCount = step?.openValuesCount ?? 0;
    return ImportSetupPage(
      navigation: widget.navigation,
      question: strings.mappingQuestion(widget.step),
      explanation: openCount > 0 ? strings.openValues(openCount) : null,
      onRefresh: _reload,
      slivers: pagedSlivers(
        context,
        list: _mappings,
        strings: strings,
        emptyText: strings.noRows,
        onReload: _reload,
        onMore: _loadMore,
        rowBuilder: (mapping) => _buildRow(mapping, strings),
      ),
    );
  }

  Widget _buildRow(ImportMapping mapping, ImportSetupStrings strings) {
    final choices = _mappings.overview;
    final palette = SureColors.of(context).palette;
    return ListTile(
      title: Text(
        mapping.value.isEmpty ? strings.unassignedRows(mapping.rowsCount) : mapping.value,
      ),
      subtitle: Text(
        '→ ${_targetText(mapping, strings)}',
        style: mapping.isOpen ? TextStyle(color: palette.destructive) : null,
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: _isBusy || choices == null ? null : () => _open(mapping, choices),
    );
  }

  String _targetText(ImportMapping mapping, ImportSetupStrings strings) {
    final target = mapping.target;
    if (mapping.isOpen) return strings.needsChoice;
    if (target != null) return _nameOf(target.id, target.name, widget.step, strings);
    return mapping.isCreated ? strings.createNew : strings.staysEmpty;
  }
}

/// Account types have a key where others have a name.
String _nameOf(String id, String name, String step, ImportSetupStrings strings) =>
    step == 'account_types' ? strings.accountType(id) : name;

/// Neither leaves the value empty.
typedef _Choice = ({String? targetId, bool creates});

class _TargetSheet extends StatefulWidget {
  final ImportMapping mapping;
  final String step;
  final MappingChoices choices;

  const _TargetSheet({required this.mapping, required this.step, required this.choices});

  @override
  State<_TargetSheet> createState() => _TargetSheetState();
}

class _TargetSheetState extends State<_TargetSheet> {
  static const _searchableFrom = 10;

  String _query = '';

  @override
  Widget build(BuildContext context) {
    final strings = ImportSetupStrings.of(context);
    final mapping = widget.mapping;
    final isOptional = widget.step == 'categories' || widget.step == 'tags';
    final canCreate = widget.choices.createsRecords && mapping.value.isNotEmpty;
    final options = widget.choices.options;
    final names = {
      for (final option in options)
        option.id: _nameOf(option.id, option.name, widget.step, strings),
    };
    final found = options.where((option) => _matches(option, names)).toList();
    final fixedRows = [
      if (canCreate)
        ListTile(
          leading: const Icon(Icons.add),
          title: Text(strings.createNew),
          subtitle: Text(mapping.value),
          selected: mapping.isCreated,
          onTap: () => Navigator.pop<_Choice>(context, (targetId: null, creates: true)),
        ),
      if (isOptional)
        ListTile(
          leading: const Icon(Icons.block),
          title: Text(strings.leaveEmpty),
          selected: mapping.target == null && !mapping.isCreated,
          onTap: () => Navigator.pop<_Choice>(context, (targetId: null, creates: false)),
        ),
    ];

    return SheetBody(
      title: mapping.value.isEmpty ? strings.unassignedRows(mapping.rowsCount) : mapping.value,
      fillsHeight: options.length >= _searchableFrom,
      slivers: [
        if (fixedRows.isNotEmpty)
          SheetRows(count: fixedRows.length, rowBuilder: (_, index) => fixedRows[index]),
        const SliverToBoxAdapter(child: SizedBox(height: SureSpacing.xl)),
        SheetRows(
          count: found.length,
          rowBuilder: (_, index) => _buildOption(found[index], names),
        ),
      ],
      children: [
        if (isOptional && !widget.choices.createsRecords) Text(strings.guestsCannotCreate),
        if (options.length >= _searchableFrom)
          Padding(
            padding: const EdgeInsets.only(top: SureSpacing.md),
            child: TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: strings.search,
              ),
              onChanged: (query) => setState(() => _query = query.trim().toLowerCase()),
            ),
          ),
        if (found.isEmpty) ...[
          const SizedBox(height: SureSpacing.md),
          Text(strings.nothingFound),
        ],
      ],
    );
  }

  bool _matches(MappingOption option, Map<String, String> names) =>
      '${option.parentName ?? ''} ${names[option.id]}'.toLowerCase().contains(_query);

  Widget _buildOption(MappingOption option, Map<String, String> names) {
    final parentName = option.parentName;
    return ListTile(
      title: Text(names[option.id] ?? option.name),
      subtitle: parentName == null ? null : Text(parentName),
      selected: widget.mapping.target?.id == option.id,
      onTap: () => Navigator.pop<_Choice>(context, (targetId: option.id, creates: false)),
    );
  }
}
