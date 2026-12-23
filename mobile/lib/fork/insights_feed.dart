import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../services/log_service.dart';
import 'api/fork_api_client.dart';
import 'insight.dart';
import 'insights_service.dart';
import 'recurring_service.dart';
import 'session.dart';

/// The insights the dashboard and the Insights screen share, so a change made
/// on one shows on the other, even when its screen is gone by then.
class InsightsFeed extends ChangeNotifier implements LocalData {
  static const _prefsKey = 'fork.insights.v1';

  static InsightsFeed get instance => Session.current.keep(InsightsFeed.new);

  final _session = Session.current;

  final InsightsService _service;

  // The signed-in user, so nobody sees what was loaded for someone else
  String? _owner;
  List<Map<String, dynamic>>? _raw;
  List<Insight>? _insights;
  bool _isUpToDate = false;

  // Rises whenever the list may have changed, so an older answer can be told
  int _revision = 0;

  InsightsFeed({InsightsService? service}) : _service = service ?? InsightsService();

  /// Null until a list was loaded, now or earlier.
  List<Insight>? get insights => _insights;

  /// False for a list from the cache or from before a change with an unknown
  /// outcome. Acknowledging covers the numbers the user saw, so it takes a
  /// current list.
  bool get isUpToDate => _isUpToDate;

  /// Whether the list is [owner]'s already, before the next [open].
  bool holdsListOf(String? owner) => owner != null && owner == _owner;

  static String? ownerOf(BuildContext context) => context.read<AuthProvider?>()?.user?.id;

  /// Must come before anything else. Shows the last list loaded for [owner];
  /// without an id nobody can tell whose it was, so nothing is kept.
  Future<void> open(String? owner) async {
    if (owner == null || owner != _owner) {
      _owner = owner;
      _show(null, isUpToDate: false);
    }
    if (owner == null || _raw != null) return;

    final revision = _revision;
    final cached = await _readCache(owner);
    if (cached != null && revision == _revision) _show(cached, isUpToDate: false);
  }

  /// Throws [ForkApiException].
  Future<void> load(String accessToken) async {
    final owner = _owner;
    while (true) {
      final revision = _revision;
      final List<Map<String, dynamic>> fetched;
      try {
        fetched = await _service.fetchAll(accessToken: accessToken);
      } on ForkApiException catch (e) {
        final isWithdrawn = InsightsUnavailable.from(e) != null;
        if (isWithdrawn && owner == _owner) await _replace(null);
        rethrow;
      }
      if (owner != _owner || _session.isOver) return;
      if (revision != _revision) continue;

      return _replace(fetched);
    }
  }

  /// Throws [ForkApiException].
  Future<void> acknowledge(String accessToken, String id) async {
    final owner = _owner;
    await _change(() => _service.acknowledge(accessToken: accessToken, id: id));

    final shown = _raw;
    if (shown == null || owner != _owner) return;
    await _replace(
      shown.where((insight) => insight['id'] != id).toList(),
      isUpToDate: _isUpToDate,
    );
  }

  /// The list has the insight again after the next [load].
  ///
  /// Throws [ForkApiException].
  Future<void> unacknowledge(String accessToken, String id) async {
    await _change(() => _service.unacknowledge(accessToken: accessToken, id: id));
  }

  /// Throws [ForkApiException].
  Future<void> generate(String accessToken) => _service.generate(accessToken: accessToken);

  @override
  void clear() => _show(null, isUpToDate: false);

  Future<void> _change(Future<void> Function() request) async {
    try {
      await request();
    } on ForkApiException catch (e) {
      if (RecurringService.mayHaveSucceeded(e)) {
        _isUpToDate = false;
        notifyListeners();
      }
      rethrow;
    } finally {
      _revision++;
    }
  }

  Future<void> _replace(List<Map<String, dynamic>>? raw, {bool isUpToDate = true}) async {
    _show(raw, isUpToDate: raw != null && isUpToDate);
    await _writeCache();
  }

  void _show(List<Map<String, dynamic>>? raw, {required bool isUpToDate}) {
    _revision++;
    _raw = raw;
    _insights = raw?.map(Insight.tryParse).whereType<Insight>().toList();
    _isUpToDate = isUpToDate;
    notifyListeners();
  }

  Future<List<Map<String, dynamic>>?> _readCache(String owner) async {
    try {
      final stored = await _session.read(_prefsKey);
      if (stored == null) return null;

      final cached = jsonDecode(stored) as Map<String, dynamic>;
      if (cached['owner'] != owner) return null;
      return [
        for (final insight in cached['insights'] as List<dynamic>)
          Map<String, dynamic>.from(insight as Map),
      ];
    } catch (e) {
      LogService.instance.warning(
        'InsightsFeed',
        'Could not load cached insights: ${e.runtimeType}',
      );
      return null;
    }
  }

  Future<void> _writeCache() async {
    final owner = _owner;
    final raw = _raw;
    try {
      final isEmpty = owner == null || raw == null;
      final encoded = isEmpty ? null : jsonEncode({'owner': owner, 'insights': raw});
      await _session.write(_prefsKey, encoded);
    } catch (e) {
      LogService.instance.warning(
        'InsightsFeed',
        'Could not persist insights: ${e.runtimeType}',
      );
    }
  }
}
