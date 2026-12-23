import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sure_mobile/fork/category_cache.dart';
import 'package:sure_mobile/models/category.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final food = Category(
    id: 'food',
    name: 'Food',
    color: '#e99537',
    icon: 'utensils',
    subcategoriesCount: 1,
  );
  final groceries = Category(
    id: 'groceries',
    name: 'Groceries',
    color: '#4da568',
    icon: 'shopping-cart',
    parent: food,
  );

  test('a category with a parent survives a restart', () async {
    await CategoryCache().save([food, groceries]);

    final restarted = CategoryCache();
    await restarted.load();

    final restored = restarted.categories;
    expect(restored.map((c) => c.id), ['food', 'groceries']);

    final child = restored.last;
    expect(child.icon, 'shopping-cart');
    expect(child.color, '#4da568');
    expect(child.parent?.id, 'food');
    expect(child.parent?.icon, 'utensils');
    expect(child.displayName, 'Food > Groceries');
    expect(restored.first.subcategoriesCount, 1);
  });

  test('an empty list does not wipe the cache', () async {
    await CategoryCache().save([food]);
    await CategoryCache().save([]);

    final restarted = CategoryCache();
    await restarted.load();

    expect(restarted.categories.map((c) => c.id), ['food']);
  });

  test('replacing with an empty list does wipe the cache', () async {
    await CategoryCache().save([food]);
    await CategoryCache().replace([]);

    final restarted = CategoryCache();
    await restarted.load();

    expect(restarted.categories, isEmpty);
  });

  test('starts empty when nothing was cached', () async {
    final cache = CategoryCache();
    await cache.load();

    expect(cache.categories, isEmpty);
  });
}
