import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/tag_cache.dart';
import 'package:sure_mobile/models/transaction_tag.dart';

void main() {
  final trip = TransactionTag(id: 'trip', name: 'Trip', color: '#e99537');

  test('keeps the tags across restarts', () async {
    SharedPreferences.setMockInitialValues({});
    await TagCache().replace([trip]);

    final restarted = TagCache();
    await restarted.load();

    expect(encodeTags(restarted.tags), encodeTags([trip]));
  });

  test('loading late does not undo a change', () async {
    SharedPreferences.setMockInitialValues({});
    await TagCache().replace([trip]);

    final restarted = TagCache();
    final loading = restarted.load();
    await restarted.replace([]);
    await loading;
    await restarted.load();

    expect(restarted.tags, isEmpty);
  });

  test('an unreadable cache is an empty one', () async {
    SharedPreferences.setMockInitialValues({'fork.tags.v1': 'broken'});
    final cache = TagCache();
    await cache.load();

    expect(cache.tags, isEmpty);
  });
}
