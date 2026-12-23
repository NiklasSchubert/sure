import 'package:flutter/foundation.dart';

import 'api/fork_api_client.dart';

typedef EntryPage<T, O> = ({List<T> entries, int totalPages, O overview});
typedef EntryPageLoader<T, O> = Future<EntryPage<T, O>> Function(String accessToken, int page);

/// A list loaded page by page. A load that began before the list changed is
/// dropped, so it cannot bring back what the change replaced. [O] is what the
/// server says about the whole list with every page.
class PagedEntries<T, O> extends ChangeNotifier {
  final EntryPageLoader<T, O> _loadPage;
  final String Function(T entry) _idOf;

  List<T>? _entries;
  O? _overview;
  int _loadedPages = 0;
  int _requestedPage = 1;
  int _totalPages = 1;
  bool _isLoading = false;
  ForkApiException? _error;
  int _generation = 0;
  bool _isDisposed = false;

  PagedEntries({
    required EntryPageLoader<T, O> loadPage,
    required String Function(T entry) idOf,
  })  : _loadPage = loadPage,
        _idOf = idOf;

  /// Null until the first page is there.
  List<T>? get entries => _entries;
  O? get overview => _overview;
  bool get isLoading => _isLoading;

  /// Whether [isLoading] or [error] is about what follows the entries.
  bool get isAppending => _requestedPage > 1;
  bool get hasMore => _loadedPages < _totalPages;
  ForkApiException? get error => _error;

  Future<void> reload(String accessToken) => _load(accessToken, page: 1);

  Future<void> loadMore(String accessToken) async {
    if (_isLoading || !hasMore) return;
    await _load(accessToken, page: _loadedPages + 1);
  }

  void fail(ForkApiException error) => _change(() {
        _requestedPage = 1;
        _error = error;
      });

  void remove(String id) => _change(
        () => _entries = _entries?.where((entry) => _idOf(entry) != id).toList(),
      );

  void replace(T changed) => _change(
        () => _entries = [
          for (final entry in _entries ?? <T>[]) _idOf(entry) == _idOf(changed) ? changed : entry,
        ],
      );

  void _change(VoidCallback change) {
    if (_isDisposed) return;
    _generation++;
    _isLoading = false;
    change();
    notifyListeners();
  }

  Future<void> _load(String accessToken, {required int page}) async {
    if (_isDisposed) return;
    final generation = ++_generation;
    _requestedPage = page;
    _isLoading = true;
    _error = null;
    notifyListeners();

    ForkApiException? failure;
    EntryPage<T, O>? loaded;
    try {
      loaded = await _loadPage(accessToken, page);
    } on ForkApiException catch (e) {
      failure = e;
    }

    if (_isDisposed || generation != _generation) return;
    _isLoading = false;
    _error = failure;
    if (loaded != null) {
      // An entry moves to the next page when one was added meanwhile
      final kept = page == 1 ? <T>[] : _entries ?? <T>[];
      final keptIds = kept.map(_idOf).toSet();
      _entries = [...kept, ...loaded.entries.where((entry) => !keptIds.contains(_idOf(entry)))];
      _overview = loaded.overview;
      _loadedPages = page;
      _totalPages = loaded.totalPages;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}
