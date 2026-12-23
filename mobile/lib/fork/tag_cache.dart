import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/transaction_tag.dart';
import '../services/log_service.dart';
import 'session.dart';

/// Per id of a changed tag, what it is now: its new version, the tag that took
/// its place, or null when nothing did.
typedef TagReplacements = Map<String, TransactionTag?>;

/// The last known tags, for the Tags screen. Upstream's TagsProvider keeps
/// them in memory only.
class TagCache extends ChangeNotifier implements LocalData {
  static const _prefsKey = 'fork.tags.v1';

  static TagCache get instance => Session.current.keep(TagCache.new);

  final _session = Session.current;

  List<TransactionTag> _tags = const [];
  bool _isLoaded = false;
  bool _hasList = false;

  List<TransactionTag> get tags => _tags;

  /// Whether [tags] is a list from the server, which may be empty, and not
  /// just nothing.
  bool get hasList => _hasList;

  /// Raised by every load from the server and every change, so that a load
  /// notices when it was overtaken.
  int revision = 0;

  /// Deletions whose answer got lost, so they may have happened.
  TagReplacements unconfirmedReplacements = const {};

  Future<void> load() async {
    if (_isLoaded) return;
    try {
      final raw = await _session.read(_prefsKey);
      // Replaced meanwhile by something newer
      if (_isLoaded) return;
      _isLoaded = true;
      if (raw == null) return;

      final decoded = jsonDecode(raw) as List<dynamic>;
      _tags = [
        for (final json in decoded)
          TransactionTag.fromJson(Map<String, dynamic>.from(json as Map)),
      ];
      _hasList = true;
      notifyListeners();
    } catch (e) {
      LogService.instance.warning('TagCache', 'Could not load cached tags: ${e.runtimeType}');
    }
  }

  Future<void> replace(List<TransactionTag> tags) async {
    _isLoaded = true;
    _hasList = true;
    _tags = List.unmodifiable(tags);
    notifyListeners();

    try {
      await _session.write(_prefsKey, encodeTags(tags));
    } catch (e) {
      LogService.instance.warning('TagCache', 'Could not persist tags: ${e.runtimeType}');
    }
  }

  @override
  void clear() {
    _isLoaded = true;
    _tags = const [];
    _hasList = false;
    unconfirmedReplacements = const {};
    // Loads under way are for the list that is gone
    revision++;
    notifyListeners();
  }
}

String encodeTags(Iterable<TransactionTag> tags) => jsonEncode([
      for (final tag in tags) {'id': tag.id, 'name': tag.name, 'color': tag.color},
    ]);
