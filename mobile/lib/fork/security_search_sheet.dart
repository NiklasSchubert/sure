import 'package:flutter/material.dart';

import 'account_trade.dart';
import 'system_bar_inset.dart';
import 'api/fork_api_client.dart';
import 'strings/trade_strings.dart';

/// The security of a new trade.
class SecurityChoice {
  final String label;

  /// How the request names it.
  final Map<String, String> fields;

  const SecurityChoice._(this.label, this.fields);

  factory SecurityChoice.found(FoundSecurity security) {
    final name = security.name;
    return SecurityChoice._(
      name == null ? security.ticker : '${security.ticker} · $name',
      {'ticker': security.id},
    );
  }

  /// One that no provider has to know.
  SecurityChoice.manual(String ticker) : this._(ticker, {'manual_ticker': ticker});
}

/// Completes with null when dismissed. Searches only when asked to, as every
/// search goes out to price providers.
Future<SecurityChoice?> showSecuritySearch(
  BuildContext context, {
  required Future<SecuritySearchResult> Function(String query) search,
}) {
  return showModalBottomSheet<SecurityChoice>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _SecuritySearchSheet(search: search),
  );
}

class _SecuritySearchSheet extends StatefulWidget {
  final Future<SecuritySearchResult> Function(String query) search;

  const _SecuritySearchSheet({required this.search});

  @override
  State<_SecuritySearchSheet> createState() => _SecuritySearchSheetState();
}

class _SecuritySearchSheetState extends State<_SecuritySearchSheet> {
  static const _maxQueryLength = 100;

  final _queryController = TextEditingController();
  bool _isSearching = false;
  String _searchedQuery = '';
  SecuritySearchResult? _found;
  ForkApiException? _error;

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _queryController.text.trim();
    if (_isSearching || query.isEmpty) return;
    setState(() {
      _isSearching = true;
      _searchedQuery = query;
      _found = null;
      _error = null;
    });
    try {
      final found = await widget.search(query);
      if (mounted) setState(() => _found = found);
    } on ForkApiException catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _isSearching = false);
    }
  }

  void _choose(SecurityChoice choice) {
    final isOpen = ModalRoute.of(context)?.isCurrent ?? false;
    if (isOpen) Navigator.of(context).pop(choice);
  }

  List<Widget> _results(TradeStrings strings, SecuritySearchResult found) => [
        if (!found.hasProvider)
          Text(strings.noProvider)
        else if (found.securities.isEmpty)
          Text(strings.nothingFound),
        for (final security in found.securities)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(security.name ?? security.ticker),
            subtitle: Text([security.ticker, ...security.details].join(' · ')),
            onTap: () => _choose(SecurityChoice.found(security)),
          ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.edit_outlined),
          title: Text(strings.useTicker(_searchedQuery)),
          onTap: () => _choose(SecurityChoice.manual(_searchedQuery)),
        ),
      ];

  @override
  Widget build(BuildContext context) {
    final strings = TradeStrings.of(context);
    final media = MediaQuery.of(context);
    final found = _found;
    final error = _error;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: media.size.height * 0.85),
      child: ListView(
        shrinkWrap: true,
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + media.viewInsets.bottom).aboveSystemBar(context),
        children: [
          TextField(
            controller: _queryController,
            autofocus: true,
            autocorrect: false,
            maxLength: _maxQueryLength,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              labelText: strings.searchSecurity,
              counterText: '',
              suffixIcon: IconButton(
                icon: const Icon(Icons.search),
                tooltip: strings.search,
                onPressed: _isSearching ? null : _search,
              ),
            ),
            onSubmitted: (_) => _search(),
          ),
          const SizedBox(height: 16),
          if (_isSearching) const Center(child: CircularProgressIndicator()),
          if (error != null) Text(strings.failure(error)),
          if (found != null) ..._results(strings, found),
        ],
      ),
    );
  }
}
