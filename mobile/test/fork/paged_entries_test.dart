import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sure_mobile/fork/api/fork_api_client.dart';
import 'package:sure_mobile/fork/paged_entries.dart';

typedef Page = EntryPage<String, String>;

void main() {


  late List<Completer<Page>> loads;
  late List<int> pages;
  late PagedEntries<String, String> paged;

  setUp(() {
    loads = [];
    pages = [];
    // An entry is its id and a version: "a1"
    paged = PagedEntries<String, String>(
      idOf: (entry) => entry[0],
      loadPage: (_, page) {
        pages.add(page);
        loads.add(Completer<Page>());
        return loads.last.future;
      },
    );
  });

  Future<void> loadFirstPage(List<String> entries, {int totalPages = 1}) async {
    final loading = paged.reload('token');
    loads.last.complete((entries: entries, totalPages: totalPages, overview: 'page'));
    await loading;
  }

  test('adds pages without repeating an entry that moved', () async {
    await loadFirstPage(['a1', 'b1'], totalPages: 2);
    expect(paged.hasMore, isTrue);

    final loading = paged.loadMore('token');
    unawaited(paged.loadMore('token'));
    loads.last.complete((entries: ['b1', 'c1'], totalPages: 2, overview: 'page'));
    await loading;

    expect(paged.entries, ['a1', 'b1', 'c1']);
    expect(paged.hasMore, isFalse);
    expect(pages, [1, 2]);
  });

  test('a load from before a deletion does not bring the entry back', () async {
    await loadFirstPage(['a1', 'b1']);
    final loading = paged.reload('token');
    paged.remove('a');
    loads.last.complete((entries: ['a1', 'b1'], totalPages: 1, overview: 'page'));
    await loading;

    expect(paged.entries, ['b1']);
    expect(paged.isLoading, isFalse);
  });

  test('a change shows before the list is loaded again', () async {
    await loadFirstPage(['a1', 'b1']);
    paged.replace('a2');
    final loading = paged.reload('token');
    expect(paged.entries, ['a2', 'b1']);

    loads.last.completeError(const ForkApiException(null));
    await loading;
    expect(paged.entries, ['a2', 'b1']);
    expect(paged.error?.isNetworkError, isTrue);
  });

  test('a change after the screen closed is ignored', () async {
    await loadFirstPage(['a1']);
    paged.dispose();
    paged.remove('a');
    await paged.reload('token');

    expect(pages, [1]);
  });

  test('an outdated load that answers last changes nothing', () async {
    final first = paged.reload('token');
    final second = paged.reload('token');
    loads.last.complete((entries: ['new'], totalPages: 1, overview: 'new balance'));
    await second;
    loads.first.complete((entries: ['old'], totalPages: 3, overview: 'old balance'));
    await first;

    expect(paged.entries, ['new']);
    expect(paged.overview, 'new balance');
    expect(paged.hasMore, isFalse);
  });
}
