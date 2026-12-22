import 'package:flutter/foundation.dart';
import 'package:sure_mobile/models/transaction_tag.dart';
import 'package:sure_mobile/providers/tags_provider.dart';

class FakeTagsProvider extends ChangeNotifier implements TagsProvider {
  final List<String> calls;

  @override
  List<TransactionTag> tags = [];
  @override
  bool isLoading = false;
  @override
  bool hasFetched = false;

  /// Holds back [fetchTags] when set.
  Future<void>? fetching;

  FakeTagsProvider(this.calls);

  void finishLoading() {
    isLoading = false;
    notifyListeners();
  }

  @override
  void clear() => calls.add('clear tags');

  @override
  Future<void> fetchTags({required String accessToken, bool forceRefresh = false}) async {
    calls.add('fetch tags');
    await fetching;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
